defmodule GoodFlowsWeb.Schemas.ReviewReapplyRequest do
  @moduledoc "OpenAPI schema for re-applying earlier answers to review packet items."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ReviewReapplyRequest",
    description:
      "`head` is the current head. `item_ids` are 1 to 200 unique ids of items at that " <>
        "head whose `earlier_answer.reapplicable` is true. Any other key is `422`.",
    type: :object,
    required: [:head, :item_ids],
    additionalProperties: false,
    properties: %{
      head: %Schema{type: :string, pattern: "^([0-9a-f]{40}|[0-9a-f]{64})$"},
      item_ids: %Schema{
        type: :array,
        minItems: 1,
        maxItems: 200,
        uniqueItems: true,
        items: %Schema{type: :string, minLength: 1}
      }
    }
  })
end
