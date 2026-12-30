defmodule GoodFlowsWeb.Schemas.QuestionRequest do
  @moduledoc "OpenAPI schema for asking a question."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "QuestionRequest",
    description:
      "Each text is 1 to 10,000 UTF-8 bytes and not only whitespace. A null " <>
        "`recommendation` or `risk` counts as absent. Any other key is `422`.",
    type: :object,
    required: [:question],
    additionalProperties: false,
    properties: %{
      question: %Schema{type: :string, minLength: 1, maxLength: 10_000},
      recommendation: %Schema{type: :string, minLength: 1, maxLength: 10_000, nullable: true},
      risk: %Schema{
        type: :string,
        enum: ["ordinary", "risky", nil],
        nullable: true,
        description: "`risky` when absent"
      }
    },
    example: %{
      "question" => "Should the export keep the v1 column names?",
      "recommendation" => "Keep them, and add the new ones beside them",
      "risk" => "ordinary"
    }
  })
end
