defmodule GoodFlowsWeb.Schemas.ReleaseRequest do
  @moduledoc "OpenAPI schema: the body that creates a draft release."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ReleaseRequest",
    description: "A draft release: its version, commit, optional Markdown notes and files.",
    type: :object,
    additionalProperties: false,
    required: [:version, :commit],
    properties: %{
      version: %Schema{
        type: :string,
        minLength: 1,
        maxLength: 128,
        pattern: "^[A-Za-z0-9][A-Za-z0-9._+-]*$",
        description: "Unique per project and case-sensitive. `latest` is reserved in any case."
      },
      commit: %Schema{type: :string, pattern: "^([0-9a-f]{40}|[0-9a-f]{64})$"},
      notes: %Schema{
        type: :string,
        maxLength: 102_400,
        description: "Markdown, at most 102,400 bytes; an empty string when absent"
      },
      files: %Schema{
        type: :array,
        maxItems: 100,
        items: GoodFlowsWeb.Schemas.ReleaseFile,
        description: "The release's files; an absent list is the same as []"
      }
    }
  })
end
