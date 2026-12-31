defmodule GoodFlows.MCPReviewPolicyTest do
  # get_review_policy and set_review_policy over the account's MCP endpoint.
  use GoodFlows.MCPCase, async: false
  use Mimic

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures, only: [create_cr: 2]
  import GoodFlows.ReviewFixtures, only: [events: 2]
  import GoodFlows.SpryFixtures, only: [project_fixture: 1]

  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.AccountUser
  alias GoodFlows.ChangeRequests.RecomputeJob
  alias GoodFlows.Repo
  alias GoodFlows.ReviewPolicies
  alias GoodFlows.ReviewPolicies.Version
  alias GoodFlowsWeb.ConnCase

  @scopes "mcp:read mcp:write mcp:policy"
  @limit 262_144

  setup :set_mimic_global
  setup :verify_on_exit!
  setup :setup_mcp_account

  setup %{user: user, account: account} do
    project = project_fixture(account)
    {_key, sk} = api_key_fixture(Accounts.get_account_user(user, account), %{type: :private})

    %{
      project: project,
      api: ConnCase.api_conn(sk),
      mcp: %{account: account, token: access_token(user, account, scope: @scopes)}
    }
  end

  defp policy(sections), do: Map.merge(%{"format" => "review-policy/1"}, sections)

  defp write_args(ctx, overrides \\ %{}) do
    Map.merge(
      %{
        "project" => ctx.project.slug,
        "previous_version" => 0,
        "policy" => policy(%{"size" => %{"max_changed_files" => 10}}),
        "note" => "Smaller changes"
      },
      overrides
    )
  end

  defp read(ctx, args \\ %{}),
    do: call_tool(ctx.mcp, "get_review_policy", Map.put(args, "project", ctx.project.slug))

  defp write(ctx, overrides \\ %{}),
    do: call_tool(ctx.mcp, "set_review_policy", write_args(ctx, overrides))

  defp api_policy(ctx, suffix \\ "") do
    path = "/api/v1/projects/#{ctx.project.slug}/review-policy#{suffix}"
    ctx.api |> get(path) |> json_response(200)
  end

  defp policy_events(ctx) do
    ctx.api
    |> events(ctx.project.slug)
    |> Map.fetch!("data")
    |> Enum.filter(&(&1["type"] == "policy_version_created"))
  end

  defp assert_nothing_stored(ctx) do
    assert api_policy(ctx, "/versions")["data"] == []
    assert policy_events(ctx) == []
  end

  # Starts a session of a client that accepts an event stream, and returns
  # `fn id, method, params -> conn end`, which posts one request in it.
  defp session(ctx) do
    headers = [
      {"content-type", "application/json"},
      {"accept", "application/json, text/event-stream"}
    ]

    post = fn headers, message ->
      mcp_post_body(ctx.mcp, Jason.encode!(Map.put(message, "jsonrpc", "2.0")), headers)
    end

    started =
      post.(headers, %{
        "id" => 1,
        "method" => "initialize",
        "params" => %{
          "protocolVersion" => "2025-06-18",
          "capabilities" => %{},
          "clientInfo" => %{"name" => "test", "version" => "1"}
        }
      })

    [session] = get_resp_header(started, "mcp-session-id")
    headers = [{"mcp-session-id", session}, {"mcp-protocol-version", "2025-06-18"} | headers]
    post.(headers, %{"method" => "notifications/initialized"})

    fn id, method, params ->
      post.(headers, %{"id" => id, "method" => method, "params" => params})
    end
  end

  defp member_mcp(ctx, role) do
    user = user_fixture()
    membership = account_user_fixture(ctx.account, user, role)
    token = access_token(user, ctx.account, scope: @scopes)
    {membership, %{ctx | mcp: %{account: ctx.account, token: token}}}
  end

  describe "an owner" do
    test "reads the policy as the API returns it, and replaces it", ctx do
      %{"number" => number} = create_cr(ctx.api, ctx.project.slug)

      assert {:ok, %{"data" => %{"version" => 0}} = default} = read(ctx)
      assert default == api_policy(ctx)

      assert {:ok, %{"data" => data} = written} = write(ctx)

      assert %{
               "version" => 1,
               "previous_version" => 0,
               "note" => "Smaller changes",
               "effective" => %{"size" => %{"max_changed_files" => 10}}
             } = data

      assert data["written_by"] == %{"user_id" => ctx.user.id}
      assert written == api_policy(ctx)
      assert read(ctx) == {:ok, written}

      cr = "/api/v1/projects/#{ctx.project.slug}/change-requests/#{number}"
      shown = ctx.api |> get(cr) |> json_response(200)
      assert shown["data"]["verdict"]["policy_version"] == 1

      assert [event] = policy_events(ctx)
      assert event["actor"] == %{"user_id" => ctx.user.id, "key_id" => nil, "channel" => "mcp"}

      assert Repo.one!(from v in Version, where: v.project_id == ^ctx.project.id).api_key_id ==
               nil

      assert write(ctx) == {:ok, written}
      assert [%{"version" => 1}] = api_policy(ctx, "/versions")["data"]
      assert [_one] = policy_events(ctx)

      assert read(ctx, %{"version" => 0}) == {:ok, default}
      assert read(ctx, %{"version" => 1}) == {:ok, written}
      # The JSON number 1, as some clients write it.
      assert read(ctx, %{"version" => 1.0}) == {:ok, written}
    end

    test "sets the code review settings and reads them back", ctx do
      section = %{
        "required" => true,
        "failed_outcome" => "needs_review",
        "max_failed" => 10,
        "cover_head" => true
      }

      assert {:error, message} =
               write(ctx, %{"policy" => policy(%{"code_review" => %{"max_failed" => 11}})})

      assert message =~ "policy.code_review.max_failed"
      assert_nothing_stored(ctx)

      assert {:ok, written} = write(ctx, %{"policy" => policy(%{"code_review" => section})})
      assert written["data"]["effective"]["code_review"] == section
      assert "code_review.required" in written["data"]["active_settings"]
      assert read(ctx) == {:ok, written}
    end

    test "is told which version or project does not exist", ctx do
      assert {:error, message} = read(ctx, %{"version" => 9})
      assert message =~ "version 9"
      assert {:error, _message} = read(ctx, %{"version" => 100_000_000_000_000_000_000})

      for tool <- ~w(get_review_policy set_review_policy) do
        args = write_args(ctx, %{"project" => "nope"})
        args = if tool == "get_review_policy", do: Map.take(args, ["project"]), else: args
        assert {:error, message} = call_tool(ctx.mcp, tool, args)
        assert message =~ "no project with the given project slug"
      end

      assert_nothing_stored(ctx)
    end

    test "with a stale previous_version is told the current one", ctx do
      {:ok, _} = write(ctx)
      {:ok, _} = write(ctx, %{"previous_version" => 1, "note" => "Again"})

      assert {:error, message} = write(ctx, %{"note" => "Stale"})
      assert message =~ "current version is 2"
      refute message =~ "review item"
      assert ReviewPolicies.current(ctx.project).version == 2
      assert length(policy_events(ctx)) == 2
    end
  end

  describe "roles" do
    test "a plain member reads but does not write", ctx do
      {_membership, member} = member_mcp(ctx, :member)

      assert {:ok, %{"data" => %{"version" => 0}}} = read(member)
      assert {:error, message} = write(member)
      assert message =~ "owner"
      assert message =~ "admin"
      refute message =~ "item"
      assert_nothing_stored(ctx)
    end

    test "the role is the one held when the call runs", ctx do
      {membership, admin} = member_mcp(ctx, :admin)
      assert {:ok, %{"data" => %{"version" => 1}}} = write(admin)

      Repo.update_all(from(m in AccountUser, where: m.id == ^membership.id), set: [role: :member])

      assert {:error, _message} = write(admin, %{"previous_version" => 1, "note" => "Later"})
      assert ReviewPolicies.current(ctx.project).version == 1
    end
  end

  describe "a refused write" do
    test "names the argument at fault and stores nothing", ctx do
      huge = 100_000_000_000_000_000_000
      deep = Enum.reduce(1..8, 1, fn _, inner -> %{"a" => inner} end)

      for {overrides, named} <- [
            {%{"note" => nil}, "note"},
            {%{"note" => ""}, "note"},
            {%{"note" => "a" <> <<0>>}, "note"},
            {%{"dry_run" => true}, "dry_run"},
            {%{"previous_version" => -1}, "previous_version"},
            {%{"previous_version" => huge}, "previous_version"},
            {%{"policy" => policy(%{"size" => %{"max_changed_files" => huge}})}, "policy"},
            {%{"policy" => policy(%{"size" => %{("a" <> <<0>>) => 1}})}, "policy"},
            {%{"policy" => policy(%{"evidence" => %{"ignore_paths" => ["a" <> <<0>>]}})},
             ~s("policy":["must not contain NUL characters"])},
            {%{"policy" => policy(%{"claims" => deep})},
             ~s("policy":["is nested deeper than the limit of 8 levels)},
            {%{"policy" => policy(%{"x" => String.duplicate("a", @limit)})}, "policy"}
          ] do
        assert {:error, message} = write(ctx, overrides), named
        assert message =~ named
      end

      for key <- ~w(project previous_version policy note) do
        args = Map.delete(write_args(ctx), key)
        assert {:error, message} = call_tool(ctx.mcp, "set_review_policy", args)
        assert message =~ key
      end

      assert_nothing_stored(ctx)
    end

    test "names a caller's own _meta, whatever the request's _meta holds", ctx do
      own = %{"progressToken" => "own", "x" => String.duplicate("a", @limit)}
      args = write_args(ctx, %{"_meta" => own})
      assert {:error, message} = call_tool(ctx.mcp, "set_review_policy", args)
      assert message =~ "unknown arguments: _meta."

      # Without a request _meta, only a session call reaches the tool.
      post = session(ctx)

      for {request, id} <- [
            {%{}, "none"},
            {%{"_meta" => %{"progressToken" => "p"}}, "other"},
            {%{"_meta" => own}, "same"}
          ] do
        params = Map.merge(request, %{"name" => "set_review_policy", "arguments" => args})
        body = id |> post.("tools/call", params) |> response(200)
        assert body =~ "unknown arguments: _meta."
      end

      assert_nothing_stored(ctx)
    end

    test "whose recompute can't be queued says to send it again, not why", ctx do
      Application.put_env(:good_flows, :change_request_inline_recompute_limit, 0)

      on_exit(fn ->
        Application.delete_env(:good_flows, :change_request_inline_recompute_limit)
      end)

      create_cr(ctx.api, ctx.project.slug)
      expect(PgFlow, :enqueue, fn RecomputeJob, _input -> {:error, {:down, "SENTINEL"}} end)

      assert {:error, message} = write(ctx)
      assert message =~ "Nothing was changed"
      assert message =~ "same call again"
      refute message =~ "SENTINEL"
      assert_nothing_stored(ctx)

      expect(PgFlow, :enqueue, fn RecomputeJob, _input -> {:ok, "run"} end)
      assert {:ok, %{"data" => %{"version" => 1}}} = write(ctx)
    end

    test "names the API's paths without the submitted values", ctx do
      for sections <- [
            %{"SENTINEL" => %{}},
            %{"claims" => %{"min_proof_level" => "SENTINEL"}},
            %{"size" => %{"SENTINEL" => 1, "max_changed_files" => 0}},
            %{"orchestrator" => %{"user_id" => ctx.user.id}}
          ] do
        body = %{"previous_version" => 0, "policy" => policy(sections), "note" => "SENTINEL"}

        %{"errors" => errors} =
          ctx.api
          |> put_req_header("content-type", "application/json")
          |> put("/api/v1/projects/#{ctx.project.slug}/review-policy", Jason.encode!(body))
          |> json_response(422)

        assert {:error, message} = write(ctx, body)
        for path <- Map.keys(errors), do: assert(message =~ ~s("#{path}"))
        refute message =~ "SENTINEL"
        refute message =~ ctx.user.id
      end

      assert_nothing_stored(ctx)
    end

    test "for its scope is challenged for mcp:policy and told to tick its box", ctx do
      token = access_token(ctx.user, ctx.account, scope: "mcp:read mcp:write")
      call = %{"name" => "set_review_policy", "arguments" => write_args(ctx)}
      conn = mcp_post(%{ctx.mcp | token: token}, "tools/call", call)

      assert json_response(conn, 403)["error"] == "insufficient_scope"
      assert [challenge] = get_resp_header(conn, "www-authenticate")
      assert challenge =~ ~s(scope="mcp:read mcp:write mcp:policy")
      assert challenge =~ "is missing the mcp:policy scope."
      assert challenge =~ "tick the box for mcp:policy on the page"
      assert_nothing_stored(ctx)

      token = access_token(ctx.user, ctx.account, scope: "mcp:policy")
      only_policy = %{ctx | mcp: %{ctx.mcp | token: token}}
      assert {:ok, _} = write(only_policy)

      read = %{"name" => "get_review_policy", "arguments" => %{"project" => ctx.project.slug}}
      conn = mcp_post(only_policy.mcp, "tools/call", read)
      assert [challenge] = get_resp_header(conn, "www-authenticate")
      assert challenge =~ ~s(scope="mcp:read mcp:policy")
      assert challenge =~ "is missing the mcp:read scope."
      refute challenge =~ "tick the box"
    end

    test "in a batch is challenged for what the whole batch needs", ctx do
      for {held, tools, missing, challenged} <- [
            {"mcp:policy", ~w(set_review_policy get_review_policy), "mcp:read",
             "mcp:read mcp:policy"},
            {"mcp:read mcp:policy", ~w(set_review_policy answer_review_item), "mcp:write",
             "mcp:read mcp:write mcp:policy"},
            {"mcp:read", ~w(answer_review_item set_review_policy), "mcp:write mcp:policy",
             "mcp:read mcp:write mcp:policy"},
            {"mcp:policy", ~w(get_review_policy answer_review_item), "mcp:read mcp:write",
             "mcp:read mcp:write mcp:policy"},
            {"mcp:read", ~w(set_review_policy approve_merge), "mcp:decide mcp:policy",
             "mcp:read mcp:decide mcp:policy"}
          ] do
        calls =
          for tool <- tools,
              do: mcp_request("tools/call", %{"name" => tool, "arguments" => write_args(ctx)})

        batch = [1, mcp_request("tools/call", %{"name" => "no_such_tool"}) | calls]
        mcp = %{ctx.mcp | token: access_token(ctx.user, ctx.account, scope: held)}
        headers = [{"content-type", "application/json"} | modern_headers("tools/call")]
        conn = mcp_post_body(mcp, Jason.encode!(batch), headers)

        assert json_response(conn, 403)["error"] == "insufficient_scope"
        assert [challenge] = get_resp_header(conn, "www-authenticate")
        assert challenge =~ ~s(scope="#{challenged}"), "#{held} calling #{inspect(tools)}"
        assert challenge =~ "is missing the #{missing} scope."
        # A missing scope without a box has to be asked for by the client.
        asks? = missing =~ ~r/mcp:(read|write)/
        assert challenge =~ "with the scopes this challenge names" == asks?
      end

      assert_nothing_stored(ctx)
    end
  end

  # Quotes are the worst case for the answer: the JSON text in it escapes
  # them twice. The answer has the policy four times.
  defp args_of_size(ctx, size) do
    globs = for n <- 100..199, do: "#{n}" <> String.duplicate("\"", 1_021)
    args = write_args(ctx, %{"note" => "n"})
    fill = fn globs -> put_in(args["policy"], policy(%{"evidence" => globs})) end

    base = fill.(%{"ignore_paths" => globs, "required_workflows" => []})
    paths = Enum.map(Enum.take(globs, 27), &%{"glob" => &1, "outcome" => "ignore"})
    args = put_in(base["policy"]["paths"], paths)

    # `a` is one byte, so the last globs bring the size to the byte.
    missing = size - byte_size(Jason.encode!(args))
    pads = pads(missing - byte_size(~s(,"coverage":{"ignore_paths":[]})))
    args = put_in(args["policy"]["coverage"], %{"ignore_paths" => pads})
    ^size = byte_size(Jason.encode!(args))
    args
  end

  # Distinct globs that take `bytes` bytes as the items of a JSON list.
  defp pads(bytes) when bytes > 0 do
    count = div(bytes, 1_000) + 1
    # Each item has two quotes and, but for the last, a comma.
    chars = bytes - 3 * count + 1

    for n <- 1..count do
      extra = if n <= rem(chars, count), do: 1, else: 0
      String.pad_leading("#{n}", div(chars, count) + extra, "a")
    end
  end

  describe "the largest policy" do
    test "is written and read back in full, and one byte more is refused", ctx do
      args = args_of_size(ctx, @limit)

      assert {:error, message} = write(ctx, args_of_size(ctx, @limit + 1))
      assert message =~ "policy"
      assert message =~ "#{@limit}"
      assert_nothing_stored(ctx)

      assert {:ok, %{"data" => written}} = write(ctx, args)
      assert written["policy"] == args["policy"]
      assert {:ok, %{"data" => ^written}} = read(ctx)
      assert api_policy(ctx)["data"] == written
    end

    test "is returned in full to a session client that accepts an event stream", ctx do
      args = args_of_size(ctx, @limit)

      post = session(ctx)

      for {tool, arguments} <- [
            {"set_review_policy", args},
            {"get_review_policy", Map.take(args, ["project"])}
          ] do
        params = %{
          "name" => tool,
          "arguments" => arguments,
          "_meta" => %{"progressToken" => tool}
        }

        body = tool |> post.("tools/call", params) |> response(200)

        json =
          case Regex.run(~r/^data: ?(\{.*"structuredContent".*)$/m, body) do
            [_all, data] -> data
            nil -> body
          end

        assert %{"result" => %{"structuredContent" => %{"data" => data}}} = Jason.decode!(json)
        assert data["policy"] == args["policy"]
      end
    end
  end
end
