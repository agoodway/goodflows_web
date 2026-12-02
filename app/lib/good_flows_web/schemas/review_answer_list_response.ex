defmodule GoodFlowsWeb.Schemas.ReviewAnswerListResponse do
  @moduledoc "OpenAPI schema for stored answers, such as re-applied ones in `item_ids` order."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "ReviewAnswerListResponse",
    type: :object,
    required: [:data],
    properties: %{data: %Schema{type: :array, items: GoodFlowsWeb.Schemas.ReviewAnswer}}
  })
end
