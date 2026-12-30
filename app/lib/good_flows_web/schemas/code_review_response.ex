defmodule GoodFlowsWeb.Schemas.CodeReviewResponse do
  @moduledoc "OpenAPI schema for one code review."
  require OpenApiSpex

  OpenApiSpex.schema(%{
    title: "CodeReviewResponse",
    type: :object,
    required: [:data],
    properties: %{data: GoodFlowsWeb.Schemas.CodeReview}
  })
end
