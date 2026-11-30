defmodule GoodFlowsWeb.Schemas.StoredChangeArtifact do
  @moduledoc "OpenAPI schema: one artifact of a stored change version, or one declared by a push."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeArtifact",
    description: """
    An artifact under the change's `artifacts/` folder. `path` has every segment matching
    `[A-Za-z0-9][A-Za-z0-9._-]*`, at most 512 bytes; `size` is 1 to 52,428,800 bytes;
    `content_type` is a `type/subtype` media type of at most 255 bytes; `sha256` is 64
    lowercase hex characters. A version lists each digest with the `content_type` and
    `size` the project stored it with.
    """,
    type: :object,
    required: [:path, :size, :content_type, :sha256],
    additionalProperties: false,
    properties: %{
      path: %Schema{
        type: :string,
        pattern: "^artifacts(/[A-Za-z0-9][A-Za-z0-9._-]*)+$",
        maxLength: 512
      },
      size: %Schema{type: :integer, minimum: 1, maximum: 52_428_800},
      content_type: %Schema{type: :string, maxLength: 255},
      sha256: %Schema{type: :string, pattern: "^[0-9a-f]{64}$"}
    }
  })
end
