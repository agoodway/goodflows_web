defmodule GoodFlows.MCPVerifyRunTest do
  # Not async: raises the log level and changes the global body limit.
  use GoodFlows.MCPCase, async: false

  import ExUnit.CaptureLog
  import GoodFlows.ChangeRequestFixtures, only: [cr_path: 3, create_cr: 3, post_json: 3, sha: 1]
  import GoodFlows.GradingFixtures
  import GoodFlows.SpryFixtures, only: [project_fixture: 1]

  alias GoodFlows.Accounts
  alias GoodFlows.Caches.ObjectStore.Fake
  alias GoodFlows.MCP.Authorization
  alias GoodFlowsWeb.ConnCase

  @files %{
    "shared.png" => "shared bytes",
    "one.png" => "one bytes",
    "two.json" => "{}",
    "loose.txt" => "loose bytes"
  }

  setup :setup_mcp_account

  # Run R of qa-scenarios.md, with scenario ids stored as integers and strings.
  setup %{user: user, account: account} do
    project = project_fixture(account)
    api = private_conn(user, account)

    results = [
      result(1, "passed", ["one.png", "shared.png"]),
      result(2, "failed", ["two.json", "shared.png"]),
      result("3", "passed")
    ]

    run_id = store_run(api, project, results, @files)

    %{
      api: api,
      project: project,
      run_id: run_id,
      args: %{"project" => project.slug, "run_id" => run_id},
      path: "/api/v1/projects/#{project.slug}/verify-runs/#{run_id}"
    }
  end

  defp private_conn(user, account) do
    {_key, sk} = api_key_fixture(Accounts.get_account_user(user, account), %{type: :private})
    ConnCase.api_conn(sk)
  end

  defp store_run(api, project, results, files) do
    %{"number" => number} = create_cr(api, project.slug, %{"change_id" => "add-export"})
    set = "add-export" |> intent_fm(Enum.map(results, &scenario(&1["id"]))) |> set_body()

    digest =
      api
      |> post_json(cr_path(project.slug, number, "/scenario-sets"), set)
      |> json_response(201)
      |> get_in(["data", "digest"])

    artifacts = for {id, bytes} <- files, do: artifact(id, bytes)
    features = [%{"id" => "checkout", "entry_point" => "/checkout", "result" => "passed"}]
    options = [artifacts: artifacts, features: features]
    document = run_doc(digest, "intent", sha(1), results, options)

    final_run(api, project.slug, document, files)
    document["run_id"]
  end

  defp shown(ctx, query \\ %{}),
    do: ctx.api |> get(ctx.path, query) |> json_response(200) |> Map.fetch!("data")

  defp called(ctx, args \\ %{}) do
    assert {:ok, %{"data" => data}} =
             call_tool(ctx.mcp, "get_verify_run", Map.merge(ctx.args, args))

    data
  end

  defp refused(ctx, args) do
    args = Map.merge(ctx.args, args)
    assert {:error, message} = call_tool(ctx.mcp, "get_verify_run", args)
    refute message =~ Fake.signature()
    refute message =~ "://"

    for {name, value} <- args, is_binary(value) and value != "" do
      refute message =~ value, "the error repeats #{name}"
    end

    message
  end

  # `url` as each argument, also in types that only the input schema refuses.
  defp link_arguments(url) do
    for name <- ~w(project run_id scenario result),
        value <- [url, <<0>> <> url, [url], %{url => url}],
        do: {name, value}
  end

  defp download_url(ctx) do
    [%{"download_url" => url} | _] = called(ctx)["artifacts"]
    assert url =~ Fake.signature()
    url
  end

  # The links' expiry times differ between two reads, and nothing else may.
  defp without_links(data) do
    update_in(data, ["artifacts", Access.all()], fn artifact ->
      Map.drop(artifact, ~w(download_url download_url_expires_at))
    end)
  end

  defp ids(list), do: Enum.map(list, &to_string(&1["id"]))

  test "the tool is read-only and says how to use it", ctx do
    tools = json_response(mcp_post(ctx.mcp, "tools/list", %{}), 200)["result"]["tools"]
    tool = Enum.find(tools, &(&1["name"] == "get_verify_run"))

    assert tool["annotations"]["readOnlyHint"] == true
    assert tool["inputSchema"]["required"] |> Enum.sort() == ~w(project run_id)
    assert tool["description"] =~ "one at a time"
    assert tool["description"] =~ "not in a JSON-RPC batch"
    assert tool["description"] =~ "repeat a call the server could not answer"
    assert tool["description"] =~ "get_change_request"
  end

  test "a token with only mcp:read gets the whole run, with links that open", ctx do
    ctx = put_in(ctx.mcp.token, access_token(ctx.user, ctx.account, scope: "mcp:read"))
    data = called(ctx)

    assert without_links(data) == without_links(shown(ctx))
    assert ids(data["artifacts"]) == ~w(loose.txt one.png shared.png two.json)

    for artifact <- data["artifacts"] do
      assert Fake.get(artifact["download_url"]) == {:ok, @files[artifact["id"]]}
      {:ok, expires_at, 0} = DateTime.from_iso8601(artifact["download_url_expires_at"])
      assert DateTime.after?(expires_at, DateTime.utc_now())
    end
  end

  test "the API and the tool narrow a run the same way", ctx do
    whole = shown(ctx)

    for {filters, results, artifacts} <- [
          {%{"scenario" => "1"}, ~w(1), ~w(one.png shared.png)},
          {%{"scenario" => 1}, ~w(1), ~w(one.png shared.png)},
          {%{"scenario" => 3}, ~w(3), []},
          {%{"result" => "passed"}, ~w(1 3), ~w(one.png shared.png)},
          {%{"result" => "failed"}, ~w(2), ~w(shared.png two.json)},
          {%{"scenario" => "2", "result" => "failed"}, ~w(2), ~w(shared.png two.json)},
          {%{"scenario" => "1", "result" => "failed"}, [], []},
          {%{"result" => "not_run"}, [], []},
          {%{}, ~w(1 2 3), ~w(loose.txt one.png shared.png two.json)}
        ],
        data <- [shown(ctx, filters), called(ctx, filters)] do
      assert ids(data["document"]["results"]) == results, inspect(filters)
      assert ids(data["document"]["artifacts"]) == artifacts, inspect(filters)
      assert ids(data["artifacts"]) == artifacts, inspect(filters)
      assert Enum.all?(data["artifacts"], & &1["download_url"])

      for {narrowed, stored} <- [
            {Map.drop(data, ~w(document artifacts)), Map.drop(whole, ~w(document artifacts))},
            {Map.drop(data["document"], ~w(results artifacts)),
             Map.drop(whole["document"], ~w(results artifacts))}
          ],
          do: assert(narrowed == stored)
    end
  end

  test "wrong values are tool errors that name the argument", ctx do
    assert refused(ctx, %{"scenario" => 99}) =~ "no result for the given scenario"

    for args <- [
          %{"result" => "broken"},
          %{"result" => ""},
          %{"scenario" => 99, "result" => "broken"}
        ] do
      message = refused(ctx, args)
      assert message =~ "result", inspect(args)
      assert message =~ "must be one of: passed, failed, not_run", inspect(args)
    end

    assert refused(ctx, %{"run_id" => Ecto.UUID.generate()}) =~ "no verify run with this run_id"
    assert refused(ctx, %{"project" => "nope"}) =~ "no project with the given project slug"
  end

  test "a scenario sent as the number 1.0 is scenario 1, not scenario \"1.0\"", ctx do
    project = project_fixture(ctx.account)
    results = [result(1, "passed"), result("1.0", "failed")]
    run_id = store_run(ctx.api, project, results, %{})
    ctx = %{ctx | args: %{"project" => project.slug, "run_id" => run_id}}

    assert ids(called(ctx, %{"scenario" => 1.0})["document"]["results"]) == ["1"]
    assert ids(called(ctx, %{"scenario" => "1.0"})["document"]["results"]) == ["1.0"]
    assert refused(ctx, %{"scenario" => 1.5}) =~ "scenario"
  end

  test "a link passed as any argument is not repeated in the error", ctx do
    url = download_url(ctx)

    for {name, value} <- link_arguments(url) do
      assert refused(ctx, %{name => value}) =~ name
    end

    assert refused(ctx, %{"scenario" => url, "result" => "broken"}) =~ "result"
    assert refused(ctx, %{"scenario" => url, "run_id" => Ecto.UUID.generate()}) =~ "run_id"
  end

  test "a run of another account is not found", ctx do
    other = account_fixture()
    account_user_fixture(other, ctx.user, :owner)
    results = [result(1, "failed", ["one.png"])]
    files = Map.take(@files, ["one.png"])
    api = private_conn(ctx.user, other)
    run_id = store_run(api, project_fixture(other), results, files)

    message = refused(ctx, %{"run_id" => run_id})
    assert message =~ "run_id"
    refute message =~ "it broke"
  end

  test "a token without mcp:read is refused", ctx do
    token = access_token(ctx.user, ctx.account, scope: "mcp:write")
    params = %{"name" => "get_verify_run", "arguments" => ctx.args}
    headers = [{"mcp-name", "get_verify_run"}]
    conn = mcp_post(%{ctx.mcp | token: token}, "tools/call", params, headers)

    assert response(conn, 403) =~ "insufficient_scope"
    assert [challenge] = get_resp_header(conn, "www-authenticate")
    assert challenge =~ "mcp:read"

    call = mcp_request("tools/call", params)
    headers = [{"content-type", "application/json"} | modern_headers("tools/call")] ++ headers

    for body <- [%{"_json" => call}, Map.put(call, "_json", [])] do
      conn = mcp_post_body(%{ctx.mcp | token: token}, Jason.encode!(body), headers)
      assert response(conn, 403) =~ "insufficient_scope"
    end
  end

  test "a run too large for one message is refused whole, and one scenario of it is not", ctx do
    limit = Application.fetch_env!(:good_flows, :workflow_run_max_body_bytes)
    on_exit(fn -> Application.put_env(:good_flows, :workflow_run_max_body_bytes, limit) end)
    Application.put_env(:good_flows, :workflow_run_max_body_bytes, 4_194_304)

    reason = String.duplicate("r", 4_000)
    results = for n <- 1..200, do: %{result(n, "failed") | "reason" => reason}
    project = project_fixture(ctx.account)
    run_id = store_run(ctx.api, project, results, %{})
    path = "/api/v1/projects/#{project.slug}/verify-runs/#{run_id}"
    ctx = %{ctx | args: %{"project" => project.slug, "run_id" => run_id}, path: path}

    message = refused(ctx, %{})
    assert message =~ "scenario"
    assert message =~ "result"
    assert message =~ "GET /api/v1/projects/:project/verify-runs/:run_id"
    refute message =~ "rrr"

    assert [%{"id" => 7, "reason" => ^reason}] =
             called(ctx, %{"scenario" => 7})["document"]["results"]

    assert length(shown(ctx)["document"]["results"]) == 200
  end

  test "links stay out of the logs and of error reports", ctx do
    url = download_url(ctx)
    level = Logger.level()
    Logger.configure(level: :debug)
    on_exit(fn -> Logger.configure(level: level) end)
    Sentry.Test.start_collecting_sentry_reports()

    log =
      capture_log([level: :debug], fn ->
        assert Enum.all?(called(ctx)["artifacts"], &(&1["download_url"] =~ Fake.signature()))
        refused(ctx, %{"scenario" => 99})
        assert_unreported("a returned link")
      end)

    assert log =~ mcp_path(ctx.account)
    refute log =~ Fake.signature()

    for {name, value} <- link_arguments(url) do
      log =
        capture_log([level: :debug], fn ->
          refused(ctx, %{name => value})
          assert_unreported(name)
        end)

      assert log =~ mcp_path(ctx.account)
      refute log =~ Fake.signature(), "the log holds a link passed as #{name}"
    end
  end

  test "no tool repeats or logs a link passed as project", ctx do
    url = download_url(ctx)
    level = Logger.level()
    Logger.configure(level: :debug)
    on_exit(fn -> Logger.configure(level: level) end)
    # A token with every scope, so each call gets past the scope check.
    mcp = %{ctx.mcp | token: access_token(ctx.user, ctx.account, decide: true, policy: true)}
    tools = json_response(mcp_post(mcp, "tools/list", %{}), 200)["result"]["tools"]
    tools = Enum.filter(tools, &("project" in (&1["inputSchema"]["required"] || [])))
    # A person never holds mcp:webhooks; the service webhook tests cover those tools.
    tools =
      Enum.reject(
        tools,
        &(Authorization.tool_scopes()[&1["name"]] == "mcp:webhooks")
      )

    assert length(tools) >= 10

    for tool <- tools do
      arguments =
        Map.new(tool["inputSchema"]["required"], fn
          "project" -> {"project", url}
          "number" -> {"number", 1}
          "answer" -> {"answer", "approve"}
          "to" -> {"to", "backlog"}
          "previous_version" -> {"previous_version", 0}
          "policy" -> {"policy", %{"format" => "review-policy/1"}}
          name -> {name, Ecto.UUID.generate()}
        end)

      log =
        capture_log([level: :debug], fn ->
          assert {:error, message} = call_tool(mcp, tool["name"], arguments)
          assert message =~ "no project with the given project slug", tool["name"]
        end)

      refute log =~ Fake.signature(), "the log holds a link passed to #{tool["name"]}"
    end
  end

  test "a link in a refused form body stays out of the logs and of error reports", ctx do
    url = download_url(ctx)
    level = Logger.level()
    Logger.configure(level: :debug)
    on_exit(fn -> Logger.configure(level: level) end)
    Sentry.Test.start_collecting_sentry_reports()

    part = ~s(--b\r\ncontent-disposition: form-data; name="note"\r\n\r\n#{url}\r\n--b--\r\n)
    path = mcp_path(ctx.account)

    for {type, body} <- [
          {"application/x-www-form-urlencoded", "note=" <> url},
          {"multipart/form-data; boundary=b", part}
        ],
        path <- [
          path,
          String.replace(path, "/accounts/", "/%61ccounts/"),
          String.replace_suffix(path, "/mcp", "/%6Dcp"),
          path <> "?x=" <> url
        ] do
      log =
        capture_log([level: :debug], fn ->
          conn =
            build_conn()
            |> put_req_header("authorization", "Bearer " <> ctx.mcp.token)
            |> put_req_header("content-type", type)
            |> post(path, body)

          assert json_response(conn, 415)["error"] == "unsupported_media_type"
          {:ok, _id} = Sentry.capture_message("after the request", result: :sync)
        end)

      assert log =~ "/#{ctx.account.slug}/"
      refute log =~ Fake.signature(), "the log holds a link sent as #{type} to #{path}"
      assert [report] = Sentry.Test.pop_sentry_reports()
      assert report.request.url =~ hd(String.split(path, "?"))
      text = inspect(report, limit: :infinity, printable_limit: :infinity)
      refute text =~ Fake.signature(), "the report holds a link sent as #{type} to #{path}"
    end
  end

  # The request context of the last call is part of every later error report.
  defp assert_unreported(label) do
    {:ok, _id} = Sentry.capture_message("after the tool call", result: :sync)
    assert [report] = Sentry.Test.pop_sentry_reports()
    text = inspect(report, limit: :infinity, printable_limit: :infinity)
    assert text =~ "get_verify_run"
    refute text =~ Fake.signature(), "the error report holds #{label}"
  end
end
