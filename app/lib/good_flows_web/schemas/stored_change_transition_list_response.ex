defmodule GoodFlowsWeb.Schemas.StoredChangeTransitionListResponse do
  @moduledoc "OpenAPI schema: one page of a stored change's recorded moves."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.StoredChangeState
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeTransitionListResponse",
    description:
      "Moves newest first. The creation is a move from null to `backlog`. `cause` is `person` " <>
        "for a move made through the state route or a creation, and `push` for the move a " <>
        "push makes in `ready_for_agent`. `version` is the version the move named, or null. " <>
        "`member` and `key_id` are the membership and key that made it, null once deleted.",
    type: :object,
    required: [:data, :next_cursor],
    properties: %{
      data: %Schema{
        type: :array,
        items: %Schema{
          type: :object,
          required: ~w(from to cause version note member key_id moved_at)a,
          properties: %{
            from: %Schema{allOf: [StoredChangeState], nullable: true},
            to: StoredChangeState,
            cause: %Schema{type: :string, enum: ~w(person push)},
            version: %Schema{type: :integer, minimum: 1, nullable: true},
            note: %Schema{type: :string, nullable: true},
            member: %Schema{
              type: :object,
              nullable: true,
              properties: %{user_id: %Schema{type: :string}}
            },
            key_id: %Schema{type: :string, nullable: true},
            moved_at: %Schema{type: :string, format: :"date-time"}
          }
        }
      },
      next_cursor: %Schema{type: :string, nullable: true}
    }
  })
end
