defmodule GoodFlowsWeb.Schemas.ReleaseFile do
  @moduledoc "OpenAPI schema: one declared file of a release."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ReleaseFile",
    description:
      "A release file as declared. `name` is 1 to 255 bytes matching " <>
        "`[A-Za-z0-9][A-Za-z0-9._+-]*`, unique per release.",
    type: :object,
    additionalProperties: false,
    required: [:name, :size, :sha256, :content_type],
    properties: %{
      name: %Schema{
        type: :string,
        minLength: 1,
        maxLength: 255,
        pattern: "^[A-Za-z0-9][A-Za-z0-9._+-]*$"
      },
      size: %Schema{type: :integer, minimum: 1, maximum: 5_368_709_120},
      sha256: %Schema{type: :string, pattern: "^[0-9a-f]{64}$"},
      content_type: %Schema{
        type: :string,
        maxLength: 255,
        description: "A `type/subtype` media type"
      }
    }
  })
end
