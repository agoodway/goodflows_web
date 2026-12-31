defmodule GoodFlowsWeb.Schemas.CodeReviewSummary do
  @moduledoc "OpenAPI schema for a stored code review in a list."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.CodeReviewParts

  OpenApiSpex.schema(%{
    title: "CodeReviewSummary",
    type: :object,
    required: Map.keys(CodeReviewParts.summary()),
    properties: CodeReviewParts.summary()
  })
end
