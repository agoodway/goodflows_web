defmodule GoodFlowsWeb.Schemas.ChangeRequestLinkErrorResponse do
  @moduledoc "OpenAPI schema: the `404` of a change request create."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ChangeRequestLinkErrorResponse",
    description: """
    No such project in this account (only `detail`), or `error` `change_not_found`: the
    project has no stored change with the body's `change_id`. Nothing is created and no number is used.
    """,
    type: :object,
    required: [:errors],
    properties: %{
      errors: %Schema{
        type: :object,
        required: [:detail],
        properties: %{
          error: %Schema{type: :string, enum: ["change_not_found"]},
          detail: %Schema{type: :string}
        }
      }
    },
    example: %{
      "errors" => %{
        "error" => "change_not_found",
        "detail" =>
          "The project has no stored change add-login; create it with POST /changes, push " <>
            "it and move it to ready_for_agent, then open the change request"
      }
    }
  })
end
