defmodule GoodFlowsWeb.Schemas.WebhookResponse do
  @moduledoc "OpenAPI schema for one webhook."
  require OpenApiSpex

  OpenApiSpex.schema(%{
    title: "WebhookResponse",
    type: :object,
    required: [:data],
    properties: %{data: GoodFlowsWeb.Schemas.Webhook}
  })
end
