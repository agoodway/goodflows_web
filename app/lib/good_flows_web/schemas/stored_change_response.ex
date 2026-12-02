defmodule GoodFlowsWeb.Schemas.StoredChangeResponse do
  @moduledoc "OpenAPI schema: A stored change's latest version with its files and linked change requests."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.{
    StoredChangeArtifact,
    StoredChangeFile,
    StoredChangeLink,
    StoredChangeVersion
  }

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeResponse",
    description: "A stored change's latest version with its files and linked change requests.",
    type: :object,
    required: [:data],
    properties: %{
      data: %Schema{
        type: :object,
        required:
          StoredChangeVersion.required() ++ [:links, :files, :artifacts, :change_requests],
        properties:
          Map.merge(StoredChangeVersion.properties(), %{
            links: StoredChangeVersion.links(),
            files: %Schema{type: :array, items: StoredChangeFile},
            artifacts: %Schema{type: :array, items: StoredChangeArtifact},
            change_requests: %Schema{type: :array, items: StoredChangeLink}
          })
      }
    }
  })
end
