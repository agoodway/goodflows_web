defmodule GoodFlowsWeb.Schemas.Webhook do
  @moduledoc "OpenAPI schema for one webhook (WEBHOOK). It never carries the URL."
  require OpenApiSpex

  alias OpenApiSpex.Schema

  OpenApiSpex.schema(%{
    title: "Webhook",
    description:
      "A project event webhook. The URL is a credential: it is stored encrypted and never " <>
        "returned; `url_host` and `url_sha256` identify it. The `auth_token` is never " <>
        "returned either; `has_auth_token` says whether one is set.",
    type: :object,
    additionalProperties: false,
    required: [
      :id,
      :change_request,
      :types,
      :url_host,
      :url_sha256,
      :has_auth_token,
      :state,
      :disabled_reason,
      :inserted_at,
      :last_delivery
    ],
    properties: %{
      id: %Schema{type: :string, format: :uuid},
      change_request: %Schema{
        type: :integer,
        nullable: true,
        description: "The change request number, or null for every change request"
      },
      types: %Schema{
        type: :array,
        items: %Schema{type: :string},
        description: "Event types delivered; `[]` for every type"
      },
      url_host: %Schema{type: :string},
      url_sha256: %Schema{
        type: :string,
        pattern: "^[0-9a-f]{64}$",
        description: "Hex SHA-256 of the submitted URL bytes"
      },
      has_auth_token: %Schema{
        type: :boolean,
        description: "Whether deliveries carry `Authorization: Bearer <auth_token>`"
      },
      state: %Schema{type: :string, enum: ["active", "disabled"]},
      disabled_reason: %Schema{type: :string, nullable: true},
      inserted_at: %Schema{type: :string, format: :"date-time"},
      last_delivery: %Schema{
        type: :object,
        nullable: true,
        description: "The latest delivery attempt, including one that will be retried",
        required: [:event_id, :at, :status, :error],
        properties: %{
          event_id: %Schema{type: :integer},
          at: %Schema{type: :string, format: :"date-time"},
          status: %Schema{
            type: :integer,
            nullable: true,
            description: "The HTTP status, or null when no response came"
          },
          error: %Schema{type: :string, nullable: true, maxLength: 500}
        }
      }
    }
  })
end
