defmodule GoodFlowsWeb.Schemas.WebhookWithSecret do
  @moduledoc """
  OpenAPI schema for a webhook with its new signing secret, as the
  responses that create a secret return it: the WEBHOOK fields and
  `signing_secret`.
  """
  require OpenApiSpex

  alias GoodFlowsWeb.Schemas.Webhook
  alias OpenApiSpex.Schema

  @webhook Webhook.schema()

  OpenApiSpex.schema(%{
    title: "WebhookWithSecret",
    description:
      "A webhook with the signing secret just created for it. Only the registration that " <>
        "creates the webhook and a rotation return the secret; keep it, or rotate again.",
    type: :object,
    additionalProperties: false,
    required: @webhook.required ++ [:signing_secret],
    properties:
      Map.put(@webhook.properties, :signing_secret, %Schema{
        type: :string,
        pattern: "^whsec_[A-Za-z0-9+/]{43}=$",
        description:
          "`whsec_` followed by the base64 of 32 random bytes; the Standard Webhooks `v1` " <>
            "key is the decoded base64 part"
      })
  })
end
