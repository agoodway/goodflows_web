defmodule GoodFlowsWeb.Schemas.ChangeTagResponse do
  @moduledoc "OpenAPI schema: one tag."
  require OpenApiSpex

  OpenApiSpex.schema(%{
    title: "ChangeTagResponse",
    type: :object,
    required: [:data],
    properties: %{data: GoodFlowsWeb.Schemas.ChangeTag},
    example: %{"data" => %{"name" => "backend", "color" => "gray"}}
  })
end
