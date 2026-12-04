defmodule GoodFlowsWeb.Schemas.ReviewAnswer do
  @moduledoc "OpenAPI schema for one stored review answer."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ReviewAnswer",
    type: :object,
    required: [
      :id,
      :item_id,
      :kind,
      :rule,
      :head,
      :answer,
      :option,
      :note,
      :channel,
      :carried_from,
      :reapplied_from
    ],
    properties: %{
      id: %Schema{type: :string},
      item_id: %Schema{type: :string},
      kind: %Schema{type: :string},
      rule: %Schema{type: :string},
      head: %Schema{type: :string, nullable: true},
      answer: %Schema{type: :string, enum: ~w(approve reject request_change choose)},
      option: %Schema{type: :string, nullable: true},
      note: %Schema{type: :string, nullable: true},
      channel: %Schema{
        type: :string,
        enum: ["cli", "dashboard", "mcp", "carried"],
        description:
          "`mcp` for an answer given through an MCP client. `carried` for an answer " <>
            "copied from the previous head because both heads reported the same " <>
            "`diff.patch_id`, or because the commits since the previous head touch only " <>
            "goodflows change and spec files and paths the policy ignores; its " <>
            "membership and key are the original's"
      },
      carried_from: %Schema{
        type: :object,
        nullable: true,
        description:
          "Null unless `channel` is `carried`: the answer it copied, that answer's head, " <>
            "when a person gave the original answer (kept through repeated carries), and " <>
            "the key that reported this head's Git facts",
        required: [:answer_id, :head, :answered_at, :push_key_id],
        properties: %{
          answer_id: %Schema{type: :string},
          head: %Schema{type: :string},
          answered_at: %Schema{type: :string, format: :"date-time"},
          push_key_id: %Schema{type: :string, nullable: true}
        }
      },
      reapplied_from: %Schema{
        type: :object,
        nullable: true,
        description:
          "Null unless a person re-applied this answer from an earlier head: the answer it " <>
            "copied and that answer's head, and the person (`answered_by`) and time " <>
            "(`answered_at`) of the original decision, which for a copied carried answer " <>
            "are those its `carried_from` leads back to",
        required: [:answer_id, :head, :answered_by, :answered_at],
        properties: %{
          answer_id: %Schema{type: :string},
          head: %Schema{type: :string},
          answered_by: %Schema{
            type: :object,
            required: [:user_id, :key_id],
            properties: %{
              user_id: %Schema{type: :string, nullable: true},
              key_id: %Schema{type: :string, nullable: true}
            }
          },
          answered_at: %Schema{type: :string, format: :"date-time"}
        }
      },
      answered_by: %Schema{
        type: :object,
        properties: %{
          user_id: %Schema{type: :string, nullable: true},
          key_id: %Schema{type: :string, nullable: true}
        }
      },
      inserted_at: %Schema{type: :string, format: :"date-time"}
    }
  })
end
