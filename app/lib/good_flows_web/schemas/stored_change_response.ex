defmodule GoodFlowsWeb.Schemas.StoredChangeResponse do
  @moduledoc "OpenAPI schema: A stored change's latest version with its files and linked change requests."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.{
    StoredChangeArtifact,
    StoredChangeFile,
    StoredChangeLink,
    StoredChangeState,
    StoredChangeVersion,
    StoredChangeWorkFields
  }

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeResponse",
    description:
      "A stored change's state, title, description and `approved_version` (null when no approval stands), " <>
        "its work fields (`assignee`, `priority`, `tags`, `updated_at`), its latest version with its files, and its linked change requests. A change with no " <>
        "version has the `type` it was created with, every other version field null, `links` null and no files or artifacts.",
    type: :object,
    required: [:data],
    properties: %{
      data: %Schema{
        type: :object,
        required:
          StoredChangeVersion.required() ++
            [
              :state,
              :title,
              :description,
              :approved_version,
              :links,
              :artifacts,
              :change_requests
            ] ++
            StoredChangeWorkFields.required(),
        properties:
          StoredChangeVersion.nullable_properties()
          |> Map.merge(StoredChangeWorkFields.properties())
          |> Map.merge(%{
            change_id: %Schema{type: :string, pattern: "^[a-z0-9][a-z0-9-]*$", maxLength: 64},
            state: StoredChangeState,
            title: %Schema{type: :string},
            description: %Schema{
              type: :string,
              nullable: true,
              description: "Plain text saying what the change is for; null when none"
            },
            approved_version: %Schema{type: :integer, minimum: 1, nullable: true},
            links: StoredChangeVersion.links(),
            files: %Schema{
              type: :array,
              items: StoredChangeFile,
              description: "Every file of the latest version; absent from a field edit's answer"
            },
            artifacts: %Schema{type: :array, items: StoredChangeArtifact},
            change_requests: %Schema{type: :array, items: StoredChangeLink}
          })
      }
    }
  })
end
