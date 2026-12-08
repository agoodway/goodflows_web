defmodule GoodFlowsWeb.Api.V1.ReleaseController do
  @moduledoc """
  Releases under `/api/v1/projects/:project/releases`.

  Create, publish and delete are on the project write pipeline (`sk_`
  keys), so a public key is `403` and the project is resolved before
  `GoodFlowsWeb.Plugs.JsonBody` reads the create body (1 MiB, above any
  valid body). List,
  show and file download are on the project read pipeline (`sk_` and
  `pk_` keys). `ck_` keys are `403` everywhere. A download redirects to a
  presigned GET that is never logged.
  """
  use GoodFlowsWeb, :controller
  use OpenApiSpex.ControllerSpecs

  alias GoodFlows.Releases
  alias GoodFlowsWeb.ApiParams
  alias GoodFlowsWeb.Plugs.JsonBody

  alias GoodFlowsWeb.Schemas.{
    ConflictResponse,
    ErrorResponse,
    ReleaseListResponse,
    ReleaseRequest,
    ReleaseResponse,
    ValidationErrorResponse
  }

  alias OpenApiSpex.Schema

  plug JsonBody, [limit: :release_max_body_bytes, default: 1_048_576] when action in [:create]

  action_fallback GoodFlowsWeb.FallbackController

  tags(["Releases"])

  @version_param [
    version: [
      in: :path,
      type: :string,
      description: "Release version, as created. An unknown version or expired draft is `404`.",
      required: true
    ]
  ]

  @name_param [
    name: [in: :path, type: :string, description: "File name", required: true]
  ]

  @unauthorized {"Missing, expired or revoked API key", "application/json", ErrorResponse}
  @not_acceptable {"`Accept` does not allow JSON", "application/json", ErrorResponse}
  @write_forbidden {"Public or cache keys", "application/json", ErrorResponse}
  @read_forbidden {"Cache keys", "application/json", ErrorResponse}

  operation(:create,
    summary: "Create a draft release",
    description: """
    Stores a `draft` release with its files declared (at most 100, each 1 to
    5,368,709,120 bytes) and returns one presigned PUT per file in
    `uploads` (`201`). PUT each file to its `upload_url` with exactly its
    `upload_headers`, then publish. A draft expires 24 hours after it was
    created. Creating a version the project has again with the same
    `commit`, `notes` and files is `200` with the stored release: a draft
    with fresh `uploads`, a published release with `uploads` empty. A
    different body is `409`. Files without a configured bucket are `503`; a
    release with `files` `[]` or absent needs none. Strict JSON, 1 MiB.
    """,
    parameters: ApiParams.project(),
    request_body: {"Release", "application/json", ReleaseRequest, required: true},
    responses: [
      created: {"Created", "application/json", ReleaseResponse},
      ok: {"The same release was already stored", "application/json", ReleaseResponse},
      bad_request: {"Malformed JSON or unreadable body", "application/json", ErrorResponse},
      unauthorized: @unauthorized,
      forbidden: @write_forbidden,
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      conflict:
        {"A different release is stored under this version", "application/json", ConflictResponse},
      request_entity_too_large: {"Body exceeds 1 MiB", "application/json", ErrorResponse},
      unsupported_media_type:
        {"Not `application/json`, or a `Content-Encoding` other than `identity`",
         "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid body (on `version`, `commit`, `notes`, `files` or a file field) or project slug",
         "application/json", ValidationErrorResponse},
      service_unavailable:
        {"Files declared and no object storage configured", "application/json", ErrorResponse}
    ]
  )

  @doc "Creates a draft release."
  def create(conn, _params) do
    %{project: project, current_api_key: api_key} = conn.assigns

    with {:ok, created} <- Releases.create(project, api_key, conn.private.json_body) do
      conn
      |> put_status(if(created.created, do: :created, else: :ok))
      |> render(:show, release: created.release, uploads: created.uploads)
    end
  end

  operation(:publish,
    summary: "Publish a draft release",
    description: """
    Checks that every file's object is in the store with its declared size
    and SHA-256, then makes the release `published` and records a
    `release_published` event (`200`). Missing or differing objects are
    `422` on `files` naming those files, and the release stays a draft. A
    published release is `200` again with no event. An unknown version or
    expired draft is `404`; an unreachable store is `503` with
    `retry-after`. The request body is ignored.
    """,
    parameters: ApiParams.project() ++ @version_param,
    responses: [
      ok: {"Published", "application/json", ReleaseResponse},
      unauthorized: @unauthorized,
      forbidden: @write_forbidden,
      not_found: {"No such project or release", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity:
        {"Missing or differing files, or invalid project slug", "application/json",
         ValidationErrorResponse},
      service_unavailable: {"Object store unavailable; retry", "application/json", ErrorResponse}
    ]
  )

  @doc "Publishes a draft release."
  def publish(conn, %{"version" => version}) do
    %{project: project, current_api_key: api_key} = conn.assigns

    with {:ok, release} <- Releases.publish(project, api_key, version) do
      render(conn, :show, release: release)
    end
  end

  operation(:index,
    summary: "List a project's releases",
    description:
      "Newest first, keyset-paged, drafts included with `status` `draft` (expired drafts " <>
        "are left out). Filters `commit` and `status` are exact.",
    parameters:
      ApiParams.project() ++
        [
          limit: [
            in: :query,
            schema: %Schema{type: :integer, minimum: 1, maximum: 200, default: 50},
            required: false
          ],
          cursor: [in: :query, type: :string, description: "`next_cursor`", required: false],
          commit: [in: :query, type: :string, required: false],
          status: [
            in: :query,
            schema: %Schema{type: :string, enum: ~w(draft published)},
            required: false
          ]
        ],
    responses: [
      ok: {"One page of releases", "application/json", ReleaseListResponse},
      unauthorized: @unauthorized,
      forbidden: @read_forbidden,
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity:
        {"Invalid filter, limit, cursor or project slug", "application/json",
         ValidationErrorResponse}
    ]
  )

  @doc "Lists one page of releases."
  def index(conn, params) do
    with {:ok, page} <-
           Releases.list(conn.assigns.project, Map.take(params, ~w(limit cursor commit status))) do
      render(conn, :index, releases: page.releases, next_cursor: page.next_cursor)
    end
  end

  operation(:show,
    summary: "Show a release",
    description: "The release with its notes and files. Drafts are shown with `status` `draft`.",
    parameters: ApiParams.project() ++ @version_param,
    responses: [
      ok: {"The release", "application/json", ReleaseResponse},
      unauthorized: @unauthorized,
      forbidden: @read_forbidden,
      not_found: {"No such project or release", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity: {"Invalid project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Shows one release."
  def show(conn, %{"version" => version}) do
    with {:ok, release} <- Releases.get(conn.assigns.project, version) do
      render(conn, :show, release: release)
    end
  end

  operation(:download,
    summary: "Download a release file",
    description:
      "Redirects (`302`) to a short-lived presigned GET of the file's object. A draft " <>
        "release, an unknown version or an unknown file name is `404`. The URL is a bearer " <>
        "credential.",
    parameters: ApiParams.project() ++ @version_param ++ @name_param,
    responses: [
      found: "Redirect to the presigned GET in `location`",
      unauthorized: @unauthorized,
      forbidden: @read_forbidden,
      not_found:
        {"No such project, published release or file", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity: {"Invalid project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Redirects to a presigned download of a published release's file."
  def download(conn, %{"version" => version, "name" => name}) do
    with {:ok, file} <- Releases.get_published_file(conn.assigns.project, version, name) do
      redirect(conn, external: Releases.download_url(file))
    end
  end

  operation(:delete,
    summary: "Delete a release",
    description:
      "Deletes a draft or published release and its files (`204`); their objects are " <>
        "queued for deletion. A release that a deployment names is `409`. No event is recorded.",
    parameters: ApiParams.project() ++ @version_param,
    responses: [
      no_content: "Deleted",
      unauthorized: @unauthorized,
      forbidden: @write_forbidden,
      not_found: {"No such project or release", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      conflict: {"Deployments name the release", "application/json", ConflictResponse},
      unprocessable_entity: {"Invalid project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Deletes a release."
  def delete(conn, %{"version" => version}) do
    with :ok <- Releases.delete(conn.assigns.project, version) do
      send_resp(conn, :no_content, "")
    end
  end
end
