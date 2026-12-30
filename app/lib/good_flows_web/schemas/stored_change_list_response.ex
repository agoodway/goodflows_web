defmodule GoodFlowsWeb.Schemas.StoredChangeListResponse do
  @moduledoc "OpenAPI schema: one page of a project's stored changes."
  require OpenApiSpex

  alias GoodFlows.StoredChanges.Change
  alias GoodFlowsWeb.Schemas.{StoredChangeLink, StoredChangeState, StoredChangeWorkFields}
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeListResponse",
    description:
      "Stored changes in the order the `sort` parameter names: by `updated_at` newest first " <>
        "(the default), by board order, or by priority. The latest version's fields are null " <>
        "for a change with no version. A change edited, pushed, moved or placed while a " <>
        "client pages may be missed or repeated; follow the project event feed for live " <>
        "updates.",
    type: :object,
    required: [:data, :next_cursor],
    properties: %{
      data: %Schema{
        type: :array,
        items: %Schema{
          type: :object,
          required:
            ~w(change_id state title valid approved_version version type size door
               capabilities depends_on last_pushed_at change_requests)a ++
              StoredChangeWorkFields.required(),
          properties:
            Map.merge(StoredChangeWorkFields.properties(), %{
              change_id: %Schema{type: :string},
              state: StoredChangeState,
              title: %Schema{type: :string},
              valid: %Schema{
                type: :boolean,
                nullable: true,
                description:
                  "The latest version's `validation.valid`; null when it is not validated or " <>
                    "the change has no version"
              },
              approved_version: %Schema{type: :integer, minimum: 1, nullable: true},
              version: %Schema{
                type: :integer,
                minimum: 1,
                nullable: true,
                description: "The latest version"
              },
              type: %Schema{
                type: :string,
                enum: Change.types(),
                description:
                  "The latest version's type, or the one the change was created with while it " <>
                    "has no version"
              },
              size: %Schema{type: :string, nullable: true},
              door: %Schema{type: :string, nullable: true},
              capabilities: %Schema{type: :array, items: %Schema{type: :string}, nullable: true},
              depends_on: %Schema{type: :array, items: %Schema{type: :string}, nullable: true},
              last_pushed_at: %Schema{type: :string, format: :"date-time", nullable: true},
              change_requests: %Schema{
                type: :array,
                items: StoredChangeLink,
                description:
                  "The project's change requests whose `change_id` is this id, by number; " <>
                    "empty when none"
              }
            })
        }
      },
      next_cursor: %Schema{type: :string, nullable: true}
    }
  })
end
