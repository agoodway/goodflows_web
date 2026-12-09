defmodule GoodFlowsWeb.Schemas.ChangeTagUpdateRequest do
  @moduledoc "OpenAPI schema: the body that renames or recolors a tag."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ChangeTagUpdateRequest",
    description: """
    One or both of `name` and `color`, under the rules of creation, and no other key.
    """,
    type: :object,
    additionalProperties: false,
    minProperties: 1,
    properties: %{
      name: %Schema{type: :string, minLength: 1},
      color: GoodFlowsWeb.Schemas.ChangeTagColor
    },
    example: %{"name" => "api", "color" => "green"}
  })
end
