defmodule GoodFlowsWeb.MCP.Server do
  @moduledoc """
  The MCP server behind every account's `/accounts/:account_slug/mcp`
  endpoint. It composes the tool modules; `GoodFlows.MCP.Authorization`
  lists the OAuth scope each tool needs.
  """

  use Arbor.MCP.Server.Handler

  use Arbor.MCP.Server.DSL,
    name: "goodflows",
    version: "0.1.0",
    instructions:
      "Call list_projects first; every other tool takes a project slug. Change requests are addressed by number, workflow runs and verify runs by run_id, stored changes by change_id. To answer a review item, read get_review first and pass its head. To approve a change, read get_change first and call move_change with to ready_for_agent and the version you read.",
    components: [GoodFlowsWeb.MCP.Tools]

  @impl true
  def init(_args), do: {:ok, %{}}
end
