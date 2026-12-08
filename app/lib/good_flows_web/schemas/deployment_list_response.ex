defmodule GoodFlowsWeb.Schemas.DeploymentListResponse do
  @moduledoc "OpenAPI schema: one page of deployments."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "DeploymentListResponse",
    description: "One page of deployments, newest first.",
    type: :object,
    required: [:data, :next_cursor],
    properties: %{
      data: %Schema{type: :array, items: GoodFlowsWeb.Schemas.Deployment},
      next_cursor: %Schema{type: :string, nullable: true}
    }
  })
end
