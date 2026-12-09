defmodule GoodFlowsWeb.Schemas.ReleaseListResponse do
  @moduledoc "OpenAPI schema: one page of releases."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ReleaseListResponse",
    description: "One page of releases, newest first.",
    type: :object,
    required: [:data, :next_cursor],
    properties: %{
      data: %Schema{type: :array, items: GoodFlowsWeb.Schemas.ReleaseSummary},
      next_cursor: %Schema{type: :string, nullable: true}
    }
  })
end
