defmodule GoodFlowsWeb.Schemas.StoredChangeMoveRequest do
  @moduledoc "OpenAPI schema: moving a stored change to another state."
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.StoredChangeState
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeMoveRequest",
    description:
      "`to` is the state to move to. `version` must be the latest version: required for " <>
        "`ready_for_agent`, which approves it, and checked when given on other moves. `note` " <>
        "(1 to 4,000 characters, no U+0000) says why.",
    type: :object,
    required: [:to],
    additionalProperties: false,
    properties: %{
      to: StoredChangeState,
      version: %Schema{type: :integer, minimum: 1},
      note: %Schema{type: :string, minLength: 1}
    }
  })
end
