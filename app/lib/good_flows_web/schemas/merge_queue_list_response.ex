defmodule GoodFlowsWeb.Schemas.MergeQueueListResponse do
  @moduledoc "OpenAPI schema for a project's merge lines."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "MergeQueueListResponse",
    type: :object,
    required: [:data],
    properties: %{
      data: %Schema{
        type: :array,
        items: GoodFlowsWeb.Schemas.MergeQueueEntry,
        description:
          "Every entry of the project, by `target_branch` and in arrival order within each"
      }
    }
  })
end
