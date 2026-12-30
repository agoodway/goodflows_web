defmodule GoodFlowsWeb.Schemas.Project do
  @moduledoc "OpenAPI schema for a project."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.ProjectUpdateRequest
  alias OpenApiSpex.Schema

  @settings ProjectUpdateRequest.schema().properties

  OpenApiSpex.schema(%{
    title: "Project",
    description: "An account-owned project addressed by its slug. Recipes belong to a project.",
    type: :object,
    required:
      [:id, :slug, :public_url, :archived_at, :inserted_at, :updated_at] ++ Map.keys(@settings),
    properties:
      Map.merge(@settings, %{
        id: %Schema{type: :string, format: :uuid},
        slug: %Schema{type: :string, description: "Project slug, unique within the account"},
        public_url: %Schema{
          type: :string,
          format: :uri,
          nullable: true,
          description:
            "Absolute /p/:account/:project URL when public and not archived, null otherwise."
        },
        archived_at: %Schema{
          type: :string,
          format: :"date-time",
          nullable: true,
          description:
            "When the project was archived, or null while it is active. An archived project " <>
              "is left out of project lists and refuses writes (`409` `project_archived`)."
        },
        inserted_at: %Schema{type: :string, format: :"date-time"},
        updated_at: %Schema{type: :string, format: :"date-time"}
      }),
    example: %{
      "id" => "2b7e1d4c-5a6f-4c3b-8e9d-0a1b2c3d4e5f",
      "slug" => "goodcases",
      "default_branch" => "main",
      "visibility" => "private",
      "public_url" => nil,
      "archived_at" => nil,
      "name" => nil,
      "description" => nil,
      "homepage_url" => nil,
      "repository_url" => nil,
      "install_command" => nil,
      "inserted_at" => "2026-11-01T12:00:00.000000Z",
      "updated_at" => "2026-11-01T12:00:00.000000Z"
    }
  })
end
