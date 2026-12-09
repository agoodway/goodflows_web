defmodule GoodFlowsWeb.Api.V1.SpecsSnapshotController do
  @moduledoc """
  The project's specs snapshot under `/api/v1/projects/:project/specs`.

  Any `sk_` key of the account uploads (project write pipeline) and
  reads; a `pk_` key is `403` on both, and `ck_` keys are `403`. The
  upload body is strict JSON read after the project is resolved, up to
  16 MiB; its JSON errors are rendered like a push's, so a file holding
  U+0000 is named by its path.
  """
  use GoodFlowsWeb, :controller
  use OpenApiSpex.ControllerSpecs

  alias GoodFlows.Accounts.ApiKey
  alias GoodFlows.SpecsSnapshots
  alias GoodFlows.StoredChanges.Push
  alias GoodFlowsWeb.ApiParams
  alias GoodFlowsWeb.Plugs.JsonBody

  alias GoodFlowsWeb.Schemas.{
    ErrorResponse,
    SpecsSnapshotRequest,
    SpecsSnapshotResponse,
    SpecsSnapshotUploadResponse,
    ValidationErrorResponse
  }

  plug JsonBody,
       [
         limit: :specs_snapshot_max_body_bytes,
         default: 16_777_216,
         errors: {Push, :json_errors}
       ]
       when action in [:update]

  action_fallback GoodFlowsWeb.FallbackController

  tags(["Specs snapshots"])

  @unauthorized {"Missing, expired or revoked API key", "application/json", ErrorResponse}
  @not_acceptable {"`Accept` does not allow JSON", "application/json", ErrorResponse}

  operation(:update,
    summary: "Upload the project's specs snapshot",
    description: """
    Makes `files`, every `goodflows/specs/<capability>/spec.md` of the repository at
    `commit`, and `archived`, the ids of the changes under `goodflows/changes/archive/`,
    the project's current specs snapshot (`201`), keeping earlier snapshots by commit.
    Validation uses the snapshot current when it starts. A body whose `commit`, `files`
    and `archived` equal the current snapshot is `200` with `unchanged` true, storing
    nothing and recording no event; the same commit with different files or `archived`
    replaces it. Of concurrent uploads, the one that commits last is current. A new
    snapshot records a `specs_uploaded` event.

    Refused with `422`, storing nothing, when a path is not
    `goodflows/specs/<capability>/spec.md` (`<capability>` one or more `/`-separated
    `[a-z0-9][a-z0-9-]*` segments), a file contains U+0000 or has no `## Requirements`
    heading, there are more than 500 files or 8,388,608 bytes of spec text, `archived` has
    more than 10,000 ids, repeats one or holds one that is not a change id, or the body
    has any other key. Strict JSON, 16 MiB. A snapshot that is not current is deleted
    90 days after it stopped being current; the current one is kept.
    """,
    parameters: ApiParams.project(),
    request_body:
      {"Commit, spec files and archived change ids", "application/json", SpecsSnapshotRequest,
       required: true},
    responses: [
      created: {"New current snapshot", "application/json", SpecsSnapshotUploadResponse},
      ok: {"Equal to the current snapshot", "application/json", SpecsSnapshotUploadResponse},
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
        {"Invalid commit, files, archived ids, body or project slug", "application/json",
         ValidationErrorResponse}
    ]
  )

  @doc "Uploads the specs snapshot."
  def update(conn, _params) do
    %{project: project, current_api_key: api_key} = conn.assigns

    with {:ok, status, snapshot} <-
           SpecsSnapshots.upload(project, api_key, conn.private.json_body) do
      conn
      |> put_status(if(status == :created, do: :created, else: :ok))
      |> render(:upload, snapshot: snapshot, unchanged: status == :unchanged)
    end
  end

  operation(:show,
    summary: "Show the project's current specs snapshot",
    description:
      "The current snapshot's `commit`, upload time, `files` and `archived`, or `404` " <>
        "when the project has none. Private keys only.",
    parameters: ApiParams.project(),
    responses: [
      ok: {"The current snapshot", "application/json", SpecsSnapshotResponse},
      unauthorized: @unauthorized,
      forbidden: {"Public or cache keys", "application/json", ErrorResponse},
      not_found: {"No such project, or no snapshot uploaded", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity: {"Invalid project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Shows the current snapshot."
  def show(conn, _params) do
    with :ok <- require_private(conn),
         {:ok, snapshot} <- current(conn.assigns.project) do
      render(conn, :show, snapshot: snapshot)
    end
  end

  defp current(project) do
    case SpecsSnapshots.current(project) do
      {:ok, snapshot} ->
        {:ok, snapshot}

      {:error, :not_found} ->
        {:error,
         {:not_found,
          "This project has no specs snapshot; upload one with PUT /api/v1/projects/" <>
            "#{project.slug}/specs"}}
    end
  end

  defp require_private(conn) do
    if ApiKey.can_write?(conn.assigns.current_api_key) do
      :ok
    else
      {:error,
       {:forbidden, "Public (pk_) keys cannot read the specs snapshot; use a private (sk_) key"}}
    end
  end
end
