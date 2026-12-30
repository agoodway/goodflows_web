defmodule GoodFlowsWeb.Schemas.DecisionMaker do
  @moduledoc "OpenAPI schema for who asked, answered or approved, and with which key."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "DecisionMaker",
    description: "Each is null once that member left the account or that key was deleted.",
    type: :object,
    required: [:user_id, :key_id],
    properties: %{
      user_id: %Schema{type: :string, nullable: true},
      key_id: %Schema{type: :string, nullable: true}
    }
  })
end
