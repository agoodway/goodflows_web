defmodule GoodFlowsWeb.Schemas.MergeApprovalResponse do
  @moduledoc "OpenAPI schema for the orchestrator's merge approval, or none."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "MergeApprovalResponse",
    type: :object,
    required: [:data],
    properties: %{
      data: %Schema{
        type: :object,
        nullable: true,
        description: "Null when the orchestrator has not approved the merge",
        required: [:approved_by, :approved_at, :note],
        properties: %{
          approved_by: GoodFlowsWeb.Schemas.DecisionMaker,
          approved_at: %Schema{type: :string, format: :"date-time"},
          note: %Schema{type: :string, nullable: true}
        }
      }
    }
  })
end
