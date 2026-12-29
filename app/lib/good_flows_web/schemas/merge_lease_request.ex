defmodule GoodFlowsWeb.Schemas.MergeLeaseRequest do
  @moduledoc "OpenAPI schema for a merge lease acquire."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "MergeLeaseRequest",
    type: :object,
    additionalProperties: false,
    required: [:head, :base],
    properties: %{
      head: %Schema{
        type: :string,
        pattern: "^([0-9a-f]{40}|[0-9a-f]{64})$",
        description: "The change request's last reported head"
      },
      base: %Schema{
        type: :string,
        pattern: "^([0-9a-f]{40}|[0-9a-f]{64})$",
        description: "The target branch commit the client will merge onto"
      },
      queue_entry: %Schema{
        type: :string,
        minLength: 1,
        description:
          "The `entry_id` of the change request's `ready` merge queue entry. The acquire " <>
            "then succeeds only for that turn: a turn that was replaced, is still waiting, " <>
            "or expired is `409` `stale_queue_entry`, with no lease granted."
      }
    }
  })
end
