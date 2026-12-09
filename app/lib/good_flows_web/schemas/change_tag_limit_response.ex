defmodule GoodFlowsWeb.Schemas.ChangeTagLimitResponse do
  @moduledoc """
  OpenAPI schema: a `422` of a tag create or edit, either the field errors of the body or
  `tag_limit`.
  """
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ChangeTagLimitResponse",
    description: """
    Either errors keyed by the field at fault (`name`, `color`, or `body` for the body as a
    whole, such as an unknown key), each a list of messages, or `error` `tag_limit` with a
    `detail`: the project already holds 500 tags, and nothing was created.
    """,
    type: :object,
    required: [:errors],
    properties: %{
      errors: %Schema{
        type: :object,
        properties: %{
          error: %Schema{type: :string, enum: ["tag_limit"]},
          detail: %Schema{type: :string}
        },
        additionalProperties: %Schema{
          oneOf: [%Schema{type: :array, items: %Schema{type: :string}}, %Schema{type: :string}]
        }
      }
    },
    example: %{
      "errors" => %{"name" => ["must not contain commas, which separate names in the tag filter"]}
    }
  })
end
