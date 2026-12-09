defmodule GoodFlowsWeb.Schemas.StoredChangeValidateRequest do
  @moduledoc "OpenAPI schema: files to validate without storing them."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.StoredChangeArtifact
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeValidateRequest",
    description:
      "Exactly `files` and optional `artifacts`, as a push carries them; any other key is `422`.",
    type: :object,
    required: [:files],
    additionalProperties: false,
    properties: %{
      files: %Schema{
        type: :object,
        additionalProperties: %Schema{type: :string},
        description: "Path within the change to file text"
      },
      artifacts: %Schema{type: :array, items: StoredChangeArtifact, maxItems: 200}
    }
  })
end
