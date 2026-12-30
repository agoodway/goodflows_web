defmodule GoodFlowsWeb.Schemas.QuestionListResponse do
  @moduledoc "OpenAPI schema for a change request's questions, oldest first."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "QuestionListResponse",
    type: :object,
    required: [:data],
    properties: %{
      data: %Schema{type: :array, maxItems: 200, items: GoodFlowsWeb.Schemas.Question}
    }
  })
end
