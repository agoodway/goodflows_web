defmodule GoodFlowsWeb.Api.V1.MergeLeaseController do
  @moduledoc """
  Merge slot leases under `/api/v1/projects/:project`: acquire for a change
  request (`POST …/change-requests/:number/merge-lease`), heartbeat
  (`POST …/merge-leases/:lease_id/heartbeat`), release
  (`DELETE …/merge-leases/:lease_id`) and conflict resolution reports
  (`PUT …/merge-leases/:lease_id/resolution`).

  Every route is on the project write pipeline: `sk_` keys of the account
  only (`pk_` and `ck_` keys are `403`). Any private key of the account
  that names a lease ID may heartbeat it, release it, or report a
  resolution under it. See
  `GoodFlows.MergeLeases` for the rules.
  """
  use GoodFlowsWeb, :controller
  use OpenApiSpex.ControllerSpecs

  alias GoodFlows.MergeLeases
  alias GoodFlowsWeb.ApiParams
  alias GoodFlowsWeb.Plugs.{JsonBody, LoadChangeRequest}

  alias GoodFlowsWeb.Schemas.{
    CodedConflictResponse,
    ErrorResponse,
    MergeLeaseRequest,
    MergeLeaseResponse,
    MergeResolutionRequest,
    MergeResolutionResponse,
    ValidationErrorResponse
  }

  plug LoadChangeRequest when action in [:acquire]

  plug JsonBody,
       [limit: :change_request_max_body_bytes, default: 65_536] when action in [:acquire]

  plug JsonBody,
       [limit: :change_request_git_facts_max_body_bytes, default: 16_777_216]
       when action in [:resolution]

  action_fallback GoodFlowsWeb.FallbackController

  tags(["Merge leases"])

  @number_param [
    number: [in: :path, type: :integer, description: "Change request number", required: true]
  ]

  @lease_param [
    lease_id: [
      in: :path,
      type: :string,
      description: "Lease ID. One that names no active lease of the project is `409`.",
      required: true
    ]
  ]

  @unauthorized {"Missing, expired or revoked API key", "application/json", ErrorResponse}
  @forbidden {"Public or cache keys", "application/json", ErrorResponse}
  @not_acceptable {"`Accept` does not allow JSON", "application/json", ErrorResponse}
  @not_active {"`lease_not_active`: unknown, released or expired lease", "application/json",
               CodedConflictResponse}

  operation(:acquire,
    summary: "Acquire the merge slot",
    description: """
    Takes the merge slot of the project and the change request's
    `target_branch` for `merge.lease_ttl` (default 10 minutes). The change
    request must be `open` (else `not_open`), `head` its last reported head
    (else `stale_head` with the current `head`) and its verdict `mergeable`
    (else `not_mergeable` with its `state`). A slot held by a live lease is
    `slot_taken` with the holder's change request number and expiry. While
    the slot's merge line has entries (`…/merge-queue`), only the change
    request whose entry is `ready` may take a free slot; any other acquire
    is `slot_taken` without `holder`, with `next_change_request` (the first
    in line) and `position` when the caller is in line. Acquiring alone
    never joins the line. With `queue_entry`, the acquire succeeds only for
    that `ready` turn, else `stale_queue_entry`. A successful acquire takes
    the change request out of the line. When the slot keeps moving (a concurrent retarget) through
    every retry, the change request is re-read and the answer is
    `not_open`, `stale_head`, the lease this key already holds there
    (`200`), `slot_taken` with the holder of a live lease on its current
    slot, or `slot_taken` without `holder` when that slot is free. The same key asking again for the change request that
    holds the lease, at the same head, gets that lease back (`200`). A
    lease past its `expires_at` holds no slot. Holding the lease does not
    stop other clients from merging; it coordinates cooperating clients.
    """,
    parameters: ApiParams.project() ++ @number_param,
    request_body: {"Head and base", "application/json", MergeLeaseRequest, required: true},
    responses: [
      created: {"Acquired", "application/json", MergeLeaseResponse},
      ok: {"The lease this key already holds", "application/json", MergeLeaseResponse},
      bad_request: {"Malformed JSON or unreadable body", "application/json", ErrorResponse},
      unauthorized: @unauthorized,
      forbidden: @forbidden,
      not_found: {"No such project or change request", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      conflict:
        {"`not_open`, `stale_head`, `not_mergeable`, `slot_taken` (with `holder` when a " <>
           "lease holds the slot, or `next_change_request` when a merge line does) or " <>
           "`stale_queue_entry`", "application/json", CodedConflictResponse},
      request_entity_too_large: {"Body exceeds 64 KiB", "application/json", ErrorResponse},
      unsupported_media_type:
        {"Not `application/json`, or a `Content-Encoding` other than `identity`",
         "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid `head`, `base` or `queue_entry`, project slug or number", "application/json",
         ValidationErrorResponse}
    ]
  )

  @doc "Acquires the merge slot for a change request."
  def acquire(conn, _params) do
    %{change_request: change_request, current_api_key: api_key} = conn.assigns

    with {:ok, status, lease} <-
           MergeLeases.acquire(change_request, api_key, conn.private.json_body) do
      conn
      |> put_status(if(status == :created, do: :created, else: :ok))
      |> render(:show, lease: lease, number: change_request.number)
    end
  end

  operation(:heartbeat,
    summary: "Extend a merge lease",
    description:
      "Sets `expires_at` of an active, unexpired lease to now plus its TTL. There is no " <>
        "overall cap on how long heartbeats keep a lease. When the change request's verdict " <>
        "is `needs_review`, the heartbeat instead releases the lease " <>
        "(`release_reason: \"needs_review\"`) and responds `409` `needs_review`: get the " <>
        "review items answered, then acquire again. Treat any heartbeat `409` as a lost lease.",
    parameters: ApiParams.project() ++ @lease_param,
    responses: [
      ok: {"Extended", "application/json", MergeLeaseResponse},
      unauthorized: @unauthorized,
      forbidden: @forbidden,
      not_found: {"No such project", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      conflict:
        {"`lease_not_active`: unknown, released or expired lease; `needs_review`: the " <>
           "verdict needs review and the lease was released", "application/json",
         CodedConflictResponse},
      unprocessable_entity: {"Invalid project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Extends a merge lease."
  def heartbeat(conn, %{"lease_id" => lease_id}) do
    %{project: project, current_api_key: api_key} = conn.assigns

    with {:ok, lease} <- MergeLeases.heartbeat(project, api_key, lease_id) do
      render(conn, :show, lease: lease, number: lease_number(lease))
    end
  end

  operation(:release,
    summary: "Release a merge lease",
    description:
      "Releases an active, unexpired lease (`release_reason: \"released\"`) and frees the " <>
        "slot; the change request keeps its state.",
    parameters: ApiParams.project() ++ @lease_param,
    responses: [
      no_content: "Released",
      unauthorized: @unauthorized,
      forbidden: @forbidden,
      not_found: {"No such project", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      conflict: @not_active,
      unprocessable_entity: {"Invalid project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Releases a merge lease."
  def release(conn, %{"lease_id" => lease_id}) do
    %{project: project, current_api_key: api_key} = conn.assigns

    with :ok <- MergeLeases.release(project, api_key, lease_id) do
      send_resp(conn, :no_content, "")
    end
  end

  operation(:resolution,
    summary: "Report a merge conflict resolution",
    description: """
    Stores the conflict resolution the client made inside its merge commit
    as the change request's resolution at the lease's `head` and `base`,
    replacing any earlier one. `commit` is the merged commit, `paths` every
    path where it differs from the automatic merge, and `patch_id` the
    `git patch-id --stable` of that difference limited to `paths` (or
    null). The lease must be active and unexpired (else `lease_not_active`)
    and its head the change request's head (else `stale_head` with the
    current `head`). A report equal to the stored one changes nothing and
    returns it with its `reported_at`.

    While the resolution applies, resolved paths that match a review-gated
    `paths` glob, or that map to a feature a counted verification run
    drove, add `merge_conflict_resolved` reasons (and review items), each
    required workflow must pass on `commit`
    (`merge_result_workflow_missing`, `merge_result_workflow_failed`), and
    only merge-result verification runs on `commit` count. The resolution
    keeps applying after the lease ends, until the change request gets a
    new head, is retargeted or closed, or acquires a lease again; report
    again under each new lease.
    """,
    parameters: ApiParams.project() ++ @lease_param,
    request_body:
      {"Commit, paths and patch ID", "application/json", MergeResolutionRequest, required: true},
    responses: [
      ok: {"Stored, or equal to the stored one", "application/json", MergeResolutionResponse},
      bad_request: {"Malformed JSON or unreadable body", "application/json", ErrorResponse},
      unauthorized: @unauthorized,
      forbidden: @forbidden,
      not_found: {"No such project", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      conflict:
        {"`lease_not_active`, or `stale_head` with the current `head`", "application/json",
         CodedConflictResponse},
      request_entity_too_large: {"Body too large", "application/json", ErrorResponse},
      unsupported_media_type:
        {"Not `application/json`, or a `Content-Encoding` other than `identity`",
         "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid `commit`, `paths` or `patch_id`, another key, or an invalid project slug",
         "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Reports a merge conflict resolution under a lease."
  def resolution(conn, %{"lease_id" => lease_id}) do
    %{project: project, current_api_key: api_key} = conn.assigns

    with {:ok, resolution, number} <-
           MergeLeases.report_resolution(project, api_key, lease_id, conn.private.json_body) do
      render(conn, :resolution, resolution: resolution, number: number)
    end
  end

  defp lease_number(lease), do: MergeLeases.number(lease)
end
