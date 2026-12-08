defmodule GoodFlowsWeb.Schemas.ReleaseResponse do
  @moduledoc "OpenAPI schema: one release with its notes and files."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ReleaseResponse",
    description: """
    One release with its notes and files. A create response adds `uploads`: one presigned
    PUT per file of a draft (empty for a published release). PUT each file to its
    `upload_url` with exactly its `upload_headers`. Presigned URLs are bearer credentials.
    `expires_at` is when a draft expires (null once published).
    """,
    type: :object,
    required: [:data],
    properties: %{
      data: %Schema{
        type: :object,
        required: [
          :version,
          :commit,
          :status,
          :notes,
          :published_at,
          :inserted_at,
          :expires_at,
          :file_count,
          :files
        ],
        properties: %{
          version: %Schema{type: :string},
          commit: %Schema{type: :string},
          status: %Schema{type: :string, enum: ~w(draft published)},
          notes: %Schema{type: :string},
          published_at: %Schema{type: :string, format: :"date-time", nullable: true},
          inserted_at: %Schema{type: :string, format: :"date-time"},
          expires_at: %Schema{type: :string, format: :"date-time", nullable: true},
          file_count: %Schema{type: :integer},
          files: %Schema{type: :array, items: GoodFlowsWeb.Schemas.ReleaseFile},
          uploads: %Schema{
            type: :array,
            items: %Schema{
              type: :object,
              required: [:name, :upload_url, :upload_headers, :upload_url_expires_at],
              properties: %{
                name: %Schema{type: :string},
                upload_url: %Schema{type: :string},
                upload_headers: %Schema{
                  type: :object,
                  additionalProperties: %Schema{type: :string}
                },
                upload_url_expires_at: %Schema{type: :string, format: :"date-time"}
              }
            }
          }
        }
      }
    }
  })
end
