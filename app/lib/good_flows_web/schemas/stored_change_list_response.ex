defmodule GoodFlowsWeb.Schemas.StoredChangeListResponse do
  @moduledoc "OpenAPI schema: one page of a project's stored changes."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.{StoredChangeLink, StoredChangeState}
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeListResponse",
    description:
      "Stored changes newest first by latest push time, or creation time for a change with " <>
        "no version, ties by id. The latest version's fields are null for a change with no " <>
        "version. " <>
        "A change pushed again while a client pages may be missed or repeated; follow the " <>
        "project event feed for live updates.",
    type: :object,
    required: [:data, :next_cursor],
    properties: %{
      data: %Schema{
        type: :array,
        items: %Schema{
          type: :object,
          required: ~w(change_id state title valid approved_version version size door
               capabilities depends_on last_pushed_at change_requests)a,
          properties: %{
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
          }
        }
      },
      next_cursor: %Schema{type: :string, nullable: true}
    }
  })
end
