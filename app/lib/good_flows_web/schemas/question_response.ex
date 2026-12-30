defmodule GoodFlowsWeb.Schemas.QuestionResponse do
  @moduledoc "OpenAPI schema for one question."
  require OpenApiSpex

  OpenApiSpex.schema(%{
    title: "QuestionResponse",
    type: :object,
    required: [:data],
    properties: %{data: GoodFlowsWeb.Schemas.Question}
  })
end
