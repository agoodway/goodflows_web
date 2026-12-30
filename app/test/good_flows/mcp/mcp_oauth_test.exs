defmodule GoodFlows.MCPOAuthTest do
  use GoodFlows.MCPCase, async: false

  import Ecto.Query
  import GoodFlows.SpryFixtures, only: [project_fixture: 1]
  import GoodFlows.StoredChangeFixtures, only: [store_change!: 3]

  alias GoodFlows.Accounts
  alias GoodFlows.MCP.Authorization
  alias GoodFlows.Oauth
  alias GoodFlows.Oauth.TokenResource
  alias GoodFlows.Repo

  setup :setup_mcp_account

  defp error_body(conn, status), do: json_response(conn, status)["error"]

  defp challenge(conn) do
    assert [value] = get_resp_header(conn, "www-authenticate")
    value
  end

  defp challenged_scopes(conn) do
    [_all, scope] = Regex.run(~r/ scope="([^"]*)"/, challenge(conn))
    String.split(scope)
  end

  describe "the bearer token" do
    test "a request without one is challenged with the account's metadata URL", %{
      account: account
    } do
      conn = mcp_post(%{account: account, token: nil}, "tools/list", %{})

      assert error_body(conn, 401) == "invalid_request"

      assert challenge(conn) =~
               ~s(resource_metadata="#{Oauth.protected_resource_metadata_url(account.slug)}")

      assert challenged_scopes(conn) == ["mcp:read", "mcp:write"]
    end

    test "a made-up token is refused", %{account: account} do
      conn = mcp_post(%{account: account, token: "not-a-token"}, "tools/list", %{})

      assert error_body(conn, 401) == "invalid_token"
      assert challenged_scopes(conn) == ["mcp:read", "mcp:write"]
    end

    test "a browser session is not accepted in place of a token", %{user: user, account: account} do
      conn =
        build_conn()
        |> GoodFlowsWeb.ConnCase.log_in_user(user)
        |> put_req_header("content-type", "application/json")
        |> post(
          mcp_path(account),
          Jason.encode!(%{"jsonrpc" => "2.0", "id" => 1, "method" => "ping"})
        )

      assert error_body(conn, 401) == "invalid_request"
    end

    test "a token for one account is refused on another account of the same user", %{
      user: user,
      mcp: mcp
    } do
      other = account_fixture()
      account_user_fixture(other, user)

      conn = mcp_post(%{mcp | account: other}, "tools/list", %{})

      assert error_body(conn, 401) == "invalid_token"
    end

    test "stops working when the user leaves the account", %{
      user: user,
      account: account,
      mcp: mcp
    } do
      assert mcp_post(mcp, "tools/list", %{}).status == 200

      Repo.delete!(GoodFlows.Accounts.get_account_user(user, account))
      conn = mcp_post(mcp, "tools/list", %{})

      assert error_body(conn, 404) == "not_found"
      assert get_resp_header(conn, "www-authenticate") == []
    end

    test "an unknown account answers like a missing page", %{mcp: mcp} do
      conn = mcp_post(%{mcp | account: %{slug: "no-such-account"}}, "tools/list", %{})

      assert error_body(conn, 404) == "not_found"
      assert get_resp_header(conn, "www-authenticate") == []
    end
  end

  describe "scopes" do
    test "every tool has a scope and every scope entry names a tool", %{mcp: mcp} do
      tools = json_response(mcp_post(mcp, "tools/list", %{}), 200)["result"]["tools"]

      assert tools |> Enum.map(& &1["name"]) |> Enum.sort() ==
               Authorization.tool_scopes() |> Map.keys() |> Enum.sort()
    end

    test "a read token can call a read tool", %{user: user, account: account} do
      mcp = %{account: account, token: access_token(user, account, scope: "mcp:read")}

      assert {:ok, %{"data" => _}} = call_tool(mcp, "list_projects")
    end

    test "a read token cannot call a write tool", %{user: user, account: account} do
      mcp = %{account: account, token: access_token(user, account, scope: "mcp:read")}

      conn =
        mcp_post(mcp, "tools/call", %{
          "name" => "close_change_request",
          "arguments" => %{"project" => "any", "number" => 1}
        })

      assert error_body(conn, 403) == "insufficient_scope"
      assert challenged_scopes(conn) == ["mcp:read", "mcp:write"]

      assert json_response(conn, 403)["error_description"] =~
               "Sign in again with the scopes this challenge names"
    end

    test "a write token cannot read", %{user: user, account: account} do
      mcp = %{account: account, token: access_token(user, account, scope: "mcp:write")}

      conn = mcp_post(mcp, "tools/call", %{"name" => "list_projects", "arguments" => %{}})

      assert error_body(conn, 403) == "insufficient_scope"
      assert challenged_scopes(conn) == ["mcp:read", "mcp:write"]
    end

    test "deciding needs mcp:decide, which no other scope implies", ctx do
      %{user: user, account: account, mcp: mcp} = ctx
      project = project_fixture(account)
      {key, _sk} = api_key_fixture(Accounts.get_account_user(user, account), %{type: :private})
      store_change!(project, key, "a-change")
      cr = %{"project" => project.slug, "number" => 1}
      move = %{"project" => project.slug, "change_id" => "a-change", "to" => "abandoned"}

      for {tool, arguments} <- [
            {"move_change", move},
            {"answer_question",
             Map.merge(cr, %{"question_id" => Ecto.UUID.generate(), "answer" => "Yes"})},
            {"approve_merge", cr}
          ] do
        conn = mcp_post(mcp, "tools/call", %{"name" => tool, "arguments" => arguments})
        assert error_body(conn, 403) == "insufficient_scope"
        assert challenged_scopes(conn) == ["mcp:read", "mcp:write", "mcp:decide"]

        # What to do next, also for a client that never asks for the scope.
        next = "Sign in again and tick the box for mcp:decide"
        assert json_response(conn, 403)["error_description"] =~ next
        assert challenge(conn) =~ next
      end

      get = %{"project" => project.slug, "change_id" => "a-change"}
      assert {:ok, %{"data" => %{"state" => "backlog"}}} = call_tool(mcp, "get_change", get)

      # The scopes the challenge named give a client both tools.
      scope = "mcp:read mcp:write mcp:decide"
      mcp = %{mcp | token: access_token(user, account, scope: scope)}
      assert {:ok, %{"data" => %{"state" => "abandoned"}}} = call_tool(mcp, "move_change", move)
      assert {:ok, _} = call_tool(mcp, "list_changes", %{"project" => project.slug})
    end

    test "mcp:decide implies neither reading nor writing", %{user: user, account: account} do
      mcp = %{account: account, token: access_token(user, account, scope: "mcp:decide")}

      for {tool, scopes} <- [
            {"list_changes", ["mcp:read", "mcp:decide"]},
            {"list_questions", ["mcp:read", "mcp:decide"]},
            {"close_change_request", ["mcp:write", "mcp:decide"]}
          ] do
        arguments = %{"project" => "any", "number" => 1}
        conn = mcp_post(mcp, "tools/call", %{"name" => tool, "arguments" => arguments})
        assert error_body(conn, 403) == "insufficient_scope"
        assert challenged_scopes(conn) == scopes
      end
    end

    test "a token with no MCP scope is told to ask for reading and writing", %{mcp: mcp} do
      TokenResource
      |> Repo.get_by!(value: mcp.token)
      |> then(&from(t in "oauth_tokens", where: t.id == type(^&1.id, :binary_id)))
      |> Repo.update_all(set: [scope: "openid"])

      Boruta.Cache.delete_all!()
      conn = mcp_post(mcp, "tools/list", %{})

      assert error_body(conn, 403) == "insufficient_scope"
      assert challenged_scopes(conn) == ["mcp:read", "mcp:write"]
    end
  end

  describe "account isolation" do
    test "a project is only visible on its own account's endpoint", %{
      user: user,
      account: account,
      mcp: mcp
    } do
      other = account_fixture()
      account_user_fixture(other, user)
      other_mcp = %{account: other, token: access_token(user, other)}
      project = project_fixture(account)

      assert {:ok, %{"data" => [%{"slug" => slug}]}} = call_tool(mcp, "list_projects")
      assert slug == project.slug
      assert {:ok, %{"data" => []}} = call_tool(other_mcp, "list_projects")

      assert {:error, "The account has no project" <> _} =
               call_tool(other_mcp, "list_change_requests", %{"project" => project.slug})
    end
  end

  describe "after the account is renamed" do
    setup %{account: account} do
      {:ok, renamed} = GoodFlows.Accounts.rename_account(account, account.slug <> "-new")
      %{renamed: renamed}
    end

    test "a connected client keeps working at the old URL", %{mcp: mcp} do
      assert mcp_post(mcp, "tools/list", %{}).status == 200
    end

    test "the old URL can still be authorized from scratch", ctx do
      conn = mcp_post(%{account: ctx.account, token: nil}, "tools/list", %{})
      metadata_url = Oauth.protected_resource_metadata_url(ctx.account.slug)
      assert challenge(conn) =~ ~s(resource_metadata="#{metadata_url}")

      metadata = build_conn() |> get(URI.parse(metadata_url).path) |> json_response(200)
      assert metadata["resource"] == Oauth.account_mcp_url(ctx.account.slug)

      token = access_token(ctx.user, ctx.account)
      assert mcp_post(%{account: ctx.account, token: token}, "tools/list", %{}).status == 200
    end

    test "a token stays bound to the URL it was issued for", %{mcp: mcp, renamed: renamed} do
      conn = mcp_post(%{mcp | account: renamed}, "tools/list", %{})
      assert error_body(conn, 401) == "invalid_token"
    end
  end
end
