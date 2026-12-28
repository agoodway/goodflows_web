defmodule GoodFlowsWeb.Schemas.DeploymentRequest do
  @moduledoc "OpenAPI schema: the body that starts a deployment."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "DeploymentRequest",
    description:
      "The published release to deploy, the environment, and an optional URL and external id.",
    type: :object,
    additionalProperties: false,
    required: [:version, :environment],
    properties: %{
      version: %Schema{
        type: :string,
        description: "The version of a published release of the project"
      },
      environment: %Schema{
        type: :string,
        minLength: 1,
        description:
          "1 to 64 UTF-8 bytes, no control characters, not only whitespace, such as `production`"
      },
      url: %Schema{
        type: :string,
        nullable: true,
        description: "An `http` or `https` URL of at most 2,048 bytes"
      },
      external_id: %Schema{
        type: :string,
        nullable: true,
        minLength: 1,
        maxLength: 128,
        pattern: "^[A-Za-z0-9][A-Za-z0-9._:-]*$",
        description:
          "Your own id for this deployment, case-sensitive and unique in the environment, " <>
            "so that sending the same body again returns the stored deployment"
      }
    }
  })
end
