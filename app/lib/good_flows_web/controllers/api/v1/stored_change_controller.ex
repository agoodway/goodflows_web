defmodule GoodFlowsWeb.Api.V1.StoredChangeController do
  @moduledoc """
  Stored goodflows changes under `/api/v1/projects/:project/changes`.

  Any `sk_` key of the account pushes, reads and deletes (project write
  pipeline for push and delete). `pk_` keys list changes and versions,
  with the pusher null; a `pk_` read of a change or a version is `403`
  whether or not the id exists. `ck_` keys are `403`. The push body is
  strict JSON read after the project is resolved, up to 16 MiB.

  A push declaring artifact digests the project does not store answers
  `202` with a pending push, which only the pushing key commits under
  `/changes/pushes/:push_id/commit` (project write pipeline). Artifact
  downloads redirect a private key to a presigned URL, which is never
  logged; a public key is `403` whether or not the artifact exists.
  """
  use GoodFlowsWeb, :controller
  use OpenApiSpex.ControllerSpecs

  alias GoodFlows.Accounts.ApiKey
  alias GoodFlows.Caches.ObjectStore
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.Push
  alias GoodFlowsWeb.{ApiParams, FallbackController}
  alias GoodFlowsWeb.Plugs.{JsonBody, LoadChangeRequest}

  alias GoodFlowsWeb.Schemas.{
    ErrorResponse,
    StoredChangeArchivedResponse,
    StoredChangeArtifactSizeMismatchResponse,
    StoredChangeLinkedResponse,
    StoredChangeListResponse,
    StoredChangePendingPushResponse,
    StoredChangePushRequest,
    StoredChangePushResponse,
    StoredChangeResponse,
    StoredChangeUploadsMissingResponse,
    StoredChangeVersionListResponse,
    StoredChangeVersionResponse,
    ValidationErrorResponse
  }

  alias OpenApiSpex.Schema

  plug JsonBody,
       [
         limit: :stored_change_max_body_bytes,
         default: 16_777_216,
         errors: {Push, :json_errors}
       ]
       when action in [:create]

  action_fallback GoodFlowsWeb.FallbackController

  tags(["Stored changes"])

  @unauthorized {"Missing, expired or revoked API key", "application/json", ErrorResponse}
  @not_acceptable {"`Accept` does not allow JSON", "application/json", ErrorResponse}
  @slug {"Invalid project slug", "application/json", ValidationErrorResponse}
  @content_forbidden {"Public keys (for any id) and cache keys", "application/json",
                      ErrorResponse}
  @change_id [
    change_id: [in: :path, type: :string, description: "The change id", required: true]
  ]

  operation(:create,
    summary: "Push a stored change",
    description: """
    Stores the files of a goodflows change as its next version (`201`), taking the id from
    `change.md`'s front matter. A push whose paths and every file's bytes equal the latest
    version stores nothing and answers `200` with `duplicate` true and that version, whose
    `source` is the push that created it. `replaced_version` is the version that was latest
    before the push: null for a new change, the latest version for a duplicate.

    Only what the server relies on is checked (`422`, storing nothing): the body has
    `files`, `source` and optionally `artifacts`, nothing else; every path is a file of a goodflows change; at most 100 files and
    2,097,152 bytes of text; no U+0000; `change.md` has `format` `goodflows-change/1`, an
    `id` of 1 to 64 bytes matching `[a-z0-9][a-z0-9-]*` and a `status` of `proposed`,
    `approved` or `archived`; and `qa-scenarios.md`, when present, passes the scenario-set
    front matter check with `source` `intent` and `change` equal to the id. A change whose
    latest version is `archived` takes no other push (`409`).

    `artifacts` declares the files under the change's `artifacts/` folder, each `path`,
    `size`, `content_type` and `sha256`, at most 200, not counted toward the text limits.
    Paths equal ignoring ASCII case are refused, and every `artifacts/<path>#sha256=<hex>`
    citation in `qa-scenarios.md`'s text must name a declared artifact with that digest. A
    digest the project stores or reserves keeps its first size (`422` `artifact_size_mismatch`
    otherwise) and content type. A push whose digests are all stored answers `201` or `200`;
    otherwise `202` with a pending push and one presigned upload per missing digest. PUT each
    upload, then commit the push. Sending the same body again from the same key while it is
    pending answers `202` with fresh uploads for the digests still missing and resets its
    expiry; once none is missing it answers as a push whose digests are all stored. An
    identical push compares artifact paths and digests too.

    Refusals are answered in the order `413`, `422`,
    `503` (artifacts declared without an object store; or, with `retry-after: 1`, a store that
    cannot answer), `507` (new artifacts over the project's storage cap), `409`. Any private key may push. Presigned URLs are bearer credentials.
    """,
    parameters: ApiParams.project(),
    request_body:
      {"Files and source", "application/json", StoredChangePushRequest, required: true},
    responses: [
      created: {"New version", "application/json", StoredChangePushResponse},
      ok: {"Identical to the latest version", "application/json", StoredChangePushResponse},
      accepted:
        {"Pending: upload the missing artifacts, then commit", "application/json",
         StoredChangePendingPushResponse},
      bad_request: {"Malformed JSON or unreadable body", "application/json", ErrorResponse},
      unauthorized: @unauthorized,
      forbidden: {"Public or cache keys", "application/json", ErrorResponse},
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      request_timeout: {"Body was not received in time", "application/json", ErrorResponse},
      conflict:
        {"The change's latest version is archived", "application/json",
         StoredChangeArchivedResponse},
      request_entity_too_large: {"Body exceeds 16 MiB", "application/json", ErrorResponse},
      unsupported_media_type:
        {"Not `application/json`, or a `Content-Encoding` other than `identity`",
         "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid body, path, limit, artifact, citation, change.md or qa-scenarios.md, " <>
           "a stored digest declared with another size, or project slug", "application/json",
         %Schema{oneOf: [ValidationErrorResponse, StoredChangeArtifactSizeMismatchResponse]}},
      service_unavailable:
        {"Artifacts declared and no object store configured, or the store cannot answer",
         "application/json", ErrorResponse},
      insufficient_storage:
        {"New artifacts would exceed the project's artifact storage cap", "application/json",
         ErrorResponse}
    ]
  )

  @doc "Pushes a stored change."
  def create(conn, _params) do
    %{project: project, current_api_key: api_key} = conn.assigns
    opts = [body_sha256: conn.private.json_body_sha256]

    case StoredChanges.push(project, api_key, conn.private.json_body, opts) do
      {:ok, :pending, pending} ->
        conn |> put_status(:accepted) |> render(:pending, pending: pending)

      {:ok, status, version, replaced} ->
        render_push(conn, status, version, replaced)

      {:error, :object_store_unconfigured} ->
        no_store(
          "push the change without artifacts, or ask the server's operator to configure it"
        )

      error ->
        error
    end
  end

  defp no_store(next_step),
    do:
      {:error,
       {:object_store_unconfigured,
        "Artifacts need object storage, which is not configured on this server; " <> next_step}}

  operation(:commit,
    summary: "Commit a pending stored change push",
    description: """
    Stores the pending push's version once every artifact object is in the store with its
    declared size and SHA-256, answering as a push does: `201`, or `200` with `duplicate` true
    when the latest version became identical meanwhile. The archived check, the duplicate check
    and the version number are decided now. A commit before every upload is `409` with `error`
    `uploads_missing` naming the missing paths, and the push stays committable; an archived
    change is `409` `change_archived` and ends the push. A commit after the first successful one
    answers the same until the push expires. An unknown, expired or ended push, or one another
    key made, is `404`. No object store configured, or a store that cannot answer, is `503`
    with `retry-after: 1`, storing nothing and leaving the push committable.
    """,
    parameters:
      ApiParams.project() ++
        [push_id: [in: :path, type: :string, description: "The pending push id", required: true]],
    responses: [
      created: {"New version", "application/json", StoredChangePushResponse},
      ok: {"Identical to the latest version", "application/json", StoredChangePushResponse},
      unauthorized: @unauthorized,
      forbidden: {"Public or cache keys", "application/json", ErrorResponse},
      not_found:
        {"No such project, or no pending push of this key", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      conflict:
        {"Uploads missing, or the change's latest version is archived", "application/json",
         %Schema{oneOf: [StoredChangeUploadsMissingResponse, StoredChangeArchivedResponse]}},
      unprocessable_entity: @slug,
      service_unavailable:
        {"No object store configured, or the store cannot answer; retry after `retry-after`",
         "application/json", ErrorResponse}
    ]
  )

  @doc "Commits a pending push."
  def commit(conn, %{"push_id" => push_id}) do
    %{project: project, current_api_key: api_key} = conn.assigns

    case StoredChanges.commit(project, api_key, push_id) do
      {:ok, status, version, replaced} ->
        render_push(conn, status, version, replaced)

      {:error, :not_found} ->
        {:error,
         {:not_found,
          "No pending push #{push_id} of this key in this project; it expired, ended or " <>
            "was never made, so push the change again"}}

      {:error, :object_store_unconfigured} ->
        conn
        |> put_resp_header("retry-after", "1")
        |> FallbackController.call(
          no_store(
            "ask the server's operator to configure it and commit again, or push the change " <>
              "without artifacts"
          )
        )

      error ->
        error
    end
  end

  defp render_push(conn, status, version, replaced) do
    conn
    |> put_status(if(status == :created, do: :created, else: :ok))
    |> render(:push, version: version, duplicate: status == :duplicate, replaced: replaced)
  end

  operation(:index,
    summary: "List stored changes",
    description:
      "By latest version, newest latest push first, ties by id. Each row lists the project's " <>
        "change requests whose `change_id` is the row's id, by number. Public keys may list.",
    parameters:
      ApiParams.project() ++
        ApiParams.version_page() ++
        [
          status: [
            in: :query,
            schema: %OpenApiSpex.Schema{type: :string, enum: Push.statuses()},
            description: "Matched against the latest version",
            required: false
          ]
        ],
    responses: [
      ok: {"One page of changes", "application/json", StoredChangeListResponse},
      unauthorized: @unauthorized,
      forbidden: {"Cache keys", "application/json", ErrorResponse},
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity:
        {"Invalid limit, cursor, status or project slug", "application/json",
         ValidationErrorResponse}
    ]
  )

  @doc "Lists stored changes."
  def index(conn, params) do
    with {:ok, page} <-
           StoredChanges.list(conn.assigns.project, Map.take(params, ~w(limit cursor status))) do
      render(conn, :index,
        changes: page.changes,
        change_requests: page.change_requests,
        next_cursor: page.next_cursor
      )
    end
  end

  operation(:show,
    summary: "Show a stored change",
    description:
      "The latest version with every file and the project's change requests whose " <>
        "`change_id` is the id. Private keys only.",
    parameters: ApiParams.project() ++ @change_id,
    responses: [
      ok: {"The latest version", "application/json", StoredChangeResponse},
      unauthorized: @unauthorized,
      forbidden: @content_forbidden,
      not_found: {"No such project or change", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity: @slug
    ]
  )

  @doc "Shows a stored change."
  def show(conn, %{"change_id" => change_id}) do
    with :ok <- require_private(conn),
         {:ok, found} <- conn.assigns.project |> StoredChanges.get(change_id) |> named(change_id) do
      render(conn, :show, version: found.version, change_requests: found.change_requests)
    end
  end

  operation(:versions,
    summary: "List a stored change's versions",
    description:
      "Newest first, without files. Public keys may list, and see only `version`, `status`, " <>
        "`pushed_at`, `source`, `latest` and `pushed_by` null.",
    parameters: ApiParams.project() ++ @change_id ++ ApiParams.version_page(),
    responses: [
      ok: {"One page of versions", "application/json", StoredChangeVersionListResponse},
      unauthorized: @unauthorized,
      forbidden: {"Cache keys", "application/json", ErrorResponse},
      not_found: {"No such project or change", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity:
        {"Invalid limit, cursor or project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Lists versions."
  def versions(conn, %{"change_id" => change_id} = params) do
    with {:ok, page} <-
           conn.assigns.project
           |> StoredChanges.list_versions(change_id, Map.take(params, ~w(limit cursor)))
           |> named(change_id) do
      render(conn, :versions,
        versions: page.versions,
        next_cursor: page.next_cursor,
        redact?: not ApiKey.can_write?(conn.assigns.current_api_key)
      )
    end
  end

  operation(:show_version,
    summary: "Show a stored change version",
    description:
      "Version `n` with its files and the change's `latest_status`. Private keys only.",
    parameters:
      ApiParams.project() ++
        @change_id ++
        [n: [in: :path, type: :integer, description: "Version number", required: true]],
    responses: [
      ok: {"The version", "application/json", StoredChangeVersionResponse},
      unauthorized: @unauthorized,
      forbidden: @content_forbidden,
      not_found: {"No such project, change or version", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity: @slug
    ]
  )

  @doc "Shows one version."
  def show_version(conn, %{"change_id" => change_id, "n" => n}) do
    with :ok <- require_private(conn),
         {:ok, version} <- find_version(conn.assigns.project, change_id, n) do
      render(conn, :show_version, version: version)
    end
  end

  operation(:artifact,
    summary: "Download a stored change artifact",
    description:
      "Redirects to a presigned download of the artifact, served with its digest's stored " <>
        "`content_type`. `path` is the artifact's path without its leading `artifacts/`. " <>
        "Private keys only; a public key is `403` whether or not the artifact exists.",
    parameters:
      ApiParams.project() ++
        @change_id ++
        [
          n: [in: :path, type: :integer, description: "Version number", required: true],
          path: [
            in: :path,
            type: :string,
            description: "The artifact's path without `artifacts/`, such as `bug/repro.mp4`",
            required: true
          ]
        ],
    responses: [
      found: "Redirect to a presigned download; the URL is a bearer credential",
      unauthorized: @unauthorized,
      forbidden: @content_forbidden,
      not_found:
        {"No such project, change, version or artifact", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity: @slug,
      service_unavailable: {"No object store configured", "application/json", ErrorResponse}
    ]
  )

  @doc "Redirects to an artifact's presigned download."
  def artifact(conn, %{"change_id" => change_id, "n" => n, "path" => segments}) do
    path = "artifacts/" <> Enum.join(segments, "/")

    with :ok <- require_private(conn),
         :ok <-
           if(ObjectStore.configured?(),
             do: :ok,
             else: no_store("ask the server's operator to configure it to download artifacts")
           ),
         {:ok, object} <- find_artifact(conn.assigns.project, change_id, n, path) do
      redirect(conn, external: StoredChanges.download_url(object))
    end
  end

  defp find_artifact(project, change_id, n, path) do
    result =
      case LoadChangeRequest.parse(n) do
        {:ok, number} -> StoredChanges.get_artifact(project, change_id, number, path)
        :invalid -> find_version(project, change_id, n)
      end

    case named(result, change_id) do
      {:error, :version_not_found} ->
        no_version(change_id, n)

      {:error, :artifact_not_found} ->
        {:error,
         {:not_found,
          "Version #{n} of #{change_id} has no artifact #{path}; read the version to list its artifacts"}}

      other ->
        other
    end
  end

  operation(:delete,
    summary: "Delete a stored change",
    description:
      "Deletes the change and every version (`204`). Refused with `409`, listing them, " <>
        "while any change request of the project, in any state, has the id as `change_id`.",
    parameters: ApiParams.project() ++ @change_id,
    responses: [
      no_content: "Deleted",
      unauthorized: @unauthorized,
      forbidden: {"Public or cache keys", "application/json", ErrorResponse},
      not_found: {"No such project or change", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      conflict:
        {"Change requests link the change", "application/json", StoredChangeLinkedResponse},
      unprocessable_entity: @slug
    ]
  )

  @doc "Deletes a stored change."
  def delete(conn, %{"change_id" => change_id}) do
    %{project: project, current_api_key: api_key} = conn.assigns

    with :ok <- project |> StoredChanges.delete(api_key, change_id) |> named(change_id) do
      send_resp(conn, :no_content, "")
    end
  end

  defp require_private(conn) do
    if ApiKey.can_write?(conn.assigns.current_api_key) do
      :ok
    else
      {:error,
       {:forbidden,
        "Public (pk_) keys cannot read a stored change or one of its versions; " <>
          "use a private (sk_) key, or list the changes and their versions"}}
    end
  end

  defp find_version(project, change_id, n) do
    result =
      case LoadChangeRequest.parse(n) do
        {:ok, number} ->
          StoredChanges.get_version(project, change_id, number)

        :invalid ->
          with {:ok, _found} <- StoredChanges.get(project, change_id),
               do: {:error, :version_not_found}
      end

    case named(result, change_id) do
      {:error, :version_not_found} -> no_version(change_id, n)
      other -> other
    end
  end

  defp no_version(change_id, n) do
    {:error,
     {:not_found,
      "#{change_id} has no version #{n}; list its versions to find the version numbers"}}
  end

  defp named({:error, :not_found}, change_id) do
    {:error,
     {:not_found,
      "No stored change #{change_id} in this project; list the project's changes to find its id"}}
  end

  defp named(result, _change_id), do: result
end
