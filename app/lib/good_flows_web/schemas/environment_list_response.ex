defmodule GoodFlowsWeb.Schemas.EnvironmentListResponse do
  @moduledoc "OpenAPI schema: a project's environments with their current release."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "EnvironmentListResponse",
    description:
      "Every environment the project has any deployment for, sorted by name. `current` is " <>
        "the environment's latest succeeded deployment (the one that finished last), or null " <>
        "when none succeeded; `in_progress` and `failed` deployments never become current.",
    type: :object,
    required: [:data],
    properties: %{
      data: %Schema{
        type: :array,
        items: %Schema{
          title: "Environment",
          type: :object,
          required: [:name, :current],
          properties: %{
            name: %Schema{type: :string},
            current: %Schema{
              type: :object,
              nullable: true,
              required: [:version, :deployment_id, :deployed_at],
              properties: %{
                version: %Schema{type: :string},
                deployment_id: %Schema{type: :string, format: :uuid},
                deployed_at: %Schema{
                  type: :string,
                  format: :"date-time",
                  description: "The deployment's `finished_at`"
                }
              }
            }
          }
        }
      }
    }
  })
end
