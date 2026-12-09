defmodule GoodFlowsWeb.Schemas.DeploymentStatusRequest do
  @moduledoc "OpenAPI schema: the body that finishes a deployment."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "DeploymentStatusRequest",
    description: "The outcome of an `in_progress` deployment.",
    type: :object,
    additionalProperties: false,
    required: [:status],
    properties: %{
      status: %Schema{type: :string, enum: ~w(succeeded failed)}
    }
  })
end
