defmodule GoodFlowsWeb.Schemas.DeploymentResponse do
  @moduledoc "OpenAPI schema: one deployment."
  require OpenApiSpex

  OpenApiSpex.schema(%{
    title: "DeploymentResponse",
    description: "One deployment.",
    type: :object,
    required: [:data],
    properties: %{data: GoodFlowsWeb.Schemas.Deployment}
  })
end
