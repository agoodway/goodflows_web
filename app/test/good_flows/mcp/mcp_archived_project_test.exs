defmodule GoodFlows.MCPArchivedProjectTest do
  # MCP tools on an archived project: lists leave it out, reads answer,
  # and every write tool refuses it.
  use GoodFlows.MCPCase, async: false

  import GoodFlows.ChangeRequestFixtures, only: [create_cr: 2]
  import GoodFlows.SpryFixtures, only: [project_fixture: 2]
  import GoodFlows.StoredChangeFixtures, only: [store_change!: 3]

  alias GoodFlows.Accounts
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.Projects
  alias GoodFlows.Repo
  alias GoodFlowsWeb.ConnCase

  setup :setup_mcp_account

  setup %{user: user, account: account, mcp: mcp} do
    mcp = %{mcp | token: access_token(user, account, decide: true)}
    alpha = project_fixture(account, %{"slug" => "alpha"})
    beta = project_fixture(account, %{"slug" => "beta"})
    {key, sk} = api_key_fixture(Accounts.get_account_user(user, account), %{type: :private})
    api = ConnCase.api_conn(sk)
    %{"number" => number} = create_cr(api, "beta")
    store_change!(beta, key, "kept")
    {:ok, _} = Projects.archive_project(account, beta)
    %{alpha: alpha, beta: beta, number: number, mcp: mcp}
  end

  test "list_projects lists only active projects", %{mcp: mcp} do
    assert {:ok, %{"data" => projects}} = call_tool(mcp, "list_projects")
    assert Enum.map(projects, & &1["slug"]) == ["alpha"]
  end

  test "read tools answer for an archived project", %{mcp: mcp, number: number} do
    assert {:ok, %{"data" => [_cr]}} =
             call_tool(mcp, "list_change_requests", %{"project" => "beta"})

    assert {:ok, %{"data" => %{"number" => ^number}}} =
             call_tool(mcp, "get_change_request", %{"project" => "beta", "number" => number})

    assert {:ok, %{"data" => [%{"change_id" => "kept"}]}} =
             call_tool(mcp, "list_changes", %{"project" => "beta"})

    assert {:ok, %{"data" => %{"change_id" => "kept"}}} =
             call_tool(mcp, "get_change", %{"project" => "beta", "change_id" => "kept"})

    assert {:ok, %{"data" => []}} =
             call_tool(mcp, "list_questions", %{"project" => "beta", "number" => number})
  end

  # Every tool tools/list does not mark read-only, so a new write tool
  # that skips the refusal fails here.
  test "every write tool refuses an archived project and changes nothing", ctx do
    %{mcp: mcp, beta: beta, number: number} = ctx
    tools = json_response(mcp_post(mcp, "tools/list", %{}), 200)["result"]["tools"]
    writes = Enum.reject(tools, &get_in(&1, ["annotations", "readOnlyHint"]))
    assert length(writes) >= 8

    before = Repo.get_by!(ChangeRequest, project_id: beta.id, number: number)

    for tool <- writes do
      arguments =
        Map.new(tool["inputSchema"]["required"] || [], fn
          "project" -> {"project", "beta"}
          "number" -> {"number", number}
          "answer" -> {"answer", "approve"}
          "to" -> {"to", "backlog"}
          key -> {key, "x"}
        end)

      assert {:error, message} = call_tool(mcp, tool["name"], arguments), tool["name"]
      assert "project_archived: " <> _ = message
      assert message =~ "beta", tool["name"]
      assert message =~ "archived", tool["name"]
      assert message =~ "unarchive", tool["name"]
    end

    assert Repo.get_by!(ChangeRequest, project_id: beta.id, number: number) == before
  end
end
