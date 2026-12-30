defmodule GoodFlowsWeb.Api.V1.StoredChangeController do
  @moduledoc """
  Stored goodflows changes under `/api/v1/projects/:project/changes`.

  Any `sk_` key of the account creates, pushes, moves, edits the fields
  of, reads and deletes (project write pipeline for create, push, move,
  field edit and delete); the approving move to `ready_for_agent` also
  passes the project's `scenarios.approver` and, for its orchestrator,
  `orchestrator.approve_changes`. `pk_` keys list changes and
  versions, with the pusher null and each assignee's email null; a `pk_`
  read of a change or a version is `403` whether or not the id exists, as
  is a read of its moves, and so is a `pk_` list filtered by an assignee
  email. `ck_` keys are `403`. Create, push, move and field edit bodies are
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
  alias GoodFlows.StoredChanges.{Change, Push}
  alias GoodFlowsWeb.{ApiParams, FallbackController}
  alias GoodFlowsWeb.Plugs.{JsonBody, LoadChangeRequest}

  alias GoodFlowsWeb.Schemas.{
    ErrorResponse,
    StoredChangeArtifactSizeMismatchResponse,
    StoredChangeConflictResponse,
    StoredChangeCreateRequest,
    StoredChangeDeleteConflictResponse,
    StoredChangeListResponse,
    StoredChangeMoveRequest,
    StoredChangePendingPushResponse,
    StoredChangePushRequest,
    StoredChangePushResponse,
    StoredChangeResponse,
    StoredChangeStateResponse,
    StoredChangeTransitionListResponse,
    StoredChangeUpdateErrorResponse,
    StoredChangeUpdateRequest,
    StoredChangeUploadsMissingResponse,
    StoredChangeValidateRequest,
    StoredChangeValidationResponse,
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
       when action in [:create, :push, :move, :update, :validate]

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
    summary: "Create a stored change",
    description: """
    Creates the change `id` with `title` in `backlog`, with no version and no approval
    (`201`), and records the creation as a move from null to `backlog`. Push its files with
    `POST /changes/{change_id}/versions` and `base_version` 0. An id the project already has,
    in any state, is `409` `change_exists` with that change's `state` and `title`, creating
    nothing. A body other than `id` (1 to 64 bytes matching `[a-z0-9][a-z0-9-]*`), `title`
    (1 to 200 characters after trimming, no control characters), an optional `description`
    (plain text of at most 4,000 characters after trimming, no U+0000; null or blank for none)
    and an optional `type` (`feature`, the default, `fix` or `chore`) is `422`. The first push
    replaces `type` with the one in its `change.md`.
    """,
    parameters: ApiParams.project(),
    request_body:
      {"Id, title, optional description and optional type", "application/json",
       StoredChangeCreateRequest, required: true},
    responses: [
      created: {"The new change", "application/json", StoredChangeResponse},
      bad_request: {"Malformed JSON or unreadable body", "application/json", ErrorResponse},
      unauthorized: @unauthorized,
      forbidden: {"Public or cache keys", "application/json", ErrorResponse},
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      request_timeout: {"Body was not received in time", "application/json", ErrorResponse},
      conflict: {"`change_exists`", "application/json", StoredChangeConflictResponse},
      request_entity_too_large: {"Body exceeds 16 MiB", "application/json", ErrorResponse},
      unsupported_media_type:
        {"Not `application/json`, or a `Content-Encoding` other than `identity`",
         "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid id, title, description, type, body or project slug", "application/json",
         ValidationErrorResponse}
    ]
  )

  @doc "Creates a stored change."
  def create(conn, _params) do
    %{project: project, current_api_key: api_key} = conn.assigns

    with {:ok, change} <- StoredChanges.create(project, api_key, conn.private.json_body),
         {:ok, found} <- StoredChanges.get(project, change.change_id) do
      conn
      |> put_status(:created)
      |> render(:show, change: found.change, version: nil, change_requests: found.change_requests)
    end
  end

  operation(:update,
    summary: "Edit a stored change's work fields",
    description: """
    Sets the fields the body sends, any of `title`, `description`, `assignee`, `priority`,
    `tags` and `rank`,
    in every state, `done` and `abandoned` included, and answers `200` with the change as
    `GET /changes/{change_id}` returns it, without `files`. A field edit never stores a
    version, records a move, or changes the state or `approved_version`. One that changes a
    field sets `updated_at`; one that changes nothing, such as placing a change where it
    already is, answers `200` and records nothing. Edits of different fields sent at once all
    stick, and for one field the edit that takes effect last wins.

    `title` and `description` follow the rules of creation, and a null or blank `description`
    clears it. `assignee` is a member's email, matched ignoring
    case, or null to unassign. `priority` is `none`, `low`, `medium`, `high` or `urgent`.
    `tags` is the full list of tag names, matched ignoring case, at most 20; it replaces the
    change's tags and never creates a tag. `rank` is `{"before": id}` or `{"after": id}` and
    places the change directly before or after that change in the project's one board order;
    the position itself is never shown.

    Decided in this order: `403` for a public key, `404` for an unknown id, `422` on the body
    (the field at fault), `422` `unknown_assignee`, `422` `unknown_tag` naming every unknown
    name, then `422` `unknown_neighbor` for a `rank` that names no other change of the
    project. Any private key may edit, without the approver policy.
    """,
    parameters: ApiParams.project() ++ @change_id,
    request_body:
      {"The fields to set", "application/json", StoredChangeUpdateRequest, required: true},
    responses: [
      ok: {"The change after the edit, without files", "application/json", StoredChangeResponse},
      bad_request: {"Malformed JSON or unreadable body", "application/json", ErrorResponse},
      unauthorized: @unauthorized,
      forbidden: {"Public or cache keys", "application/json", ErrorResponse},
      not_found: {"No such project or change", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      request_timeout: {"Body was not received in time", "application/json", ErrorResponse},
      request_entity_too_large: {"Body exceeds 16 MiB", "application/json", ErrorResponse},
      unsupported_media_type:
        {"Not `application/json`, or a `Content-Encoding` other than `identity`",
         "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid body, `unknown_assignee`, `unknown_tag` or `unknown_neighbor`, or project slug",
         "application/json",
         %Schema{oneOf: [StoredChangeUpdateErrorResponse, ValidationErrorResponse]}}
    ]
  )

  @doc "Edits a stored change's work fields."
  def update(conn, %{"change_id" => change_id}) do
    %{project: project, current_api_key: api_key} = conn.assigns

    with {:ok, change} <-
           project
           |> StoredChanges.update(api_key, change_id, conn.private.json_body)
           |> named(change_id),
         {:ok, found} <- project |> StoredChanges.get(change.change_id) |> named(change_id) do
      render(conn, :edited,
        change: found.change,
        version: found.version,
        change_requests: found.change_requests
      )
    end
  end

  operation(:move,
    summary: "Move a stored change to another state",
    description: """
    A person's moves: `backlog` to `ready_for_human` (only with a version) and back;
    `ready_for_agent` to `backlog` or `ready_for_human`; `ready_for_agent` to `in_progress`
    (the start move); `backlog`, `ready_for_human`, `ready_for_agent`, `in_progress` or
    `in_review` to `abandoned`; `abandoned` to `backlog`; and the approving move to
    `ready_for_agent` from `backlog` or `ready_for_human`, which names `version`, the latest
    version, and sets `approved_version` to it. A move from `ready_for_agent`, `in_progress`
    or `in_review` to `backlog`, `ready_for_human` or `abandoned` clears `approved_version`;
    it otherwise stays set, through the start move, `in_progress`, `in_review` and `done`.

    The change's change requests make the other moves. Every move out of `done`, including
    to `done`, is `409` `transition_not_allowed`. Any other move to `in_review` or `done`
    (including `in_review` to `in_review`), or from `in_review` to `in_progress`, is `409`
    `state_derived`. Any other move not listed is `409` `transition_not_allowed`. A move to
    `abandoned` while a change request linking the change is `draft` or `open` is `409`
    `change_request_active`, listing those change requests. A move to the state the change is
    in, other than `in_review` and `done` (with the same `version` for `ready_for_agent`),
    answers `200` and records nothing; so does a repeated start, `in_progress` to
    `in_progress`.

    Decided in this order: `404`; `422` on the body; `state_derived` and
    `transition_not_allowed`; the `200` that records nothing; `change_request_active`; `403`
    `approver_forbidden` when the project's `scenarios.approver` refuses the approving move
    (`other_member`: the member who pushed the version may not approve it); `403`
    `orchestrator_forbidden` when the mover is the project's orchestrator and its
    `orchestrator.approve_changes` does not allow the latest version's `size` and `door`; `409`
    `version_conflict` when `version` is not the latest; `422` when the approved version has
    no `qa-scenarios.md` and is not a `chore`. Answers with the change's `state`, `title` and `approved_version`.

    Last, the move from `backlog` to `ready_for_human` and the approving move validate the
    latest version again against the specs snapshot current when the request starts, outside
    the change's locks, and store the fresh result as that version's `validation` whether the
    move succeeds or not. An invalid result is `409` `change_invalid` with the full
    `validation`, moving nothing; a latest version that changed meanwhile is `409`
    `version_conflict`; a validation that cannot finish is `503` with `retry-after`. The
    withdrawal from `ready_for_agent` to `ready_for_human` is not validated.
    """,
    parameters: ApiParams.project() ++ @change_id,
    request_body: {"The move", "application/json", StoredChangeMoveRequest, required: true},
    responses: [
      ok: {"The change after the move", "application/json", StoredChangeStateResponse},
      bad_request: {"Malformed JSON or unreadable body", "application/json", ErrorResponse},
      unauthorized: @unauthorized,
      forbidden:
        {"Public or cache keys, `approver_forbidden` or `orchestrator_forbidden`",
         "application/json", ErrorResponse},
      not_found: {"No such project or change", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      request_timeout: {"Body was not received in time", "application/json", ErrorResponse},
      conflict:
        {"`transition_not_allowed`, `state_derived`, `change_request_active`, " <>
           "`version_conflict` or `change_invalid`", "application/json",
         StoredChangeConflictResponse},
      request_entity_too_large: {"Body exceeds 16 MiB", "application/json", ErrorResponse},
      unsupported_media_type:
        {"Not `application/json`, or a `Content-Encoding` other than `identity`",
         "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid to, version or note, a version without qa-scenarios.md, or project slug",
         "application/json", ValidationErrorResponse},
      service_unavailable:
        {"Validation could not finish; retry after `retry-after`", "application/json",
         ErrorResponse}
    ]
  )

  @doc "Moves a stored change."
  def move(conn, %{"change_id" => change_id}) do
    %{project: project, current_api_key: api_key} = conn.assigns

    with {:ok, change} <-
           project
           |> StoredChanges.move(api_key, change_id, conn.private.json_body)
           |> named(change_id) do
      render(conn, :change, change: change)
    end
  end

  operation(:transitions,
    summary: "List a stored change's moves",
    description:
      "The change's recorded moves, newest first, with the member and key that made each. " <>
        "Private keys only; a public key is `403` whether or not the id exists.",
    parameters: ApiParams.project() ++ @change_id ++ ApiParams.version_page(),
    responses: [
      ok: {"One page of moves", "application/json", StoredChangeTransitionListResponse},
      unauthorized: @unauthorized,
      forbidden: @content_forbidden,
      not_found: {"No such project or change", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity:
        {"Invalid limit, cursor or project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Lists a stored change's moves."
  def transitions(conn, %{"change_id" => change_id} = params) do
    with :ok <- require_private(conn),
         {:ok, page} <-
           conn.assigns.project
           |> StoredChanges.list_transitions(change_id, Map.take(params, ~w(limit cursor)))
           |> named(change_id) do
      render(conn, :transitions, transitions: page.transitions, next_cursor: page.next_cursor)
    end
  end

  operation(:push,
    summary: "Push a version of a stored change",
    description: """
    Stores the files of a created goodflows change as its next version (`201`). An id never
    created is `404`. A push whose paths, every file's bytes, artifacts and `archive` flag
    equal the latest version stores nothing and answers `200` with `duplicate` true and that
    version, whose `source` is the push that created it. `replaced_version` is the version
    that was latest before the push: null for a change with no version, the latest version
    for a duplicate. Every answer carries the change's `state` and `approved_version` after
    the push: a push to a change in `ready_for_agent` moves it to `ready_for_human` and
    clears the approval.

    `base_version` names the latest version the push was written against (0 for none); any
    other is `409` `version_conflict` with the latest version's number, type, files and
    artifacts.
    A change in `in_progress`, `in_review`, `done` or `abandoned` takes no ordinary push
    (`409` `change_locked`). An archive push (`archive` true) is accepted in `in_progress`
    or `in_review`, whether or not the change has an archived version, and in `done` while
    its latest version is not archived (`409` `archive_not_allowed` in any other state). It
    must carry `verification.md`, the approved version's type, and a `qa-scenarios.md` that
    only adds scenarios to the approved version's, as an intent upload's change approval
    credit measures it, whatever the project's `scenarios.approver`, or none when the
    approved version has none (`422` naming what disqualified the file), stores the
    version marked archived, and changes no state. Once the change is
    `done` and its latest version is archived, every push other than a duplicate is `409`
    `change_archived`; before `done`, an archived version refuses no push.

    Only what the server relies on is checked (`422`, storing nothing): the body has
    `files`, `source`, `base_version` and optionally `archive` and `artifacts`, nothing else;
    every path is a file of a goodflows change; at most 100 files and 2,097,152 bytes of
    text; no U+0000; `change.md` has `format` `goodflows-change/2`, no `status`, and an `id`
    equal to the URL's; and `qa-scenarios.md`, when present, passes the scenario-set front
    matter check with `source` `intent` and `change` equal to the id.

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

    Refusals are answered in the order `413`, `415`, `400`, `404`, `422`, `503` (artifacts
    declared without an object store; or, with `retry-after: 1`, a store that cannot answer),
    `507` (new artifacts over the project's storage cap), then the duplicate `200`,
    `change_archived`, `change_locked` or `archive_not_allowed`, `version_conflict`, and the
    archive push's type and `qa-scenarios.md` (`422`), and last, for an archive push, `409`
    `change_invalid`. Any private key may push. Presigned URLs are bearer credentials.

    `type` in `change.md` is `feature`, `fix` or `chore`; a version without it, or with any
    other value, is stored as a `feature`, and any other value is a validation error.

    Every stored version is validated with goodflows 0.15.0's change rules, and those of its
    type, against the project's current specs snapshot, and the answer carries the result as `validation`. A
    validation error never refuses a push other than an archive push, which passes when the
    version is valid against the current snapshot or the one the approving move validated
    against; otherwise `409` `change_invalid`, storing nothing. A validation that cannot
    finish within 5 s stores the version with one error with `path` null; for an archive
    push it is `503` with `retry-after`, storing nothing. A `202` carries no result: the
    version is validated at commit.
    """,
    parameters: ApiParams.project() ++ @change_id,
    request_body:
      {"Files, source and base version", "application/json", StoredChangePushRequest,
       required: true},
    responses: [
      created: {"New version", "application/json", StoredChangePushResponse},
      ok: {"Identical to the latest version", "application/json", StoredChangePushResponse},
      accepted:
        {"Pending: upload the missing artifacts, then commit", "application/json",
         StoredChangePendingPushResponse},
      bad_request: {"Malformed JSON or unreadable body", "application/json", ErrorResponse},
      unauthorized: @unauthorized,
      forbidden: {"Public or cache keys", "application/json", ErrorResponse},
      not_found: {"No such project or change", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      request_timeout: {"Body was not received in time", "application/json", ErrorResponse},
      conflict:
        {"`version_conflict`, `change_locked`, `archive_not_allowed`, `change_archived` or, " <>
           "for an archive push, `change_invalid`", "application/json",
         StoredChangeConflictResponse},
      request_entity_too_large: {"Body exceeds 16 MiB", "application/json", ErrorResponse},
      unsupported_media_type:
        {"Not `application/json`, or a `Content-Encoding` other than `identity`",
         "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid body, path, limit, artifact, citation, change.md or qa-scenarios.md, " <>
           "a stored digest declared with another size, or project slug", "application/json",
         %Schema{oneOf: [ValidationErrorResponse, StoredChangeArtifactSizeMismatchResponse]}},
      service_unavailable:
        {"Artifacts declared and no object store configured, the store cannot answer, or an " <>
           "archive push's validation could not finish", "application/json", ErrorResponse},
      insufficient_storage:
        {"New artifacts would exceed the project's artifact storage cap", "application/json",
         ErrorResponse}
    ]
  )

  @doc "Pushes a version of a stored change."
  def push(conn, %{"change_id" => change_id}) do
    %{project: project, current_api_key: api_key} = conn.assigns
    opts = [body_sha256: conn.private.json_body_sha256]

    case project
         |> StoredChanges.push(api_key, change_id, conn.private.json_body, opts)
         |> named(change_id) do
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
    when the latest version became identical meanwhile. The duplicate check, the base version,
    the lock, the archive rules, the move a push makes in `ready_for_agent` and the version
    number are decided now. A commit before every upload is `409` with `error`
    `uploads_missing` naming the missing paths, and the push stays committable; a
    `version_conflict`, `change_locked`, `archive_not_allowed` or `change_archived` `409` ends
    the push, and a later commit of it is `404`. Until the push expires, a commit after the
    first successful one, or after a resend that stored or matched a version, answers with
    that answer's status, `version` and `replaced_version`, carrying the change's current
    `state` and `approved_version`, and stores nothing new. An unknown, expired or ended push, or one another
    key made, is `404`. No object store configured, or a store that cannot answer, is `503`
    with `retry-after: 1`, storing nothing and leaving the push committable. The version is
    validated now, against the snapshot current at commit; an archive push found invalid is
    `409` `change_invalid` and ends the push, and one whose validation cannot finish is `503`
    and stays committable.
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
        {"Uploads missing, or a push conflict (including `change_invalid`) that ends the push",
         "application/json",
         %Schema{oneOf: [StoredChangeUploadsMissingResponse, StoredChangeConflictResponse]}},
      unprocessable_entity:
        {"An archive push's type is not the approval's, or its qa-scenarios.md does not only " <>
           "add scenarios to the approval's, " <>
           "or project slug", "application/json", ValidationErrorResponse},
      service_unavailable:
        {"No object store configured, the store cannot answer, or validation could not " <>
           "finish; retry after `retry-after`", "application/json", ErrorResponse}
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

  operation(:validate,
    summary: "Validate a change's files without storing them",
    description: """
    Validates `files` and optional `artifacts`, as a push carries them, as a push of the change
    named by `change.md`'s `id` would be validated, whether or not that change exists, and
    answers `200` with the result. Stores nothing and records no event. Only a push's `400`,
    `413`, `415` and `422` body checks refuse it, never a missing change, `change_locked` or
    `change_archived`; any other top-level key is `422`. Declared artifacts are checked by
    their path and SHA-256 whether or not the project stores their bytes. A validation that
    cannot finish is `503` with `retry-after`. Private keys only.
    """,
    parameters: ApiParams.project(),
    request_body:
      {"Files and artifacts", "application/json", StoredChangeValidateRequest, required: true},
    responses: [
      ok: {"The validation result", "application/json", StoredChangeValidationResponse},
      bad_request: {"Malformed JSON or unreadable body", "application/json", ErrorResponse},
      unauthorized: @unauthorized,
      forbidden: {"Public or cache keys", "application/json", ErrorResponse},
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      request_timeout: {"Body was not received in time", "application/json", ErrorResponse},
      request_entity_too_large: {"Body exceeds 16 MiB", "application/json", ErrorResponse},
      unsupported_media_type:
        {"Not `application/json`, or a `Content-Encoding` other than `identity`",
         "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid body, path, limit, artifact, citation, change.md or qa-scenarios.md, or " <>
           "project slug", "application/json", ValidationErrorResponse},
      service_unavailable:
        {"Validation could not finish; retry after `retry-after`", "application/json",
         ErrorResponse}
    ]
  )

  @doc "Validates a change's files without storing them."
  def validate(conn, _params) do
    with {:ok, result} <- StoredChanges.validate(conn.assigns.project, conn.private.json_body) do
      json(conn, %{data: result})
    end
  end

  operation(:index,
    summary: "List stored changes",
    description: """
    One page of the project's changes in the order `sort` names: `updated` (the default,
    `updated_at` newest first, then id), `rank` (the board order) or `priority` (`urgent`
    first and `none` last, ties by `updated_at` newest first, then id). Each row has the
    change's `state`, `title`, `approved_version`, work fields and latest version's listing
    fields, and lists the project's change requests whose `change_id` is the row's id, by
    number.

    `state`, `tag` and `priority` take one or more comma-separated values; a change must have
    every tag named. `assignee` is a member's email, or `none` for unassigned changes. An
    unknown state, priority or sort, an email of no member, a tag name the project does not
    have, a cursor of another sort and a `status` parameter are `422`. Cursors are opaque and
    belong to one sort; a change moved while a client pages may be missed or repeated. Public
    keys may list, with each assignee's email null; a public key filtering by an assignee
    email is `403`, while `assignee=none` is allowed.
    """,
    parameters:
      ApiParams.project() ++
        ApiParams.version_page() ++
        [
          state: [
            in: :query,
            schema: %OpenApiSpex.Schema{type: :string},
            description:
              "One or more comma-separated states of " <>
                Enum.join(StoredChanges.states(), ", "),
            required: false
          ],
          assignee: [
            in: :query,
            schema: %OpenApiSpex.Schema{type: :string},
            description:
              "A member's email, matched ignoring case (private keys only), or `none` for " <>
                "unassigned changes",
            required: false
          ],
          tag: [
            in: :query,
            schema: %OpenApiSpex.Schema{type: :string},
            description:
              "One or more comma-separated tag names, matched ignoring case; a change must " <>
                "have every one",
            required: false
          ],
          priority: [
            in: :query,
            schema: %OpenApiSpex.Schema{type: :string},
            description:
              "One or more comma-separated priorities of " <>
                Enum.join(Change.priorities(), ", "),
            required: false
          ],
          sort: [
            in: :query,
            schema: %OpenApiSpex.Schema{type: :string, enum: ~w(updated rank priority)},
            description: "`updated` (the default), `rank` or `priority`",
            required: false
          ]
        ],
    responses: [
      ok: {"One page of changes", "application/json", StoredChangeListResponse},
      unauthorized: @unauthorized,
      forbidden:
        {"Cache keys, or a public key filtering by an assignee email", "application/json",
         ErrorResponse},
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity:
        {"Invalid limit, cursor, state, assignee, tag, priority or sort, a status parameter, " <>
           "or project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Lists stored changes."
  def index(conn, params) do
    public? = not ApiKey.can_write?(conn.assigns.current_api_key)

    with :ok <- check_assignee_filter(public?, params["assignee"]),
         {:ok, page} <-
           StoredChanges.list(
             conn.assigns.project,
             Map.take(params, ~w(limit cursor state status assignee tag priority sort))
           ) do
      render(conn, :index,
        changes: page.changes,
        change_requests: page.change_requests,
        next_cursor: page.next_cursor,
        redact?: public?
      )
    end
  end

  defp check_assignee_filter(true, assignee) when assignee not in [nil, "none"] do
    {:error,
     {:forbidden,
      "Public (pk_) keys cannot filter by an assignee's email; use a private (sk_) key, or " <>
        "assignee=none for unassigned changes"}}
  end

  defp check_assignee_filter(_public?, _assignee), do: :ok

  operation(:show,
    summary: "Show a stored change",
    description:
      "The change's `state`, `title`, `type`, `description`, `approved_version`, `assignee`, " <>
        "`priority`, `tags` and " <>
        "`updated_at`, its latest version with every " <>
        "file (every version field but `type` null for a change with no version), and the project's " <>
        "change requests whose `change_id` is the id. Private keys only.",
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
      render(conn, :show,
        change: found.change,
        version: found.version,
        change_requests: found.change_requests
      )
    end
  end

  operation(:versions,
    summary: "List a stored change's versions",
    description:
      "Newest first, without files. Public keys may list, and see only `version`, `archived`, " <>
        "`approved`, `pushed_at`, `source`, `latest` and `pushed_by` null.",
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
    description: "Version `n` with its files and the change's `state`. Private keys only.",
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
      "Deletes the change, every version and every recorded move (`204`). Refused with `409`, listing them, " <>
        "while any change request of the project, in any state, has the id as `change_id`. " <>
        "Otherwise refused with `409` `change_archived`, with the latest archived version's " <>
        "number in `archived_version`, while the change has any version marked archived, in " <>
        "any state; no key or role deletes such a change. A refused delete removes nothing " <>
        "and records no event.",
    parameters: ApiParams.project() ++ @change_id,
    responses: [
      no_content: "Deleted",
      unauthorized: @unauthorized,
      forbidden: {"Public or cache keys", "application/json", ErrorResponse},
      not_found: {"No such project or change", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      conflict:
        {"Change requests link the change, or it has an archived version", "application/json",
         StoredChangeDeleteConflictResponse},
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
        "Public (pk_) keys cannot read a stored change, one of its versions or its moves; " <>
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
