defmodule GoodFlowsWeb.Schemas.SpecsSnapshotRequest do
  @moduledoc "OpenAPI schema: A project's durable specs at a commit."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "SpecsSnapshotRequest",
    description:
      "Every `goodflows/specs/<capability>/spec.md` of the repository at `commit`, and the " <>
        "ids of the changes archived in the repository.",
    type: :object,
    required: [:commit, :files, :archived],
    additionalProperties: false,
    properties: %{
      commit: %Schema{type: :string, pattern: "^[0-9a-f]{7,64}$"},
      files: %Schema{
        type: :object,
        description:
          "Path to spec text: at most 500 files and 8,388,608 UTF-8 bytes of text; each " <>
            "path `goodflows/specs/<capability>/spec.md` and each text with a " <>
            "`## Requirements` heading and no U+0000",
        maxProperties: 500,
        additionalProperties: %Schema{type: :string}
      },
      archived: %Schema{
        type: :array,
        description: "Ids of the changes under `goodflows/changes/archive/`, each once",
        maxItems: 10_000,
        uniqueItems: true,
        items: %Schema{type: :string, pattern: "^[a-z0-9][a-z0-9-]*$", maxLength: 64}
      }
    }
  })
end
