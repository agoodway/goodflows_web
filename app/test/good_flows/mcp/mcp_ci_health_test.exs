defmodule GoodFlows.MCPCiHealthTest do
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
  alias GoodFlows.Accounts.Account
  alias GoodFlows.Admission
  alias GoodFlows.CiHealth
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.TestReports.{RunTests, StorageError}
  alias GoodFlowsWeb.ConnCase

  @tool "get_ci_health"

  setup :setup_mcp_account

  setup %{user: user, account: account} do
    project = project_fixture(account)
    {_key, sk} = api_key_fixture(Accounts.get_account_user(user, account), %{type: :private})
    run_id = Ecto.UUID.generate()

    stored_run(account, project, %{
      run_id: run_id,
      environment: "orb",
      execution_scope: "full",
      started_at: DateTime.add(DateTime.utc_now(:second), -60)
    })

    %{
      api: ConnCase.api_conn(sk),
      project: project,
      run_id: run_id,
      args: %{"project" => project.slug, "workflow" => "ci"},
      path: "/api/v1/projects/#{project.slug}/ci-health?workflow=ci"
    }
  end

  defp store(ctx, tests) do
    document = report_of_tests(ctx.run_id, "unit", "r1", tests)
    stored_report_fixture(ctx.account, ctx.project, document)
  end

  defp assert_unavailable(ctx, microseconds, message) do
    {taken, response} = :timer.tc(fn -> get(ctx.api, ctx.path) end)
    assert json_response(response, 503)["errors"]["detail"] =~ message
    assert [_seconds] = get_resp_header(response, "retry-after")
    assert taken in microseconds

    {taken, answer} = :timer.tc(fn -> call_tool(ctx.mcp, @tool, ctx.args) end)
    assert {:error, text} = answer
    assert text =~ message
    assert text =~ "Try again"
    assert taken in microseconds
  end

  defp assert_refused(ctx), do: assert_unavailable(ctx, 0..1_000_000, "one read runs at a time")

  defp assert_admitted(ctx) do
    assert ctx.api |> get(ctx.path) |> json_response(200)
    assert {:ok, _health} = call_tool(ctx.mcp, @tool, ctx.args)
  end

  test "get_ci_health returns what the route returns", ctx do
    store(ctx, [
      %{"name" => "a", "outcome" => "failed"},
      %{"name" => "a", "duration_us" => 5},
      %{"name" => "b", "duration_us" => 9}
    ])

    query = %{"limit" => 1, "days" => 3, "environment" => "orb"}
    api = ctx.api |> get(ctx.path, query) |> json_response(200)
    assert {:ok, tool} = call_tool(ctx.mcp, @tool, Map.merge(ctx.args, query))

    assert [%{"slow_tests" => [%{"name" => "b"}], "flaky_tests" => [%{"name" => "a"}]}] =
             tool["data"]["environments"]

    for window <- ["current", "previous"] do
      {:ok, from, 0} = DateTime.from_iso8601(tool["data"][window]["from"])
      {:ok, to, 0} = DateTime.from_iso8601(tool["data"][window]["to"])
      assert DateTime.diff(to, from, :day) == 3
    end

    assert tool["data"]["environments"] == api["data"]["environments"]
    assert Map.keys(tool) == Map.keys(api)
    assert Map.keys(tool["data"]) == Map.keys(api["data"])

    assert {:ok, %{"data" => %{"environments" => []}}} =
             call_tool(ctx.mcp, @tool, Map.put(ctx.args, "branch", "topic"))
  end

  test "an unknown project or an invalid parameter is a tool error", ctx do
    assert {:error, "The account has no project" <> _} =
             call_tool(ctx.mcp, @tool, %{ctx.args | "project" => "nope"})

    assert {:error, message} = call_tool(ctx.mcp, @tool, Map.delete(ctx.args, "workflow"))
    assert message =~ "workflow"

    for {key, value, rule} <- [
          {"workflow", " ", "1 to 64 bytes"},
          {"environment", "", "1 to 64 bytes"},
          {"branch", "", "1 to 256 bytes"},
          {"days", 0, "from 1 to 30"},
          {"days", 31, "from 1 to 30"},
          {"limit", 0, "from 1 to 100"},
          {"limit", 101, "from 1 to 100"}
        ] do
      assert {:error, message} = call_tool(ctx.mcp, @tool, Map.put(ctx.args, key, value))
      assert message =~ key
      assert message =~ rule
    end
  end

  test "mcp:read is enough", ctx do
    token = access_token(ctx.user, ctx.account, scope: "mcp:read")
    assert {:ok, %{"data" => _}} = call_tool(%{ctx.mcp | token: token}, @tool, ctx.args)
  end

  test "a result too large for one message says to lower limit", ctx do
    name = String.duplicate("n", 4_090)
    store(ctx, for(n <- 1..100, do: %{"name" => "#{name}#{n}", "group" => name}))

    assert {:error, message} = call_tool(ctx.mcp, @tool, Map.put(ctx.args, "limit", 100))
    assert message =~ "lower limit"
    assert message =~ "one environment"

    assert {:ok, %{"data" => %{"environments" => [%{"slow_tests" => tests}]}}} =
             call_tool(ctx.mcp, @tool, Map.put(ctx.args, "limit", 10))

    assert length(tests) == 10
  end

  test "a result of more than 4 MiB gives the same error", ctx do
    path = List.duplicate(String.duplicate("p", 4_000), 32)
    store(ctx, for(n <- 1..40, do: %{"name" => "t#{n}", "path" => path}))

    assert {:error, message} = call_tool(ctx.mcp, @tool, Map.put(ctx.args, "limit", 40))
    assert message =~ "lower limit"
    assert message =~ "one environment"
    assert {:ok, _health} = call_tool(ctx.mcp, @tool, Map.put(ctx.args, "limit", 2))
  end

  test "a blocked read gives up, and works once the lock is released", ctx do
    put_config(:ci_health_timeout_ms, 400)
    # Under the 1,400 ms after which the connection would be closed.
    while_locked(fn -> assert_unavailable(ctx, 400_000..1_300_000, "fewer days") end)
    assert_admitted(ctx)
  end

  test "the limit is 15 seconds, and config cannot raise it", ctx do
    read = fn -> assert ctx.api |> get(ctx.path) |> json_response(200) end
    assert statement_timeouts(read) == ["15000"]

    put_config(:ci_health_timeout_ms, 60_000)
    assert statement_timeouts(read) == ["15000"]
  end

  test "the limits of a read end with it" do
    account = %Account{id: Ecto.UUID.generate()}
    project = %Project{id: Ecto.UUID.generate(), account_id: account.id}

    # One connection without the sandbox's transaction, which would end them too.
    Sandbox.unboxed_run(Repo, fn ->
      before = settings()
      assert {:ok, _health} = CiHealth.read(account, project, %{"workflow" => "ci"})
      assert settings() == before
    end)
  end

  defp settings do
    for name <- ["statement_timeout", "work_mem"], do: Repo.query!("SHOW #{name}").rows
  end

  test "a second read of one account is refused at once", ctx do
    holder = hold_slot(CiHealth, ctx.account.id)
    assert_refused(ctx)

    # A wrong input still says so, and reads of a run's tests have their own slots.
    assert ctx.api |> get(ctx.path <> "&limit=0") |> json_response(422)
    assert {:ok, _} = RunTests.list(ctx.account, ctx.project, ctx.run_id, %{})

    free_slot(CiHealth, holder, 0)
    assert_admitted(ctx)
  end

  test "a third read of the node is refused at once", ctx do
    holder = hold_slot(CiHealth, Ecto.UUID.generate())
    assert_admitted(ctx)

    hold_slot(CiHealth, Ecto.UUID.generate())
    assert_refused(ctx)

    free_slot(CiHealth, holder, 1)
    assert_admitted(ctx)
  end

  test "a read holds its slot until its caller dies", ctx do
    while_locked(fn ->
      caller = spawn(fn -> CiHealth.read(ctx.account, ctx.project, %{"workflow" => "ci"}) end)
      Sandbox.allow(Repo, self(), caller)
      assert eventually_in_use(CiHealth, 1)

      Process.exit(caller, :kill)
      assert eventually_in_use(CiHealth, 0)
    end)
  end

  test "a read that raises releases its slot", ctx do
    break_reads()

    capture_log(fn ->
      assert_raise StorageError, fn -> get(ctx.api, ctx.path) end
    end)

    assert Admission.in_use(CiHealth) == 0
  end

  test "a database that cannot be reached is 503", ctx do
    capture_log(fn ->
      response = without_database(fn -> get(ctx.api, ctx.path) end)
      assert json_response(response, 503)["errors"]["detail"] =~ "again"
      assert [_seconds] = get_resp_header(response, "retry-after")
    end)
  end

  test "a project lookup the database cannot answer is a tool error that says to try again",
       ctx do
    Repo.query!("ALTER TABLE projects RENAME TO projects_moved")

    Repo.query!("""
    CREATE FUNCTION unanswered() RETURNS boolean LANGUAGE plpgsql AS
    $$ BEGIN RAISE EXCEPTION 'no lock' USING ERRCODE = 'lock_not_available'; END $$
    """)

    Repo.query!("CREATE VIEW projects AS SELECT * FROM projects_moved WHERE unanswered()")

    assert {:error, message} = call_tool(ctx.mcp, @tool, ctx.args)
    assert message =~ "Try again"
  end

  test "test names and file paths are not logged", ctx do
    level = Logger.level()
    Logger.configure(level: :debug)
    on_exit(fn -> Logger.configure(level: level) end)
    store(ctx, [%{"name" => "SENTINEL name", "file" => "SENTINEL.exs"}])

    log =
      capture_log([level: :debug], fn ->
        assert ctx.api |> get(ctx.path) |> json_response(200) |> inspect() =~ "SENTINEL"
        assert {:ok, _} = call_tool(ctx.mcp, @tool, ctx.args)
      end)

    assert log =~ "/ci-health"
    refute log =~ "SENTINEL"
  end
end
