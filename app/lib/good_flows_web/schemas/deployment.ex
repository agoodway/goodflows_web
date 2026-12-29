defmodule GoodFlowsWeb.Schemas.Deployment do
  @moduledoc "OpenAPI schema: one deployment."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "Deployment",
    description:
      "A deployment of a published release to an environment. `status` starts " <>
        "`in_progress` and is set once to `succeeded` or `failed`, with `finished_at`.",
    type: :object,
    required: [
      :id,
      :version,
      :commit,
      :environment,
      :status,
      :url,
      :external_id,
      :started_at,
      :finished_at
    ],
    properties: %{
      id: %Schema{type: :string, format: :uuid},
      version: %Schema{type: :string, description: "The deployed release's version"},
      commit: %Schema{
        type: :string,
        description: "The deployed release's full commit SHA: 40 or 64 lowercase hex characters"
      },
      environment: %Schema{type: :string},
      status: %Schema{type: :string, enum: ~w(in_progress succeeded failed)},
      url: %Schema{type: :string, nullable: true},
      external_id: %Schema{
        type: :string,
        nullable: true,
        description: "The caller's own id for the deployment, unique in its environment"
      },
      started_at: %Schema{type: :string, format: :"date-time"},
      finished_at: %Schema{type: :string, format: :"date-time", nullable: true}
    }
  })
end
