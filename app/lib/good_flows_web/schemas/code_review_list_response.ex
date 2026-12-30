defmodule GoodFlowsWeb.Schemas.CodeReviewListResponse do
  @moduledoc "OpenAPI schema for a change request's code reviews, newest stored first."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "CodeReviewListResponse",
    type: :object,
    required: [:data],
    properties: %{
      data: %Schema{
        type: :array,
        maxItems: 100,
        items: GoodFlowsWeb.Schemas.CodeReviewSummary
      }
    }
  })
end
