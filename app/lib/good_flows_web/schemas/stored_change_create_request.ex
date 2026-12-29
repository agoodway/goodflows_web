defmodule GoodFlowsWeb.Schemas.StoredChangeCreateRequest do
  @moduledoc "OpenAPI schema: creating a stored change."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeCreateRequest",
    description:
      "The new change's `id` (1 to 64 bytes matching `[a-z0-9][a-z0-9-]*`), `title` (1 to " <>
        "200 characters after trimming, no control characters; stored trimmed) and optional " <>
        "`description` (plain text of at most 4,000 characters after trimming, no U+0000; " <>
        "stored trimmed, null when blank).",
    type: :object,
    required: [:id, :title],
    additionalProperties: false,
    properties: %{
      id: %Schema{type: :string, pattern: "^[a-z0-9][a-z0-9-]*$", maxLength: 64},
      title: %Schema{type: :string, minLength: 1},
      description: %Schema{type: :string, nullable: true}
    }
  })
end
