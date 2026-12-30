defmodule GoodFlowsWeb.Schemas.CodeReviewRequest do
  @moduledoc "OpenAPI schema: a `code-review/1` document."
  require OpenApiSpex

  alias GoodFlows.CodeReviews.Document
  alias GoodFlowsWeb.Schemas.{CodeReviewFinding, CodeReviewParts}
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "CodeReviewRequest",
    description: "A `code-review/1` document. Any other key is `422`.",
    type: :object,
    required: [:format, :review_id, :commit, :dirty, :reviewer, :outcome, :findings, :report],
    additionalProperties: false,
    properties: %{
      format: %Schema{type: :string, enum: [Document.format()]},
      review_id: %Schema{
        type: :string,
        format: :uuid,
        description: "Made by the client, a lowercase canonical UUID, new for each review"
      },
      commit: %Schema{
        type: :string,
        pattern: "^([0-9a-f]{40}|[0-9a-f]{64})$",
        description: "The full reviewed commit"
      },
      dirty: %Schema{
        type: :boolean,
        description: "Whether the reviewed code included uncommitted changes"
      },
      reviewer: CodeReviewParts.reviewer(),
      outcome: %Schema{type: :string, enum: Document.outcomes()},
      findings: %Schema{
        type: :array,
        maxItems: Document.max_findings(),
        items: CodeReviewFinding
      },
      report: %Schema{
        type: :string,
        minLength: 1,
        maxLength: 1_048_576,
        description: "The full report as Markdown, at most 1,048,576 UTF-8 bytes, not blank"
      }
    }
  })
end
