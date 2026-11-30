defmodule GoodFlowsWeb.Schemas.StoredChangePendingPushResponse do
  @moduledoc "OpenAPI schema: the `202` for a push with artifact digests the project does not store."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangePendingPushResponse",
    description: """
    A pending push: no version exists yet. PUT each upload's bytes to its `url` with exactly
    its `headers` (size, content type and SHA-256 are signed in), then commit `push_id` before
    `expires_at`. `paths` lists every declared path with the upload's digest. Presigned URLs
    are bearer credentials.
    """,
    type: :object,
    required: [:data],
    properties: %{
      data: %Schema{
        type: :object,
        required: [:push_id, :expires_at, :uploads],
        properties: %{
          push_id: %Schema{type: :string, format: :uuid},
          expires_at: %Schema{type: :string, format: :"date-time"},
          uploads: %Schema{
            type: :array,
            items: %Schema{
              type: :object,
              required: [:sha256, :paths, :url, :headers],
              properties: %{
                sha256: %Schema{type: :string, pattern: "^[0-9a-f]{64}$"},
                paths: %Schema{type: :array, items: %Schema{type: :string}},
                url: %Schema{type: :string},
                headers: %Schema{type: :object, additionalProperties: %Schema{type: :string}}
              }
            }
          }
        }
      }
    }
  })
end
