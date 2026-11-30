defmodule GoodFlowsWeb.Schemas.WebhookListResponse do
  @moduledoc "OpenAPI schema for a project's webhooks, newest first."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "WebhookListResponse",
    type: :object,
    required: [:data],
    properties: %{data: %Schema{type: :array, items: GoodFlowsWeb.Schemas.Webhook}}
  })
end
