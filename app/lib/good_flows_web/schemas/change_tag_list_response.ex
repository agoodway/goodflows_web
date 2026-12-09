defmodule GoodFlowsWeb.Schemas.ChangeTagListResponse do
  @moduledoc "OpenAPI schema: every tag of a project, ordered by name ignoring case."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ChangeTagListResponse",
    type: :object,
    required: [:data],
    properties: %{data: %Schema{type: :array, items: GoodFlowsWeb.Schemas.ChangeTag}}
  })
end
