defmodule GoodFlowsWeb.Schemas.ChangeTagConflictResponse do
  @moduledoc "OpenAPI schema: the `409` `tag_exists` a tag create or rename is refused with."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ChangeTagConflictResponse",
    description: """
    `tag_exists`: another tag of the project has the name, ignoring case. `name` and `color`
    are that tag's. Nothing was created or changed.
    """,
    type: :object,
    required: [:errors],
    properties: %{
      errors: %Schema{
        type: :object,
        required: [:error, :detail, :name, :color],
        properties: %{
          error: %Schema{type: :string, enum: ["tag_exists"]},
          detail: %Schema{type: :string},
          name: %Schema{type: :string},
          color: GoodFlowsWeb.Schemas.ChangeTagColor
        }
      }
    },
    example: %{
      "errors" => %{
        "error" => "tag_exists",
        "name" => "Backend",
        "color" => "gray",
        "detail" =>
          "The project already has a tag with this name, ignoring case; use that tag, or " <>
            "choose another name"
      }
    }
  })
end
