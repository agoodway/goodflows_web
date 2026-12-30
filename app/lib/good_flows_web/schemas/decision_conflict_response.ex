defmodule GoodFlowsWeb.Schemas.DecisionConflictResponse do
  @moduledoc "OpenAPI schema for a `409` of the question routes."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "DecisionConflictResponse",
    description: """
    `error` is `already_answered` (the question has another answer, which stands) or
    `too_many_questions` (the change request holds 200). It is absent when the change request
    is `closed` or `merged`. Nothing was stored.
    """,
    type: :object,
    required: [:errors],
    properties: %{
      errors: %Schema{
        type: :object,
        required: [:detail],
        properties: %{
          detail: %Schema{type: :string},
          error: %Schema{type: :string, enum: ~w(already_answered too_many_questions)}
        }
      }
    }
  })
end
