defmodule GoodFlowsWeb.Schemas.MergeResolutionRequest do
  @moduledoc "OpenAPI schema for a merge conflict resolution report."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  @sha "^([0-9a-f]{40}|[0-9a-f]{64})$"

  OpenApiSpex.schema(%{
    title: "MergeResolutionRequest",
    type: :object,
    additionalProperties: false,
    required: [:commit, :paths, :patch_id],
    properties: %{
      commit: %Schema{
        type: :string,
        pattern: @sha,
        description: "The merged commit that holds the resolution"
      },
      paths: %Schema{
        type: :array,
        minItems: 1,
        maxItems: 10_000,
        uniqueItems: true,
        items: %Schema{type: :string, minLength: 1, maxLength: 4096},
        description:
          "Every repo-relative path where the merged commit differs from the automatic merge: " <>
            "1 to 4,096 bytes each, relative, without control characters, the git-facts path rule"
      },
      patch_id: %Schema{
        type: :string,
        nullable: true,
        pattern: @sha,
        description:
          "`git patch-id --stable` of the diff from the automatic merge result to `commit`, " <>
            "limited to `paths`, or null when the client cannot compute it. Opaque to the server"
      }
    }
  })
end
