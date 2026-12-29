defmodule GoodFlowsWeb.Schemas.MergeQueueJoinRequest do
  @moduledoc "OpenAPI schema for joining a merge line."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "MergeQueueJoinRequest",
    type: :object,
    additionalProperties: false,
    required: [:head, :target_branch],
    properties: %{
      head: %Schema{
        type: :string,
        pattern: "^([0-9a-f]{40}|[0-9a-f]{64})$",
        description: "The change request's last reported head"
      },
      target_branch: %Schema{
        type: :string,
        minLength: 1,
        maxLength: 256,
        description: "The change request's target branch"
      }
    }
  })
end
