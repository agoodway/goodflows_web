defmodule GoodFlowsWeb.Schemas.MergeQueueEntry do
  @moduledoc "OpenAPI schema for a change request's place in a merge line."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "MergeQueueEntry",
    description:
      "A change request waiting for the merge slot of its project's `target_branch`, bound " <>
        "to the `head` it joined at. Only the `ready` entry may acquire the slot, until " <>
        "`claim_by`.",
    type: :object,
    required: [:entry_id, :change_request, :head, :target_branch, :position, :state, :claim_by],
    properties: %{
      entry_id: %Schema{
        type: :string,
        description:
          "Opaque ID of this enrollment: the same on a repeated join, new after leaving and " <>
            "joining again. Pass it as `queue_entry` when acquiring."
      },
      change_request: %Schema{type: :integer, minimum: 1, description: "Change request number"},
      head: %Schema{type: :string, description: "The head the change request joined at"},
      target_branch: %Schema{type: :string},
      position: %Schema{
        type: :integer,
        minimum: 1,
        description: "One-based place in the line of `target_branch`"
      },
      state: %Schema{
        type: :string,
        enum: ~w(waiting ready),
        description: "`ready`: the slot is free and this change request may acquire it"
      },
      claim_by: %Schema{
        type: :string,
        format: :"date-time",
        nullable: true,
        description:
          "When `ready`: the turn ends at this time, five minutes after it began, and the " <>
            "line moves on. Null while `waiting`."
      }
    }
  })
end
