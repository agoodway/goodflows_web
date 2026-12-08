defmodule GoodFlowsWeb.Schemas.StoredChangeVersionResponse do
  @moduledoc "OpenAPI schema: one version with its files and the change's state."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.{
    StoredChangeArtifact,
    StoredChangeFile,
    StoredChangeState,
    StoredChangeVersion
  }

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeVersionResponse",
    description: "One version with its files and the change's `state`.",
    type: :object,
    required: [:data],
    properties: %{
      data: %Schema{
        type: :object,
        required: StoredChangeVersion.required() ++ [:links, :files, :artifacts, :state],
        properties:
          Map.merge(StoredChangeVersion.properties(), %{
            links: StoredChangeVersion.links(),
            files: %Schema{type: :array, items: StoredChangeFile},
            artifacts: %Schema{type: :array, items: StoredChangeArtifact},
            state: StoredChangeState
          })
      }
    }
  })
end
