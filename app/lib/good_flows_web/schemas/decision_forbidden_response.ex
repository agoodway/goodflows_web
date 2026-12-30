defmodule GoodFlowsWeb.Schemas.DecisionForbiddenResponse do
  @moduledoc "OpenAPI schema for a `403` of the answer and merge approval routes."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "DecisionForbiddenResponse",
    description: """
    `error` is `orchestrator_forbidden` (the review policy's limits refuse the orchestrator
    this decision; `detail` names the setting) or `not_orchestrator` (only the project's
    orchestrator approves a merge). It is absent for a public or cache key. Nothing was
    stored.
    """,
    type: :object,
    required: [:errors],
    properties: %{
      errors: %Schema{
        type: :object,
        required: [:detail],
        properties: %{
          detail: %Schema{type: :string},
          error: %Schema{type: :string, enum: ~w(orchestrator_forbidden not_orchestrator)}
        }
      }
    }
  })
end
