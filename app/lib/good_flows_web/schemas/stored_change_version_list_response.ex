defmodule GoodFlowsWeb.Schemas.StoredChangeVersionListResponse do
  @moduledoc "OpenAPI schema: one page of a stored change's versions."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.StoredChangeVersion
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeVersionListResponse",
    description:
      "Versions newest first, without files; `latest` is true only for the latest. " <>
        "Public keys see only `version`, `valid`, `archived`, `approved`, `pushed_at`, `source`, " <>
        "`latest` and " <>
        "`pushed_by` null; `change_id`, `type`, `size`, `door`, `capabilities` and `depends_on` " <>
        "are for private keys.",
    type: :object,
    required: [:data, :next_cursor],
    properties: %{
      data: %Schema{
        type: :array,
        items: %Schema{
          type: :object,
          required: [
            :version,
            :valid,
            :archived,
            :approved,
            :pushed_at,
            :source,
            :pushed_by,
            :latest
          ],
          properties:
            StoredChangeVersion.properties()
            |> Map.delete(:validation)
            |> Map.merge(%{
              latest: %Schema{type: :boolean},
              valid: %Schema{
                type: :boolean,
                nullable: true,
                description: "The version's `validation.valid`; null when not validated"
              }
            })
        }
      },
      next_cursor: %Schema{type: :string, nullable: true}
    }
  })
end
