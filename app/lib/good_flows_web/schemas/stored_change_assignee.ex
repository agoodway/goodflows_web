defmodule GoodFlowsWeb.Schemas.StoredChangeAssignee do
  @moduledoc "OpenAPI schema: the member a stored change is assigned to."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "StoredChangeAssignee",
    description:
      "The member of the account the change is assigned to, null when unassigned. Public " <>
        "(`pk_`) keys see `email` null.",
    type: :object,
    nullable: true,
    required: [:user_id, :email],
    properties: %{
      user_id: %Schema{type: :string, format: :uuid},
      email: %Schema{type: :string, nullable: true}
    }
  })
end
