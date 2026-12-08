defmodule GoodFlowsWeb.Schemas.StoredChangePushResponse do
  @moduledoc "OpenAPI schema: The version a push stored (201) or the unchanged latest version (200, duplicate true)."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.{StoredChangeState, StoredChangeVersion}
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangePushResponse",
    description:
      "The version a push stored (201) or the unchanged latest version (200, duplicate true), " <>
        "with the change's `state` and `approved_version` after the push.",
    type: :object,
    required: [:data],
    properties: %{
      data: %Schema{
        type: :object,
        required:
          StoredChangeVersion.required() ++
            [:duplicate, :replaced_version, :state, :approved_version],
        properties:
          Map.merge(StoredChangeVersion.properties(), %{
            duplicate: %Schema{type: :boolean},
            state: StoredChangeState,
            approved_version: %Schema{type: :integer, minimum: 1, nullable: true},
            replaced_version: %Schema{
              type: :integer,
              nullable: true,
              description:
                "The version that was latest before the push: null for a change with no version, " <>
                  "the latest version for a duplicate"
            }
          })
      }
    }
  })
end
