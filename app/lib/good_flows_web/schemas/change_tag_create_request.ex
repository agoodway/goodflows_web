defmodule GoodFlowsWeb.Schemas.ChangeTagCreateRequest do
  @moduledoc "OpenAPI schema: the body that creates a tag."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ChangeTagCreateRequest",
    description: """
    `name` is 1 to 50 characters after trimming, stored trimmed, with no control characters,
    no commas, and not made only of `.` characters. `color` is `gray` when not sent. No other
    key is allowed.
    """,
    type: :object,
    additionalProperties: false,
    required: [:name],
    properties: %{
      name: %Schema{type: :string, minLength: 1},
      color: GoodFlowsWeb.Schemas.ChangeTagColor
    },
    example: %{"name" => "needs review", "color" => "pink"}
  })
end
