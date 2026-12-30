defmodule GoodFlowsWeb.Schemas.ProjectArchivedResponse do
  @moduledoc """
  OpenAPI schema for the `409` a write to an archived project answers
  (`GoodFlowsWeb.Plugs.RefuseArchivedProject`).
  """
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ProjectArchivedResponse",
    description:
      "The project is archived and takes no writes until an owner or admin unarchives it " <>
        "with `POST /api/v1/projects/{project}/unarchive`. Nothing was changed.",
    type: :object,
    required: [:errors],
    properties: %{
      errors: %Schema{
        type: :object,
        required: [:error, :detail],
        properties: %{
          error: %Schema{type: :string, enum: ["project_archived"]},
          detail: %Schema{type: :string}
        }
      }
    },
    example: %{
      "errors" => %{
        "error" => "project_archived",
        "detail" =>
          "Project goodcases is archived, so it takes no writes. An owner or admin of the " <>
            "account must unarchive it first (POST /api/v1/projects/goodcases/unarchive)."
      }
    }
  })
end
