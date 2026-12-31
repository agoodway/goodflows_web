defmodule GoodFlows.MCPRunTestsTest do
  # Not async: changes the global limits of a read, locks and changes
  # `test_reports`, fills the read slots and raises the log level.
  use GoodFlows.MCPCase, async: false

  import ExUnit.CaptureLog
  import GoodFlows.BoundedReadHelpers
  import GoodFlows.SpryFixtures, only: [project_fixture: 1]
  import GoodFlows.TestReportFixtures
  import GoodFlows.WorkflowRunFixtures, only: [stored_run: 3]

  alias Ecto.Adapters.SQL.Sandbox
  alias GoodFlows.Accounts
  alias GoodFlows.Admission
  alias GoodFlows.Repo
  alias GoodFlows.TestReports.{RunTests, StorageError}
  alias GoodFlowsWeb.ConnCase

  setup :setup_mcp_account

  setup %{user: user, account: account} do
    project = project_fixture(account)
    {_key, sk} = api_key_fixture(Accounts.get_account_user(user, account), %{type: :private})
    run_id = Ecto.UUID.generate()
    stored_run(account, project, %{run_id: run_id})

    %{
      api: ConnCase.api_conn(sk),
      project: project,
      run_id: run_id,
      args: %{"project" => project.slug, "run_id" => run_id},
      path: "/api/v1/projects/#{project.slug}/workflow-runs/#{run_id}/tests"
    }
  end

  defp store(ctx, run_id, tests) do
    document = report_of_tests(run_id, "unit", "r1", tests)
    stored_report_fixture(ctx.account, ctx.project, document)
  end

  defp assert_refused(ctx) do
    {microseconds, response} = :timer.tc(fn -> get(ctx.api, ctx.path) end)
    assert json_response(response, 503)["errors"]["detail"] =~ "again"
    assert [_seconds] = get_resp_header(response, "retry-after")
    assert microseconds < 1_000_000

    {microseconds, answer} = :timer.tc(fn -> call_tool(ctx.mcp, "list_run_tests", ctx.args) end)
    assert {:error, message} = answer
    assert message =~ "again"
    assert microseconds < 1_000_000
  end

  defp assert_admitted(ctx) do
    assert ctx.api |> get(ctx.path) |> json_response(200)
    assert {:ok, _page} = call_tool(ctx.mcp, "list_run_tests", ctx.args)
  end

  test "list_run_tests returns what the route returns", %{mcp: mcp} = ctx do
    store(ctx, ctx.run_id, [
      %{"name" => "a", "duration_us" => 1, "outcome" => "failed"},
      %{"name" => "b", "duration_us" => 3},
      %{"name" => "c", "duration_us" => 2}
    ])

    query = %{"sort" => "slowest", "limit" => 1, "job" => "unit", "search" => "M"}
    api = ctx.api |> get(ctx.path, query) |> json_response(200)

    assert {:ok, ^api} = call_tool(mcp, "list_run_tests", Map.merge(ctx.args, query))
    assert [%{"name" => "b"}] = api["data"]

    next = Map.merge(ctx.args, Map.put(query, "cursor", api["next_cursor"]))
    assert {:ok, %{"data" => [%{"name" => "c"}]}} = call_tool(mcp, "list_run_tests", next)

    assert {:ok, %{"data" => [%{"name" => "a"}]}} =
             call_tool(mcp, "list_run_tests", Map.put(ctx.args, "outcome", "failed"))

    assert {:error, "Invalid arguments: " <> message} =
             call_tool(mcp, "list_run_tests", Map.put(ctx.args, "search", ""))

    assert message =~ "search"
  end

  test "a run that only reports name, or an unknown project, is a tool error", ctx do
    orphan = Ecto.UUID.generate()
    store(ctx, orphan, [%{"name" => "orphan-test"}])

    assert {:error, message} =
             call_tool(ctx.mcp, "list_run_tests", %{ctx.args | "run_id" => orphan})

    assert message =~ "run_id"
    refute message =~ "orphan-test"

    assert {:error, "The account has no project" <> _} =
             call_tool(ctx.mcp, "list_run_tests", %{ctx.args | "project" => "nope"})
  end

  test "a token with only mcp:read reads tests", ctx do
    token = access_token(ctx.user, ctx.account, scope: "mcp:read")

    assert {:ok, %{"data" => []}} =
             call_tool(%{ctx.mcp | token: token}, "list_run_tests", ctx.args)
  end

  test "a page too large for one message says to lower limit", ctx do
    name = String.duplicate("n", 4_090)
    store(ctx, ctx.run_id, for(n <- 1..200, do: %{"name" => "#{name}#{100_000 + n}"}))

    assert {:error, message} =
             call_tool(ctx.mcp, "list_run_tests", Map.put(ctx.args, "limit", 200))

    assert message =~ "limit"

    assert {:ok, %{"data" => tests}} =
             call_tool(ctx.mcp, "list_run_tests", Map.put(ctx.args, "limit", 10))

    assert length(tests) == 10
  end

  # Around the limit every page size gets an answer, the tests or the error.
  # Quotes make the JSON the larger of the two sizes Arbor limits, and many
  # short values the Erlang term.
  test "no page size ends the call without an answer", ctx do
    for {run, attempts} <- [
          quotes: &[%{"name" => String.duplicate("\"", 800) <> "#{&1}"}],
          terms: &List.duplicate(%{"name" => "#{&1}", "duration_us" => 5}, 58)
        ] do
      run_id = Ecto.UUID.generate()
      stored_run(ctx.account, ctx.project, %{run_id: run_id})
      store(ctx, run_id, Enum.flat_map(1..200, attempts))

      kinds =
        for limit <- 195..200 do
          args = Map.merge(ctx.args, %{"run_id" => run_id, "limit" => limit})
          ctx.mcp |> call_tool("list_run_tests", args) |> elem(0)
        end

      assert Enum.dedup(kinds) == [:ok, :error], "#{run}: #{inspect(kinds)}"
    end
  end

  # Every page fits in one message, and together they pass Arbor's default
  # limit for the unsent answers of a node.
  test "large pages read at the same time are all answered", ctx do
    put_config(:run_tests_max_concurrent_reads, 8)
    put_config(:run_tests_max_concurrent_reads_per_account, 8)
    name = String.duplicate("n", 1_900)
    store(ctx, ctx.run_id, for(n <- 1..200, do: %{"name" => "#{name}#{n}"}))
    args = Map.put(ctx.args, "limit", 200)

    pages =
      1..8
      |> Enum.map(fn _ -> Task.async(fn -> call_tool(ctx.mcp, "list_run_tests", args) end) end)
      |> Task.await_many(30_000)

    for page <- pages, do: assert({:ok, %{"data" => [_ | _]}} = page)
  end

  test "a blocked read gives up, and works once the lock is released", ctx do
    put_config(:run_tests_timeout_ms, 400)

    while_locked(fn ->
      {microseconds, response} = :timer.tc(fn -> get(ctx.api, ctx.path) end)
      assert json_response(response, 503)["errors"]["detail"] =~ "again"
      assert [_seconds] = get_resp_header(response, "retry-after")
      # Under the 1,400 ms after which the connection would be closed.
      assert microseconds in 400_000..1_300_000

      {microseconds, answer} =
        :timer.tc(fn -> call_tool(ctx.mcp, "list_run_tests", ctx.args) end)

      assert {:error, message} = answer
      assert message =~ "again"
      assert microseconds in 400_000..1_300_000
    end)

    assert_admitted(ctx)
  end

  test "the limit is 15 seconds, whatever uploads may take", ctx do
    put_config(:test_report_db_timeout_ms, 60_000)
    assert read_timeouts(ctx) == ["15000"]

    put_config(:run_tests_timeout_ms, 60_000)
    assert read_timeouts(ctx) == ["15000"]
  end

  defp read_timeouts(ctx),
    do: statement_timeouts(fn -> assert ctx.api |> get(ctx.path) |> json_response(200) end)

  test "a third read of one account is refused at once", ctx do
    holder = hold_slot(RunTests, ctx.account.id)
    assert_admitted(ctx)

    hold_slot(RunTests, ctx.account.id)
    assert_refused(ctx)

    free_slot(RunTests, holder, 1)
    assert_admitted(ctx)
  end

  test "a fourth read of the node is refused at once", ctx do
    holder = hold_slot(RunTests, Ecto.UUID.generate())
    hold_slot(RunTests, Ecto.UUID.generate())
    assert_admitted(ctx)

    hold_slot(RunTests, Ecto.UUID.generate())
    assert_refused(ctx)

    # Uploads have slots of their own, and a wrong input still says so.
    assert store(ctx, ctx.run_id, [%{"name" => "a"}])
    assert Admission.in_use(GoodFlowsWeb.TestReportAdmission) == 0
    assert ctx.api |> get(ctx.path, %{"limit" => "0"}) |> json_response(422)

    free_slot(RunTests, holder, 2)
    assert_admitted(ctx)
  end

  test "a read holds its slot until its caller dies", ctx do
    while_locked(fn ->
      caller = spawn(fn -> RunTests.list(ctx.account, ctx.project, ctx.run_id, %{}) end)
      Sandbox.allow(Repo, self(), caller)
      assert eventually_in_use(RunTests, 1)

      Process.exit(caller, :kill)
      assert eventually_in_use(RunTests, 0)
    end)
  end

  test "a read that raises releases its slot", ctx do
    break_reads()

    capture_log(fn ->
      assert_raise StorageError, fn -> get(ctx.api, ctx.path) end
    end)

    assert Admission.in_use(RunTests) == 0
  end

  test "a failed read sends no search text to Sentry", ctx do
    break_reads()
    Sentry.Test.start_collecting_sentry_reports()

    capture_log(fn ->
      error =
        assert_raise StorageError, fn ->
          get(ctx.api, ctx.path <> "?sort=slowest&%73earch=SENTINEL+name")
        end

      {:ok, _id} = Sentry.capture_exception(error, result: :sync)

      # The tool's search is in the body of the request.
      call_tool_raw(ctx, %{"search" => "SENTINEL name"})
      {:ok, _id} = Sentry.capture_message("after the tool call", result: :sync)
    end)

    assert [api, mcp] = Sentry.Test.pop_sentry_reports()
    assert api.request.query_string == "sort=slowest"
    assert api.request.url =~ ctx.path <> "?sort=slowest"
    assert api.request.data["sort"] == "slowest"
    assert mcp.request.data["params"]["name"] == "list_run_tests"
    refute inspect([api, mcp], limit: :infinity, printable_limit: :infinity) =~ "SENTINEL"
  end

  defp call_tool_raw(ctx, args) do
    params = %{"name" => "list_run_tests", "arguments" => Map.merge(ctx.args, args)}
    mcp_post(ctx.mcp, "tools/call", params, [{"mcp-name", "list_run_tests"}])
  end

  test "a database that cannot be reached is 503", ctx do
    capture_log(fn ->
      response = without_database(fn -> get(ctx.api, ctx.path) end)

      assert json_response(response, 503)["errors"]["detail"] =~ "again"
      assert [_seconds] = get_resp_header(response, "retry-after")
    end)
  end

  test "test names, file paths and the search text are not logged", ctx do
    level = Logger.level()
    Logger.configure(level: :debug)
    on_exit(fn -> Logger.configure(level: level) end)
    store(ctx, ctx.run_id, [%{"name" => "SENTINEL name", "file" => "SENTINEL.exs"}])

    log =
      capture_log([level: :debug], fn ->
        query = %{"search" => "SENTINEL"}
        assert %{"data" => [_]} = ctx.api |> get(ctx.path, query) |> json_response(200)
        assert {:ok, _} = call_tool(ctx.mcp, "list_run_tests", Map.merge(ctx.args, query))
      end)

    assert log =~ ctx.path
    refute log =~ "SENTINEL"
  end
end
