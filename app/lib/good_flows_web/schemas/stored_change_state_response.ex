defmodule GoodFlowsWeb.Schemas.StoredChangeStateResponse do
  @moduledoc "OpenAPI schema: a stored change's state after a move."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.StoredChangeState
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeStateResponse",
    description:
      "The change after the move: its state, title and `approved_version`, null when no " <>
        "approval stands.",
    type: :object,
    required: [:data],
    properties: %{
      data: %Schema{
        type: :object,
        required: [:change_id, :state, :title, :approved_version],
        properties: %{
          change_id: %Schema{type: :string},
          state: StoredChangeState,
          title: %Schema{type: :string},
          approved_version: %Schema{type: :integer, minimum: 1, nullable: true}
        }
      }
    }
  })
end
