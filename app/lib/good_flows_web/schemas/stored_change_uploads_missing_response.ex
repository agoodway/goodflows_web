defmodule GoodFlowsWeb.Schemas.StoredChangeUploadsMissingResponse do
  @moduledoc "OpenAPI schema: the `409` for a commit before every artifact is uploaded."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeUploadsMissingResponse",
    description:
      "`error` is `uploads_missing` and `paths` names each artifact not in the store with its " <>
        "declared size and SHA-256. The push stays committable.",
    type: :object,
    required: [:errors],
    properties: %{
      errors: %Schema{
        type: :object,
        required: [:error, :detail, :paths],
        properties: %{
          error: %Schema{type: :string, enum: ["uploads_missing"]},
          detail: %Schema{type: :string},
          paths: %Schema{type: :array, items: %Schema{type: :string}}
        }
      }
    }
  })
end
