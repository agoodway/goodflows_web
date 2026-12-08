defmodule GoodFlowsWeb.Schemas.StoredChangeState do
  @moduledoc "OpenAPI schema: a stored change's state."
  require OpenApiSpex

  alias GoodFlows.StoredChanges.Change

  OpenApiSpex.schema(%{
    title: "StoredChangeState",
    description:
      "The server-owned state of a stored change, from `backlog` to `done`, or `abandoned`.",
    type: :string,
    enum: Change.states()
  })
end
