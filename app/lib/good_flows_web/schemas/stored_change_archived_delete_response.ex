defmodule GoodFlowsWeb.Schemas.StoredChangeArchivedDeleteResponse do
  @moduledoc "OpenAPI schema: a stored change delete refused because the change has an archived version."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeArchivedDeleteResponse",
    description:
      "No change request links the change, and it has a version marked archived, so it " <>
        "cannot be deleted. `archived_version` is the latest archived version's number.",
    type: :object,
    required: [:errors],
    properties: %{
      errors: %Schema{
        type: :object,
        required: [:error, :archived_version, :detail],
        properties: %{
          error: %Schema{type: :string, enum: ["change_archived"]},
          archived_version: %Schema{type: :integer, minimum: 1},
          detail: %Schema{type: :string}
        }
      }
    },
    example: %{
      "errors" => %{
        "error" => "change_archived",
        "archived_version" => 2,
        "detail" =>
          "add-login has archived version 2, and an archived change cannot be deleted; " <>
            "an archive summary in a repository may point at that version. The change is " <>
            "kept, so start new work under a new change id"
      }
    }
  })
end
