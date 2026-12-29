defmodule GoodFlowsWeb.Schemas.StoredChangeUpdateRequest do
  @moduledoc "OpenAPI schema: editing a stored change's work fields."
  require OpenApiSpex

  alias GoodFlows.StoredChanges.Change
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeUpdateRequest",
    description: """
    One or more of the fields, and no other key; only the fields sent change. `title` and
    `description` follow the rules of creation, and a null or blank `description` clears it.
    `assignee` is the email of a member of the account, matched
    ignoring case, or null to unassign. `tags` is the full list of the change's tag names,
    matched ignoring case, at most 20, and replaces its tags. `rank` holds exactly one of
    `before` and `after`, the id of another change of the project, and places the change
    directly before or after it in the board order.
    """,
    type: :object,
    minProperties: 1,
    additionalProperties: false,
    properties: %{
      title: %Schema{type: :string, minLength: 1},
      description: %Schema{type: :string, nullable: true},
      assignee: %Schema{type: :string, nullable: true},
      priority: %Schema{type: :string, enum: Change.priorities()},
      tags: %Schema{type: :array, items: %Schema{type: :string}, maxItems: 20},
      rank: %Schema{
        type: :object,
        minProperties: 1,
        maxProperties: 1,
        additionalProperties: false,
        properties: %{
          before: %Schema{type: :string, description: "Place the change directly before this id"},
          after: %Schema{type: :string, description: "Place the change directly after this id"}
        }
      }
    },
    example: %{"priority" => "high", "tags" => ["backend"], "rank" => %{"before" => "add-login"}}
  })
end
