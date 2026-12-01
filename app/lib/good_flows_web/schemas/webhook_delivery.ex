defmodule GoodFlowsWeb.Schemas.WebhookDelivery do
  @moduledoc "OpenAPI schema for the body of a webhook delivery."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "WebhookDelivery",
    description:
      "The body the server `POST`s to a webhook URL, with `Content-Type: application/json`, " <>
        "`Idempotency-Key` set to the event id in decimal and `User-Agent: " <>
        "GoodFlows-Webhooks/1`. `event` is the event exactly as the feed returns it to an " <>
        "`sk_` key. Delivery is at least once and may be out of order.",
    type: :object,
    required: [:format, :project, :webhook_id, :event],
    properties: %{
      format: %Schema{type: :string, enum: ["goodflows-webhook/1"]},
      project: %Schema{type: :string, description: "The project slug"},
      webhook_id: %Schema{type: :string, format: :uuid},
      event: GoodFlowsWeb.Schemas.ProjectEvent
    }
  })
end
