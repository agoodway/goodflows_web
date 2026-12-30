defmodule GoodFlows.MCP.Authorization do
  @moduledoc """
  Which OAuth scope each MCP tool needs.

  `mcp:read` and `mcp:write` are independent: write does not imply read. Every
  tool the server exposes must appear here; a test checks the two lists match.
  """

  @read "mcp:read"
  @write "mcp:write"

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
    "get_verify_run" => @read,
    "answer_review_item" => @write,
    "complete_review_task" => @write,
    "ready_change_request" => @write,
    "close_change_request" => @write,
    "reopen_change_request" => @write
  }

  @doc "Every MCP scope."
  @spec scopes() :: [String.t()]
  def scopes, do: [@read, @write]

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
  Checks a JSON-RPC request, or a batch of them, against the granted scopes.

  A `tools/call` needs its tool's scope. Everything else, including a call to
  a tool that does not exist, needs any one MCP scope. Returns the missing
  scopes when the request is not allowed.
  """
  @spec authorize(term(), [String.t()]) :: :ok | {:error, [String.t()]}
  def authorize(_request, []), do: {:error, scopes()}

  def authorize(batch, granted) when is_list(batch) do
    Enum.find_value(batch, :ok, fn request ->
      case authorize(request, granted) do
        :ok -> nil
        {:error, _missing} = refused -> refused
      end
    end)
  end

  def authorize(%{"method" => "tools/call", "params" => %{"name" => name}}, granted) do
    case Map.fetch(@tool_scopes, name) do
      {:ok, scope} -> if scope in granted, do: :ok, else: {:error, [scope]}
      :error -> :ok
    end
  end

  def authorize(_request, _granted), do: :ok
end
