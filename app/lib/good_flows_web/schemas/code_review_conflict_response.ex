defmodule GoodFlowsWeb.Schemas.CodeReviewConflictResponse do
  @moduledoc "OpenAPI schema for a `409` of posting a code review."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "CodeReviewConflictResponse",
    description: """
    `error` is `review_id_conflict` (the change request has a different review under this
    `review_id`), `change_request_not_active` (it is merged or closed) or `code_review_limit`
    (it holds 100 reviews). Nothing was stored.
    """,
    type: :object,
    required: [:errors],
    properties: %{
      errors: %Schema{
        type: :object,
        required: [:detail, :error],
        properties: %{
          detail: %Schema{type: :string},
          error: %Schema{
            type: :string,
            enum: ~w(review_id_conflict change_request_not_active code_review_limit)
          }
        }
      }
    }
  })
end
