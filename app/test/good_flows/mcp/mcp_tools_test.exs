defmodule GoodFlows.MCPToolsTest do
  use GoodFlows.MCPCase, async: false

  import GoodFlows.ChangeRequestFixtures,
    only: [create_cr: 2, create_cr: 3, cr_path: 2, crs_path: 1]

  import GoodFlows.SpryFixtures, only: [project_fixture: 1]
  import GoodFlows.WorkflowRunFixtures, only: [stored_run: 3]

  alias GoodFlows.Accounts
  alias GoodFlowsWeb.ConnCase

  setup :setup_mcp_account

  setup %{user: user, account: account} do
    project = project_fixture(account)
    {_key, sk} = api_key_fixture(Accounts.get_account_user(user, account), %{type: :private})
    %{project: project, api: ConnCase.api_conn(sk)}
  end

  defp api_data(api, path), do: api |> get(path) |> json_response(200)

  test "tools/list advertises the read tools", %{mcp: mcp} do
    tools = json_response(mcp_post(mcp, "tools/list", %{}), 200)["result"]["tools"]

    assert tools |> Enum.map(& &1["name"]) |> Enum.sort() ==
             ~w(get_change_request get_review get_workflow_run list_change_requests
                list_projects list_workflow_runs)
  end

  test "change request tools return what the API returns to a private key", %{
    mcp: mcp,
    project: project,
    api: api
  } do
    %{"number" => number} = create_cr(api, project.slug)
    create_cr(api, project.slug, %{"title" => "Second", "source_branch" => "feat/b"})

    assert {:ok, list} = call_tool(mcp, "list_change_requests", %{"project" => project.slug})
    assert list == api_data(api, crs_path(project.slug))
    assert length(list["data"]) == 2

    assert {:ok, %{"data" => [%{"number" => 2}], "next_cursor" => cursor}} =
             call_tool(mcp, "list_change_requests", %{"project" => project.slug, "limit" => 1})

    assert {:ok, %{"data" => [%{"number" => 1}], "next_cursor" => nil}} =
             call_tool(mcp, "list_change_requests", %{
               "project" => project.slug,
               "limit" => 1,
               "cursor" => cursor
             })

    assert {:ok, shown} =
             call_tool(mcp, "get_change_request", %{"project" => project.slug, "number" => number})

    assert shown == api_data(api, cr_path(project.slug, number))
  end

  test "workflow run tools return what the API returns", %{
    mcp: mcp,
    account: account,
    project: project,
    api: api
  } do
    stored_run(account, project, %{})

    assert {:ok, list} = call_tool(mcp, "list_workflow_runs", %{"project" => project.slug})
    assert list == api_data(api, "/api/v1/projects/#{project.slug}/workflow-runs")
    assert [_run] = list["data"]
  end

  test "unknown projects, numbers and bad filters are tool errors", %{mcp: mcp, project: project} do
    assert {:error, "Not found" <> _} =
             call_tool(mcp, "list_change_requests", %{"project" => "no-such-project"})

    assert {:error, "Not found" <> _} =
             call_tool(mcp, "get_change_request", %{"project" => project.slug, "number" => 99})

    assert {:error, "Not found" <> _} =
             call_tool(mcp, "get_workflow_run", %{
               "project" => project.slug,
               "run_id" => Ecto.UUID.generate()
             })

    assert {:error, "Invalid arguments" <> _} =
             call_tool(mcp, "list_change_requests", %{
               "project" => project.slug,
               "cursor" => "garbage"
             })
  end
end
