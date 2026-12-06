defmodule GoodFlowsWeb.Schemas.MergeResolutionResponse do
  @moduledoc "OpenAPI schema for a stored merge conflict resolution."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "MergeResolutionResponse",
    type: :object,
    required: [:data],
    properties: %{
      data: %Schema{
        type: :object,
        description:
          "The change request's resolution, stored at the lease's `head` and `base`. It " <>
            "applies until the change request gets a new head, is retargeted or closed, or " <>
            "acquires a lease again.",
        required: [
          :lease_id,
          :change_request,
          :head,
          :base,
          :commit,
          :paths,
          :patch_id,
          :reported_at
        ],
        properties: %{
          lease_id: %Schema{type: :string, format: :uuid},
          change_request: %Schema{
            type: :integer,
            minimum: 1,
            description: "Change request number"
          },
          head: %Schema{type: :string},
          base: %Schema{type: :string},
          commit: %Schema{type: :string},
          paths: %Schema{type: :array, items: %Schema{type: :string}, description: "Sorted"},
          patch_id: %Schema{type: :string, nullable: true},
          reported_at: %Schema{type: :string, format: :"date-time"}
        }
      }
    }
  })
end
