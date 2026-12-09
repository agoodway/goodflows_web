defmodule GoodFlowsWeb.Schemas.SpecsSnapshotResponse do
  @moduledoc "OpenAPI schema: The project's current specs snapshot."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "SpecsSnapshotResponse",
    description: "The project's current specs snapshot, its files as uploaded.",
    type: :object,
    required: [:data],
    properties: %{
      data: %Schema{
        type: :object,
        required: [:commit, :file_count, :uploaded_at, :files, :archived],
        properties: %{
          commit: %Schema{type: :string},
          file_count: %Schema{type: :integer, minimum: 0},
          uploaded_at: %Schema{type: :string, format: :"date-time"},
          files: %Schema{type: :object, additionalProperties: %Schema{type: :string}},
          archived: %Schema{type: :array, items: %Schema{type: :string}}
        }
      }
    }
  })
end
