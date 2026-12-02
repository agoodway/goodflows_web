defmodule GoodFlowsWeb.Schemas.WebhookDelivery do
  @moduledoc "OpenAPI schema for the body of a webhook delivery."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "WebhookDelivery",
    description:
      "The body the server `POST`s to a webhook URL, with `Content-Type: application/json`, " <>
        "`Idempotency-Key` set to the event id in decimal, `User-Agent: " <>
        "GoodFlows-Webhooks/1`, `Authorization: Bearer <auth_token>` when the webhook has an " <>
        "`auth_token` (and no `Authorization` header otherwise), and the Standard Webhooks " <>
        "(https://www.standardwebhooks.com) symmetric headers: `webhook-id`, the event id in " <>
        "decimal, the same for every webhook and every attempt of the event; " <>
        "`webhook-timestamp`, the attempt time in Unix seconds, new on every attempt; and " <>
        "`webhook-signature`, a space-separated list of `v1,<base64 HMAC-SHA256>` entries, " <>
        "each over `<webhook-id>.<webhook-timestamp>.<body>` with the base64-decoded part of " <>
        "a `whsec_` signing secret as the key and the exact body bytes sent. The list holds " <>
        "the current secret's signature and, within 24 hours of a rotation, the replaced " <>
        "secret's; any Standard Webhooks library verifies it. `event` is the event exactly " <>
        "as the feed returns it to an `sk_` key. Delivery is at least once and may be out " <>
        "of order.",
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
