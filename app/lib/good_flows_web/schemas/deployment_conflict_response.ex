defmodule GoodFlowsWeb.Schemas.DeploymentConflictResponse do
  @moduledoc """
  OpenAPI schema for the `409` of a start whose `external_id` the project
  stores with another version, environment or url.
  """
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "DeploymentConflictResponse",
    description:
      "`deployment_id` is the stored deployment, which did not change, and `fields` names " <>
        "what differs from it.",
    type: :object,
    required: [:errors],
    properties: %{
      errors: %Schema{
        type: :object,
        required: [:detail, :error, :deployment_id, :fields],
        properties: %{
          detail: %Schema{type: :string},
          error: %Schema{type: :string, enum: ["external_id_conflict"]},
          deployment_id: %Schema{type: :string, format: :uuid},
          fields: %Schema{
            type: :array,
            minItems: 1,
            items: %Schema{type: :string, enum: ~w(version environment url)}
          }
        }
      }
    },
    example: %{
      "errors" => %{
        "detail" =>
          "Deployment 0b7e2c1d-3f4a-4b5c-8d6e-7f8091a2b3c4 already has this external_id " <>
            "with a different version; send its stored values again, or start a new " <>
            "deployment with a new external_id",
        "error" => "external_id_conflict",
        "deployment_id" => "0b7e2c1d-3f4a-4b5c-8d6e-7f8091a2b3c4",
        "fields" => ["version"]
      }
    }
  })
end
