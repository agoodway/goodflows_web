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
        "push makes in `ready_for_agent`, and `change_request` for a move a change request " <>
        "made, with that change request's `change_request_number` and its `verdict_state` " <>
        "after the action (its verdict at merge for a merge; null without a verdict); both are " <>
        "null on other moves. `version` is the version the move named, or null. `member` and " <>
        "`key_id` are the membership and key that made it, null once deleted and on every " <>
        "`change_request` move.",
    type: :object,
    required: [:data, :next_cursor],
    properties: %{
      data: %Schema{
        type: :array,
        items: %Schema{
          type: :object,
          required:
            ~w(from to cause version note change_request_number verdict_state member key_id moved_at)a,
          properties: %{
            from: %Schema{allOf: [StoredChangeState], nullable: true},
            to: StoredChangeState,
            cause: %Schema{type: :string, enum: ~w(person push change_request)},
            version: %Schema{type: :integer, minimum: 1, nullable: true},
            note: %Schema{type: :string, nullable: true},
            change_request_number: %Schema{type: :integer, minimum: 1, nullable: true},
            verdict_state: %Schema{
              type: :string,
              enum: ~w(pending blocked needs_review mergeable),
              nullable: true
            },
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
