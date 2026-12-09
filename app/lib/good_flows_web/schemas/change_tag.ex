defmodule GoodFlowsWeb.Schemas.ChangeTag do
  @moduledoc "OpenAPI schema: a tag of a project, with its name and color."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ChangeTag",
    description: "A tag of the project. `name` is unique in the project ignoring case.",
    type: :object,
    required: [:name, :color],
    properties: %{
      name: %Schema{type: :string, minLength: 1, maxLength: 50},
      color: GoodFlowsWeb.Schemas.ChangeTagColor
    },
    example: %{"name" => "backend", "color" => "gray"}
  })
end
