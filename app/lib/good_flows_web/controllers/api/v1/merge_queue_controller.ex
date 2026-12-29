defmodule GoodFlowsWeb.Api.V1.MergeQueueController do
  @moduledoc """
  Merge lines under `/api/v1/projects/:project`: join
  (`POST …/change-requests/:number/merge-queue`), read
  (`GET …/change-requests/:number/merge-queue`) and leave
  (`DELETE …/change-requests/:number/merge-queue`) a change request's
  line, and list the project's lines (`GET …/merge-queue`).

  Every route is on the project write pipeline, like the lease routes:
  `sk_` keys of the account only (`pk_` and `ck_` keys are `403`). See
  `GoodFlows.MergeQueue` for the rules.
  """
  use GoodFlowsWeb, :controller
  use OpenApiSpex.ControllerSpecs

  alias GoodFlows.MergeQueue
  alias GoodFlowsWeb.ApiParams
  alias GoodFlowsWeb.Plugs.{JsonBody, LoadChangeRequest}

  alias GoodFlowsWeb.Schemas.{
    CodedConflictResponse,
    ErrorResponse,
    MergeQueueEntryResponse,
    MergeQueueJoinRequest,
    MergeQueueListResponse,
    ValidationErrorResponse
  }

  plug LoadChangeRequest when action in [:join, :show, :leave]

  plug JsonBody,
       [limit: :change_request_max_body_bytes, default: 65_536] when action in [:join]

  action_fallback GoodFlowsWeb.FallbackController

  tags(["Merge queue"])

  @number_param [
    number: [in: :path, type: :integer, description: "Change request number", required: true]
  ]

  # The responses every merge queue operation shares.
  @key_errors [
    unauthorized: {"Missing, expired or revoked API key", "application/json", ErrorResponse},
    forbidden: {"Public or cache keys", "application/json", ErrorResponse},
    not_acceptable: {"`Accept` does not allow JSON", "application/json", ErrorResponse}
  ]

  @not_found {"No such project or change request", "application/json", ErrorResponse}
  @invalid_path {"Invalid project slug or number", "application/json", ValidationErrorResponse}

  operation(:join,
    summary: "Join the merge line",
    description: """
    Puts the change request in the line for the merge slot of its
    `target_branch`, in arrival order, bound to `head`. It must be `open`
    (else `not_open`), at its last reported head (else `stale_head`), on
    `target_branch` (else `target_changed`), not
    the lease holder (else `already_leased`) and eligible to acquire (else
    `not_mergeable` with the verdict `state`), judged like an acquire:
    a retained conflict resolution does not count against it and stays.
    A lease held by another change request does not stop it joining.

    The first entry becomes `ready` when the slot is free, at once when it
    joins first: only it may then acquire, until `claim_by`, five minutes
    later. Joining again returns the same entry with its place and
    deadline (`200`); joining after a turn expired starts at the back. The
    entry leaves the line when the change request leaves, closes, merges,
    moves to draft, gets a new head, is retargeted, loses eligibility or
    misses its turn, and when it acquires the lease. Waiting needs no
    heartbeat.
    """,
    parameters: ApiParams.project() ++ @number_param,
    request_body:
      {"Head and target branch", "application/json", MergeQueueJoinRequest, required: true},
    responses:
      [
        created: {"Joined", "application/json", MergeQueueEntryResponse},
        ok: {"Already in line", "application/json", MergeQueueEntryResponse},
        bad_request: {"Malformed JSON or unreadable body", "application/json", ErrorResponse},
        not_found: @not_found,
        conflict:
          {"`not_open`, `stale_head`, `target_changed`, `already_leased` or `not_mergeable`",
           "application/json", CodedConflictResponse},
        request_entity_too_large: {"Body exceeds 64 KiB", "application/json", ErrorResponse},
        unsupported_media_type:
          {"Not `application/json`, or a `Content-Encoding` other than `identity`",
           "application/json", ErrorResponse},
        unprocessable_entity:
          {"Invalid `head` or `target_branch`, another key, or an invalid project slug or number",
           "application/json", ValidationErrorResponse}
      ] ++ @key_errors
  )

  @doc "Joins the change request's merge line."
  def join(conn, _params) do
    with {:ok, status, entry} <-
           MergeQueue.join(
             conn.assigns.change_request,
             conn.assigns.current_api_key,
             conn.private.json_body
           ) do
      conn
      |> put_status(if(status == :created, do: :created, else: :ok))
      |> render(:show, entry: entry)
    end
  end

  operation(:show,
    summary: "Read a change request's merge queue entry",
    description:
      "The change request's entry with its `position` and `state`, or `data: null` when it " <>
        "is not in line. A turn whose `claim_by` has passed is null at once.",
    parameters: ApiParams.project() ++ @number_param,
    responses:
      [
        ok: {"The entry, or null", "application/json", MergeQueueEntryResponse},
        not_found: @not_found,
        unprocessable_entity: @invalid_path
      ] ++ @key_errors
  )

  @doc "Reads the change request's merge queue entry."
  def show(conn, _params),
    do: render(conn, :show, entry: MergeQueue.status(conn.assigns.change_request))

  operation(:leave,
    summary: "Leave the merge line",
    description:
      "Removes the change request's entry and answers `data: null`, also when it has none. " <>
        "A lease the change request holds stays.",
    parameters: ApiParams.project() ++ @number_param,
    responses:
      [
        ok: {"Not in line", "application/json", MergeQueueEntryResponse},
        not_found: @not_found,
        unprocessable_entity: @invalid_path
      ] ++ @key_errors
  )

  @doc "Leaves the change request's merge line."
  def leave(conn, _params) do
    :ok = MergeQueue.leave(conn.assigns.change_request, conn.assigns.current_api_key)
    render(conn, :show, entry: nil)
  end

  operation(:index,
    summary: "List the merge lines",
    description:
      "Every change request waiting for a merge slot of the project, by `target_branch` and " <>
        "in arrival order within each, with one-based positions. Lease holders are not " <>
        "listed.",
    parameters: ApiParams.project(),
    responses:
      [
        ok: {"Entries", "application/json", MergeQueueListResponse},
        not_found: {"No such project", "application/json", ErrorResponse},
        unprocessable_entity:
          {"Invalid project slug", "application/json", ValidationErrorResponse}
      ] ++ @key_errors
  )

  @doc "Lists the project's merge lines."
  def index(conn, _params),
    do: render(conn, :index, entries: MergeQueue.list(conn.assigns.project))
end
