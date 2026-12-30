defmodule GoodFlowsWeb.Schemas.StoredChangeCreateRequest do
  @moduledoc "OpenAPI schema: creating a stored change."
  require OpenApiSpex

  alias GoodFlows.StoredChanges.Change
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeCreateRequest",
    description:
      "The new change's `id` (1 to 64 bytes matching `[a-z0-9][a-z0-9-]*`), `title` (1 to " <>
        "200 characters after trimming, no control characters; stored trimmed) an optional " <>
        "`description` (plain text of at most 4,000 characters after trimming, no U+0000; " <>
        "stored trimmed, null when blank) and an optional `type`.",
    type: :object,
    required: [:id, :title],
    additionalProperties: false,
    properties: %{
      id: %Schema{type: :string, pattern: "^[a-z0-9][a-z0-9-]*$", maxLength: 64},
      title: %Schema{type: :string, minLength: 1},
      description: %Schema{type: :string, nullable: true},
      type: %Schema{
        type: :string,
        enum: Change.types(),
        default: "feature",
        description: "What kind of work the change is until its first push; then `change.md` says"
      }
    }
  })
end
