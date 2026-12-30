defmodule GoodFlows.MCP.Authorization do
  @moduledoc """
  Which OAuth scope each MCP tool needs.

  The scopes are independent: none implies another. `mcp:decide` covers what
  a project's orchestrator decides, and a client is never told to ask for it
  at sign-in (`GoodFlows.Oauth.default_scopes/0`). Every tool the server
  exposes must appear here; a test checks the two lists match.
  """

  alias GoodFlows.Oauth

  @read "mcp:read"
  @write "mcp:write"
  @decide "mcp:decide"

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
    "answer_review_item" => @write,
    "complete_review_task" => @write,
    "ready_change_request" => @write,
    "close_change_request" => @write,
    "reopen_change_request" => @write,
    "move_change" => @decide,
    "answer_question" => @decide,
    "approve_merge" => @decide
  }

  @doc "Every MCP scope."
  @spec scopes() :: [String.t()]
  def scopes, do: [@read, @write, @decide]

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
  does not exist, needs any one MCP scope. Returns the missing scopes when
  the request is not allowed: the tool's, or the default ones for a token
  with no MCP scope.
  """
  @spec authorize(term(), [String.t()]) :: :ok | {:error, [String.t()]}
  def authorize(_request, []), do: {:error, Oauth.default_scopes()}

  def authorize(batch, granted) when is_list(batch) do
    Enum.find_value(batch, :ok, fn request ->
      case authorize(request, granted) do
        :ok -> nil
        {:error, _missing} = refused -> refused
      end
    end)
  end

  def authorize(%{"method" => "tools/call"} = call, granted) do
    case call_scopes(call) -- granted do
      [] -> :ok
      missing -> {:error, missing}
    end
  end

  def authorize(_request, _granted), do: :ok

  defp call_scopes(%{"params" => %{"name" => name}}) when is_binary(name),
    do: @tool_scopes |> Map.take([name]) |> Map.values()

  defp call_scopes(_call), do: scopes()
end
