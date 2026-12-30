defmodule GoodFlowsWeb.Schemas.MergeQueueEntryResponse do
  @moduledoc "OpenAPI schema for one merge queue entry, or none."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.MergeQueueEntry

  OpenApiSpex.schema(%{
    title: "MergeQueueEntryResponse",
    type: :object,
    required: [:data],
    properties: %{
      data: %OpenApiSpex.Schema{
        nullable: true,
        allOf: [MergeQueueEntry],
        description: "The entry, or null when the change request is not in line"
      }
    }
  })
end
