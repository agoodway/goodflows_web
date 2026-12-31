defmodule GoodFlowsWeb.MCP.RequestMeta do
  @moduledoc """
  Keeps a tool call's request `_meta` out of its arguments.

  Arbor copies `params._meta` into the arguments a tool gets, where it looks
  the same as an `_meta` the caller put there. Without the copy, an `_meta`
  among the arguments is always the caller's own, so a tool can refuse it.
  The request's `_meta`, such as its `progressToken`, is still in
  `Arbor.MCP.Server.Context`, which is built before this runs.
  """

  @behaviour Arbor.MCP.Server.Middleware

  @impl true
  def call(%{method: "tools/call", params: params} = request, next, _opts),
    do: next.(%{request | params: Map.delete(params, "_meta")})

  def call(request, next, _opts), do: next.(request)
end
