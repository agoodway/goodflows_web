defmodule GoodFlows.MCP.Authorization do
  @moduledoc """
  Which OAuth scope each MCP tool needs.

  The scopes are independent: none implies another. `mcp:decide` covers what
  a project's orchestrator decides, `mcp:policy` writing the review policy
  and `mcp:webhooks` a service grant managing its own webhook
  subscriptions, which only a service identity can hold. A client is never
  told to ask for any of them at sign-in
  (`GoodFlows.Oauth.default_scopes/0`). Every tool the server exposes must
  appear here; a test checks the two lists match.
  """

  alias GoodFlows.Oauth

  @read "mcp:read"
  @write "mcp:write"
  @decide "mcp:decide"
  @policy "mcp:policy"
  @webhooks "mcp:webhooks"

  @tool_scopes %{
    "list_projects" => @read,
    "list_change_requests" => @read,
    "get_change_request" => @read,
    "get_review" => @read,
    "list_code_reviews" => @read,
    "get_code_review" => @read,
    "list_review_tasks" => @read,
    "list_workflow_runs" => @read,
    "get_workflow_run" => @read,
    "list_run_tests" => @read,
    "list_changes" => @read,
    "get_change" => @read,
    "list_questions" => @read,
    "get_verify_run" => @read,
    "get_ci_health" => @read,
    "get_review_policy" => @read,
    "answer_review_item" => @write,
    "complete_review_task" => @write,
    "ready_change_request" => @write,
    "close_change_request" => @write,
    "reopen_change_request" => @write,
    "move_change" => @decide,
    "answer_question" => @decide,
    "approve_merge" => @decide,
    "set_review_policy" => @policy,
    "register_webhook" => @webhooks,
    "list_webhooks" => @webhooks,
    "delete_webhook" => @webhooks
  }

  @doc "Every MCP scope."
  @spec scopes() :: [String.t()]
  def scopes, do: [@read, @write, @decide, @policy, @webhooks]

  @doc "The tool-to-scope policy."
  @spec tool_scopes() :: %{String.t() => String.t()}
  def tool_scopes, do: @tool_scopes

  @doc "The MCP scopes in a token's space-delimited scope string."
  @spec granted(String.t() | nil) :: [String.t()]
  def granted(scope) when is_binary(scope) do
    scope |> String.split(" ", trim: true) |> Enum.filter(&(&1 in scopes())) |> Enum.uniq()
  end

  def granted(_scope), do: []

  @doc """
  Checks a decoded JSON-RPC request, or a batch of them, against the granted
  scopes. `request` must be the very term the MCP server runs.

  A `tools/call` needs its tool's scope, and every scope when it does not
  name its tool as text. Everything else, including a call to a tool that
  does not exist, needs any one MCP scope, and a batch needs what all its
  requests need. Returns the missing scopes when the request is not allowed:
  those it needs, or the default ones for a token with no MCP scope.
  """
  @spec authorize(term(), [String.t()]) :: :ok | {:error, [String.t()]}
  def authorize(_request, []), do: {:error, Oauth.default_scopes()}

  def authorize(request, granted) do
    needed = needed_scopes(request)

    case Enum.filter(scopes(), &(&1 in needed and &1 not in granted)) do
      [] -> :ok
      missing -> {:error, missing}
    end
  end

  defp needed_scopes(batch) when is_list(batch), do: Enum.flat_map(batch, &needed_scopes/1)

  defp needed_scopes(%{"method" => "tools/call", "params" => %{"name" => name}})
       when is_binary(name),
       do: @tool_scopes |> Map.take([name]) |> Map.values()

  defp needed_scopes(%{"method" => "tools/call"}), do: scopes()
  defp needed_scopes(_request), do: []
end
