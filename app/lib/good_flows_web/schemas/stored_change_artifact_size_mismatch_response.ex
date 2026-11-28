defmodule GoodFlowsWeb.Schemas.StoredChangeArtifactSizeMismatchResponse do
  @moduledoc "OpenAPI schema: the `422` for a stored or reserved digest declared with another size."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeArtifactSizeMismatchResponse",
    description:
      "`error` is `artifact_size_mismatch`, with the digest and the size the project stores it with.",
    type: :object,
    required: [:errors],
    properties: %{
      errors: %Schema{
        type: :object,
        required: [:error, :detail, :sha256, :size],
        properties: %{
          error: %Schema{type: :string, enum: ["artifact_size_mismatch"]},
          detail: %Schema{type: :string},
          sha256: %Schema{type: :string, pattern: "^[0-9a-f]{64}$"},
          size: %Schema{type: :integer, minimum: 1}
        }
      }
    }
  })
end
