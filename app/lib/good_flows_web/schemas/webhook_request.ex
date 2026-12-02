defmodule GoodFlowsWeb.Schemas.WebhookRequest do
  @moduledoc "OpenAPI schema for registering a webhook."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "WebhookRequest",
    type: :object,
    required: [:url],
    properties: %{
      url: %Schema{
        type: :string,
        maxLength: 2048,
        description:
          "An https URL (http only to a loopback host while the server's loopback-webhooks " <>
            "setting is on), with no userinfo (`user@` or `user:pass@`). Compared byte for byte"
      },
      change_request: %Schema{
        type: :integer,
        minimum: 1,
        nullable: true,
        description: "A change request number of the project, or null for every change request"
      },
      types: %Schema{
        type: :array,
        items: %Schema{type: :string},
        description: "Event types of the feed; empty or missing for every type"
      },
      auth_token: %Schema{
        type: :string,
        minLength: 1,
        maxLength: 4096,
        pattern: "^[\\x21-\\x7E]+$",
        nullable: true,
        description:
          "A bearer token the receiver requires, sent as `Authorization: Bearer <auth_token>`: " <>
            "1 to 4096 bytes of visible ASCII (U+0021 to U+007E), no spaces. Null or missing " <>
            "means none, and clears a token an earlier registration set. Stored encrypted and " <>
            "never returned; an invalid value is `422` on `auth_token` without being echoed"
      }
    }
  })
end
