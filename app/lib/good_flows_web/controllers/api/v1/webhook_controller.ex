defmodule GoodFlowsWeb.Api.V1.WebhookController do
  @moduledoc """
  Project event webhooks under `/api/v1/projects/:project/webhooks`.
  Registering and deleting are on the project write pipeline (`sk_` keys
  only); listing is on the project read pipeline (`sk_` and `pk_` keys).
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
    WebhookResponse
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
    when empty or missing). A registration with the same project, URL
    bytes (no normalization) and `change_request` as an existing webhook
    replaces its `types`, makes it `active` and returns `200`; any other
    creates a webhook and returns `201`. A new webhook, or a disabled one
    registered again, receives only events recorded after the
    registration. `url` must be `https`, at most 2048 bytes and without userinfo
    (`user@` or `user:pass@`); its host may not be an IP literal in a refused range. The URL is stored
    encrypted and never returned. A project holds at most 100 webhooks,
    active or disabled; one more is `422` on `detail`.

    Each delivery is a `POST` of a `WebhookDelivery` body with
    `Content-Type: application/json`, `Idempotency-Key` (the event id) and
    `User-Agent: GoodFlows-Webhooks/1`, at least once and in any order.
    `2xx` delivers. A 10-second timeout, a connection error, an
    unresolved host, `408` and `5xx` retry with exponential backoff until
    24 hours after the event. `429` pauses the webhook until `Retry-After`
    (seconds or an HTTP date) or the next backoff step. `404`, `410`, a
    host with a refused address, or the registering key being revoked or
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
      created: {"Registered", "application/json", WebhookResponse},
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
        {"Invalid `url`, `types` or `change_request`, an invalid body or project slug, or " <>
           "the project already holds 100 webhooks (on `detail`)", "application/json",
         ValidationErrorResponse}
    ]
  )

  @doc "Registers a webhook."
  def create(conn, _params) do
    %{project: project, current_api_key: api_key} = conn.assigns

    with {:ok, kind, webhook} <- Webhooks.register(project, api_key, conn.private.json_body) do
      conn
      |> put_status(if(kind == :created, do: :created, else: :ok))
      |> render(:show, webhook: webhook)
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
end
