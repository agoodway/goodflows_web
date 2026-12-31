defmodule GoodFlowsWeb.Schemas.CodeReviewFinding do
  @moduledoc "OpenAPI schema for one finding of a `code-review/1` document."
  require OpenApiSpex

  alias GoodFlows.CodeReviews.Document
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "CodeReviewFinding",
    description: "An optional key is left out, never null.",
    type: :object,
    required: [:severity, :confidence, :title, :description],
    additionalProperties: false,
    properties: %{
      severity: %Schema{type: :string, enum: Document.severities()},
      confidence: %Schema{type: :string, enum: Document.confidences()},
      title: %Schema{
        type: :string,
        minLength: 1,
        maxLength: 300,
        description: "1 to 300 UTF-8 bytes, not blank"
      },
      description: %Schema{type: :string, minLength: 1, description: "Not blank"},
      path: %Schema{
        type: :string,
        minLength: 1,
        maxLength: 4096,
        description: "Relative path of 1 to 4,096 UTF-8 bytes without control characters"
      },
      line: %Schema{type: :integer, minimum: 1, description: "Only with `path`"},
      suggested_fix: %Schema{type: :string, minLength: 1, description: "Not blank"}
    }
  })
end
