defmodule GoodFlowsWeb.Schemas.StoredChangeUpdateErrorResponse do
  @moduledoc """
  OpenAPI schema: a `422` of a stored change field edit, either the field errors of the body
  or `unknown_assignee`, `unknown_tag` or `unknown_neighbor`.
  """
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeUpdateErrorResponse",
    description: """
    Either errors keyed by the field at fault (`title`, `assignee`, `priority`, `tags`, `rank`,
    or `body` for the body as a whole), each a list of messages, or an `error` with a
    `detail`: `unknown_assignee` (no member of the account has the email),
    `unknown_tag` (`names` lists every name the project has no tag for; no tag is created) or
    `unknown_neighbor` (`rank` names no other change of the project). Nothing changed.
    """,
    type: :object,
    required: [:errors],
    properties: %{
      errors: %Schema{
        type: :object,
        properties: %{
          error: %Schema{
            type: :string,
            enum: ["unknown_assignee", "unknown_tag", "unknown_neighbor"]
          },
          names: %Schema{type: :array, items: %Schema{type: :string}},
          detail: %Schema{type: :string}
        },
        additionalProperties: %Schema{
          oneOf: [%Schema{type: :array, items: %Schema{type: :string}}, %Schema{type: :string}]
        }
      }
    },
    example: %{
      "errors" => %{
        "error" => "unknown_tag",
        "names" => ["bakend"],
        "detail" => "The project has no tag named bakend; create the tag first, or fix the name"
      }
    }
  })
end
