defmodule GoodFlowsWeb.Schemas.StoredChangePriority do
  @moduledoc "OpenAPI schema: a stored change's priority."
  require OpenApiSpex

  alias GoodFlows.StoredChanges.Change

  OpenApiSpex.schema(%{
    title: "StoredChangePriority",
    description:
      "A stored change's priority. Every change starts at `none`; sorting by priority puts " <>
        "`urgent` first and `none` last.",
    type: :string,
    enum: Change.priorities()
  })
end
