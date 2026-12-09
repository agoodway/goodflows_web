defmodule GoodFlowsWeb.Schemas.ChangeRequestLinkConflictResponse do
  @moduledoc """
  OpenAPI schema: a `409` of a change request create or reopen refused for
  its linked stored change, or a reopen the state does not allow.
  """
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.StoredChangeState
  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ChangeRequestLinkConflictResponse",
    description: """
    `error` says why nothing changed:

    - `change_not_approved`: the linked stored change is in `state` `backlog`,
      `ready_for_human` or `abandoned`, so no one approved it (create, reopen).
    - `change_done`: the linked stored change is `done`, which is final (create).

    A reopen of a change request that is not `closed` has only `detail`.
    """,
    type: :object,
    required: [:errors],
    properties: %{
      errors: %Schema{
        type: :object,
        required: [:detail],
        properties: %{
          error: %Schema{type: :string, enum: ~w(change_not_approved change_done)},
          state: StoredChangeState,
          detail: %Schema{type: :string}
        }
      }
    },
    example: %{
      "errors" => %{
        "error" => "change_not_approved",
        "state" => "backlog",
        "detail" =>
          "add-login is backlog, so no one approved it; move it to ready_for_agent with the " <>
            "version you approve, then try again"
      }
    }
  })
end
