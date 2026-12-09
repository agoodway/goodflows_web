defmodule GoodFlowsWeb.Schemas.SpecsSnapshotUploadResponse do
  @moduledoc "OpenAPI schema: The result of a specs snapshot upload."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "SpecsSnapshotUploadResponse",
    description:
      "The current snapshot after an upload; `unchanged` is true when the upload equalled it.",
    type: :object,
    required: [:data],
    properties: %{
      data: %Schema{
        type: :object,
        required: [:commit, :file_count, :uploaded_at, :unchanged],
        properties: %{
          commit: %Schema{type: :string},
          file_count: %Schema{type: :integer, minimum: 0},
          uploaded_at: %Schema{type: :string, format: :"date-time"},
          unchanged: %Schema{type: :boolean}
        }
      }
    }
  })
end
