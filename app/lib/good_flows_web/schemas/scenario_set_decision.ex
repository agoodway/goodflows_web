defmodule GoodFlowsWeb.Schemas.ScenarioSetDecision do
  @moduledoc "OpenAPI schema: An approve or reject decision on an intent set digest."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ScenarioSetDecision",
    description:
      "An approve or reject decision on an intent set digest. Public keys see `note` and `decided_by.user_id` as null.",
    type: :object,
    required: [:decision, :digest, :note, :decided_by, :decided_at, :channel, :change],
    properties: %{
      decision: %Schema{type: :string, enum: ~w(approve reject)},
      digest: %Schema{type: :string},
      note: %Schema{type: :string, nullable: true},
      decided_by: %Schema{
        type: :object,
        properties: %{user_id: %Schema{type: :string, nullable: true}}
      },
      decided_at: %Schema{type: :string, format: :"date-time"},
      channel: %Schema{
        type: :string,
        enum: ["cli", "dashboard", "mcp", "change"],
        description:
          "`change` for a change approval: recorded by an upload with `approval` `change`, " <>
            "attributed to the membership and key that pushed the linked change version. " <>
            "New values may be added; readers must accept unknown ones"
      },
      change: %Schema{
        type: :object,
        nullable: true,
        description:
          "The stored change version a change approval follows; null for every other decision",
        required: [:id, :version, :added],
        properties: %{
          id: %Schema{type: :string, description: "The change id"},
          version: %Schema{type: :integer, minimum: 1, description: "The change version"},
          added: %Schema{
            type: :array,
            items: %Schema{type: :string},
            description:
              "The ids of the scenarios the set adds to the file the change approval follows, " <>
                "in the set's order; empty for that exact file, and for a change approval " <>
                "recorded before this field existed"
          }
        }
      }
    }
  })
end
