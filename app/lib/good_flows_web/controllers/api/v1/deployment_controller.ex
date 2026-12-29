defmodule GoodFlowsWeb.Api.V1.DeploymentController do
  @moduledoc """
  Deployments under `/api/v1/projects/:project/deployments` and the
  project's environments under `/api/v1/projects/:project/environments`.

  Starting and finishing a deployment take `sk_` keys, so a public key is
  `403`, and the project is resolved before `GoodFlowsWeb.Plugs.JsonBody`
  reads the body. Finishing is on the project write pipeline. Starting has
  its own, `GoodFlowsWeb.Plugs.DeploymentStart`, which runs the same checks
  and reads the body earlier only after a database failure. Listing
  deployments and environments is on the project read pipeline (`sk_` and
  `pk_` keys). `ck_` keys are `403` everywhere. See `GoodFlows.Deployments`.
  """
  use GoodFlowsWeb, :controller
  use OpenApiSpex.ControllerSpecs

  alias GoodFlows.Deployments
  alias GoodFlowsWeb.ApiParams
  alias GoodFlowsWeb.Plugs.JsonBody

  alias GoodFlowsWeb.Schemas.{
    ConflictResponse,
    DeploymentConflictResponse,
    DeploymentListResponse,
    DeploymentRequest,
    DeploymentResponse,
    DeploymentStatusRequest,
    EnvironmentListResponse,
    ErrorResponse,
    ValidationErrorResponse
  }

  alias OpenApiSpex.{Header, Response, Schema}

  plug JsonBody,
       [limit: :change_request_max_body_bytes, default: 65_536]
       when action in [:create, :status]

  action_fallback GoodFlowsWeb.FallbackController

  tags(["Deployments"])

  @unauthorized {"Missing, expired or revoked API key", "application/json", ErrorResponse}
  @not_acceptable {"`Accept` does not allow JSON", "application/json", ErrorResponse}
  @write_forbidden {"Public or cache keys", "application/json", ErrorResponse}
  @read_forbidden {"Cache keys", "application/json", ErrorResponse}
  @bad_request {"Malformed JSON or unreadable body", "application/json", ErrorResponse}
  @too_large {"Body exceeds 64 KiB", "application/json", ErrorResponse}
  @unsupported {"Not `application/json`, or a `Content-Encoding` other than `identity`",
                "application/json", ErrorResponse}

  operation(:create,
    summary: "Start a deployment",
    description: """
    Records a deployment of a published release of the project, by
    `version`, to `environment`, with an optional `url`. It starts with
    `status` `in_progress` and `started_at`, and records a
    `deployment_status_changed` event with `from` null and `to`
    `in_progress` (`201`). A version that names no published release of
    the project is `422` on `version`. Strict JSON, 64 KiB.

    Send an `external_id`, your own id for this deployment, to make a retry
    safe: a project holds at most one deployment per `external_id` in each
    environment. A start with the `version` and `url` of the stored
    deployment is `200` with that deployment in its current status, finished
    or not, and records no event. A start that differs in either is `409`
    and changes nothing. The same `external_id` in another environment
    starts another deployment. A new attempt in the same environment needs a
    new `external_id`.

    On `503`, which only a start with an `external_id` gets, the deployment
    may or may not be stored: send the same body again after `retry-after`.
    Without an `external_id`, every start stores a new deployment.
    """,
    parameters: ApiParams.project(),
    request_body: {"Deployment", "application/json", DeploymentRequest, required: true},
    responses: [
      created: {"Started", "application/json", DeploymentResponse},
      ok:
        {"The environment already has this deployment under this `external_id`",
         "application/json", DeploymentResponse},
      bad_request: @bad_request,
      unauthorized: @unauthorized,
      forbidden: @write_forbidden,
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      conflict:
        {"The environment's deployment with this `external_id` has another `version` or `url`",
         "application/json", DeploymentConflictResponse},
      request_entity_too_large: @too_large,
      unsupported_media_type: @unsupported,
      unprocessable_entity:
        {"Invalid body (on `version`, `environment`, `url` or `external_id`) or project slug",
         "application/json", ValidationErrorResponse},
      service_unavailable: %Response{
        description:
          "The database timed out or failed for a moment; send the same body again " <>
            "(only with an `external_id`)",
        headers: %{
          "retry-after" => %Header{
            description: "Seconds to wait before sending the same body again",
            schema: %Schema{type: :string}
          }
        },
        content: %{"application/json" => %OpenApiSpex.MediaType{schema: ErrorResponse}}
      }
    ]
  )

  @doc "Starts a deployment, or answers a repeated start with the stored one."
  def create(conn, _params) do
    %{project: project, current_api_key: api_key} = conn.assigns

    with {:ok, started} <- Deployments.start(project, api_key, conn.private.json_body) do
      conn
      |> put_status(if(started.created, do: :created, else: :ok))
      |> render(:show, deployment: started.deployment)
    end
  end

  operation(:status,
    summary: "Finish a deployment",
    description: """
    Sets an `in_progress` deployment's `status` to `succeeded` or `failed`
    with `finished_at`, and records a `deployment_status_changed` event
    (`200`). Sending the status a finished deployment already has is `200`
    with no event; any other status on a finished deployment is `409`. An
    unknown deployment id is `404`. Strict JSON, 64 KiB.
    """,
    parameters:
      ApiParams.project() ++
        [
          id: [
            in: :path,
            schema: %Schema{type: :string, format: :uuid},
            description: "Deployment id",
            required: true
          ]
        ],
    request_body: {"Status", "application/json", DeploymentStatusRequest, required: true},
    responses: [
      ok:
        {"Finished, or already finished with this status", "application/json", DeploymentResponse},
      bad_request: @bad_request,
      unauthorized: @unauthorized,
      forbidden: @write_forbidden,
      not_found: {"No such project or deployment", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      conflict:
        {"The deployment already finished with the other status", "application/json",
         ConflictResponse},
      request_entity_too_large: @too_large,
      unsupported_media_type: @unsupported,
      unprocessable_entity:
        {"Invalid `status` or project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Finishes a deployment."
  def status(conn, %{"id" => id}) do
    %{project: project, current_api_key: api_key} = conn.assigns

    with {:ok, deployment} <- Deployments.finish(project, api_key, id, conn.private.json_body) do
      render(conn, :show, deployment: deployment)
    end
  end

  operation(:index,
    summary: "List a project's deployments",
    description:
      "Newest `started_at` first, keyset-paged. Filters `environment`, `version`, " <>
        "`status` and `external_id` are exact. An `external_id` finds up to one deployment " <>
        "per environment. A malformed `external_id` is `422`; one that no deployment has is " <>
        "an empty list.",
    parameters:
      ApiParams.project() ++
        [
          limit: [
            in: :query,
            schema: %Schema{type: :integer, minimum: 1, maximum: 200, default: 50},
            required: false
          ],
          cursor: [in: :query, type: :string, description: "`next_cursor`", required: false],
          environment: [in: :query, type: :string, required: false],
          version: [in: :query, type: :string, required: false],
          status: [
            in: :query,
            schema: %Schema{type: :string, enum: ~w(in_progress succeeded failed)},
            required: false
          ],
          external_id: [
            in: :query,
            schema: %Schema{
              type: :string,
              minLength: 1,
              maxLength: 128,
              pattern: "^[A-Za-z0-9][A-Za-z0-9._:-]*$"
            },
            description: "The caller's own id for a deployment, case-sensitive",
            required: false
          ]
        ],
    responses: [
      ok: {"One page of deployments", "application/json", DeploymentListResponse},
      unauthorized: @unauthorized,
      forbidden: @read_forbidden,
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity:
        {"Invalid filter, limit, cursor or project slug", "application/json",
         ValidationErrorResponse}
    ]
  )

  @doc "Lists one page of deployments."
  def index(conn, params) do
    filters = Map.take(params, ~w(limit cursor environment version status external_id))

    with {:ok, page} <- Deployments.list(conn.assigns.project, filters) do
      render(conn, :index, deployments: page.deployments, next_cursor: page.next_cursor)
    end
  end

  operation(:environments,
    summary: "List a project's environments",
    description:
      "Every environment the project has any deployment for, sorted by name, each with " <>
        "`current`: the version, commit, deployment id and `deployed_at` (its `finished_at`) " <>
        "of its latest succeeded deployment, or null when none succeeded.",
    parameters: ApiParams.project(),
    responses: [
      ok: {"The environments", "application/json", EnvironmentListResponse},
      unauthorized: @unauthorized,
      forbidden: @read_forbidden,
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity: {"Invalid project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Lists the project's environments with their current release."
  def environments(conn, _params) do
    render(conn, :environments, environments: Deployments.environments(conn.assigns.project))
  end
end
