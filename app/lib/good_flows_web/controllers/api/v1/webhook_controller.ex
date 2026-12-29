defmodule GoodFlowsWeb.Api.V1.WebhookController do
  @moduledoc """
  Project event webhooks under `/api/v1/projects/:project/webhooks`.
  Registering, deleting and rotating a signing secret are on the project
  write pipeline (`sk_` keys only); listing is on the project read pipeline (`sk_` and `pk_` keys).
  `ck_` keys are `403`. See `GoodFlows.Webhooks`.
  """
  use GoodFlowsWeb, :controller
  use OpenApiSpex.ControllerSpecs

  alias GoodFlows.Webhooks
  alias GoodFlowsWeb.ApiParams
  alias GoodFlowsWeb.Plugs.JsonBody

  alias GoodFlowsWeb.Schemas.{
    ErrorResponse,
    ValidationErrorResponse,
    WebhookListResponse,
    WebhookRequest,
    WebhookResponse,
    WebhookSecretResponse
  }

  alias OpenApiSpex.Schema

  plug JsonBody,
       [limit: :change_request_max_body_bytes, default: 65_536] when action in [:create]

  action_fallback GoodFlowsWeb.FallbackController

  tags(["Webhooks"])

  @unauthorized {"Missing, expired or revoked API key", "application/json", ErrorResponse}
  @not_acceptable {"`Accept` does not allow JSON", "application/json", ErrorResponse}

  operation(:create,
    summary: "Register a webhook",
    description: """
    Registers `url` to receive the project's events: of one change request
    (`change_request`, a number of the project in any state) or of every
    change request (null or missing), of the given `types` (every type
    when empty or missing), sending `auth_token`, when given, as
    `Authorization: Bearer <auth_token>`. A registration with the same
    project, URL bytes (no normalization) and `change_request` as an
    existing webhook replaces its `types` and `auth_token` (a missing or
    null `auth_token` clears it), keeps its signing secret, makes it
    `active` and returns `200`; any other creates a webhook with a new
    signing secret and returns `201` with the secret as
    `data.signing_secret`. That is the only time registration shows the
    secret: a lost one is replaced with `…/webhooks/{id}/rotate_secret`.
    The `auth_token` is stored encrypted and never returned; a webhook
    shows only `has_auth_token`. A new webhook, or a disabled one
    registered again, receives only events recorded after the
    registration. `url` must be `https`, at most 2048 bytes and without userinfo
    (`user@` or `user:pass@`); its host may not be an IP literal in a refused range. The URL is stored
    encrypted and never returned. A project holds at most 100 webhooks,
    active or disabled. A new webhook at the limit replaces the oldest
    prunable one: a disabled webhook first, the one disabled earliest,
    otherwise the webhook of a merged or closed change request that
    finished earliest. The replaced webhook and its pending deliveries are
    deleted as by `DELETE`, and the response is the usual `201`. When none
    is prunable, a new webhook is `422` on `detail`.

    Each delivery is a `POST` of a `WebhookDelivery` body with
    `Content-Type: application/json`, `Idempotency-Key` (the event id),
    `User-Agent: GoodFlows-Webhooks/1`, the Standard Webhooks `v1`
    headers `webhook-id`, `webhook-timestamp` and `webhook-signature`, and
    `Authorization: Bearer <auth_token>` when the webhook has a token, at
    least once and in any order.
    `2xx` delivers. A 10-second timeout, a connection error, an
    unresolved host, `408` and `5xx` retry with exponential backoff until
    24 hours after the event. `429` pauses the webhook until `Retry-After`
    (seconds or an HTTP date) or the next backoff step. `404`, `410`,
    `401` or `403` to a webhook with an `auth_token`, a host with a
    refused address, or the registering key being revoked or
    expiring disable the webhook and drop its pending deliveries. Any
    other status fails the event without retrying. Redirects are not
    followed. One delivery per webhook is in flight at a time, oldest
    event first. A webhook of a change request is deleted 7 days after
    the change request merges or closes (counted from its first
    registration at the earliest), and a disabled webhook 7 days after it
    was disabled.
    """,
    parameters: ApiParams.project(),
    request_body: {"Webhook", "application/json", WebhookRequest, required: true},
    responses: [
      ok: {"Registered again", "application/json", WebhookResponse},
      created:
        {"Registered, with the new `signing_secret`", "application/json", WebhookSecretResponse},
      bad_request: {"Malformed JSON or unreadable body", "application/json", ErrorResponse},
      unauthorized: @unauthorized,
      forbidden: {"Public or cache keys", "application/json", ErrorResponse},
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      request_entity_too_large: {"Body exceeds 64 KiB", "application/json", ErrorResponse},
      unsupported_media_type:
        {"Not `application/json`, or a `Content-Encoding` other than `identity`",
         "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid `url`, `types`, `change_request` or `auth_token`, an invalid body or project slug, or " <>
           "the project already holds 100 webhooks, none of them disabled or of a merged or " <>
           "closed change request (on `detail`)", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Registers a webhook."
  def create(conn, _params) do
    %{project: project, current_api_key: api_key} = conn.assigns

    with {:ok, kind, webhook} <- Webhooks.register(project, api_key, conn.private.json_body) do
      conn
      |> put_status(if(kind == :created, do: :created, else: :ok))
      |> render(if(kind == :created, do: :show_secret, else: :show), webhook: webhook)
    end
  end

  operation(:index,
    summary: "List webhooks",
    description: "Newest first. With `change_request`, only that change request's webhooks.",
    parameters:
      ApiParams.project() ++
        [
          change_request: [
            in: :query,
            schema: %Schema{type: :integer, minimum: 1},
            description:
              "A change request number of the project. `422` when it is not a positive " <>
                "integer or names no change request of the project",
            required: false
          ]
        ],
    responses: [
      ok: {"The webhooks", "application/json", WebhookListResponse},
      unauthorized: @unauthorized,
      forbidden: {"Cache keys", "application/json", ErrorResponse},
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity:
        {"Invalid `change_request` or project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Lists the project's webhooks."
  def index(conn, params) do
    with {:ok, webhooks} <-
           Webhooks.list(conn.assigns.project, Map.take(params, ["change_request"])) do
      render(conn, :index, webhooks: webhooks)
    end
  end

  operation(:delete,
    summary: "Delete a webhook",
    description:
      "Deletes the webhook and its pending deliveries, including queued retries. A request " <>
        "already in flight when the delete commits may still arrive.",
    parameters:
      ApiParams.project() ++
        [id: [in: :path, type: :string, description: "Webhook `id`", required: true]],
    responses: [
      no_content: "Deleted",
      unauthorized: @unauthorized,
      forbidden: {"Public or cache keys", "application/json", ErrorResponse},
      not_found:
        {"No such project in this account, or no such webhook in this project",
         "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity: {"Invalid project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Deletes a webhook."
  def delete(conn, %{"id" => id}) do
    with :ok <- Webhooks.delete(conn.assigns.project, id) do
      send_resp(conn, :no_content, "")
    end
  end

  operation(:rotate_secret,
    summary: "Rotate a webhook's signing secret",
    description: """
    Replaces the webhook's signing secret with a new one and returns it,
    once, as `data.signing_secret`. Takes no body; anything sent is
    ignored. For 24 hours after, every delivery attempt carries a
    `webhook-signature` entry for the new secret and one for the
    replaced secret, so a receiver can switch without missing a
    delivery; then only the new one. A webhook keeps one previous
    secret: rotating again drops the older one at once. Concurrent
    rotations take effect one after another, and each returned secret
    signs until a later rotation drops it. Works on `active` and
    `disabled` webhooks and changes neither `state`, pending deliveries
    nor the key that registered the webhook.
    """,
    parameters:
      ApiParams.project() ++
        [id: [in: :path, type: :string, description: "Webhook `id`", required: true]],
    responses: [
      ok: {"Rotated, with the new `signing_secret`", "application/json", WebhookSecretResponse},
      unauthorized: @unauthorized,
      forbidden: {"Public or cache keys", "application/json", ErrorResponse},
      not_found:
        {"No such project in this account, or no such webhook in this project",
         "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity: {"Invalid project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Rotates a webhook's signing secret."
  def rotate_secret(conn, %{"id" => id}) do
    with {:ok, webhook} <- Webhooks.rotate_secret(conn.assigns.project, id) do
      render(conn, :show_secret, webhook: webhook)
    end
  end
end
