defmodule GoodFlowsWeb.Api.V1.ReviewController do
  @moduledoc """
  The review packet, answers and tasks of a change request under
  `/api/v1/projects/:project/change-requests/:number`.

  Every route is on the project write pipeline: `sk_` keys only (`pk_`
  and `ck_` keys are `403`). `GoodFlowsWeb.Plugs.LoadChangeRequest`
  resolves `:number` first. An answer or a re-apply to a change request
  that is not `draft` or `open` is `409` before its body is read
  (`GoodFlowsWeb.Plugs.JsonBody`), so a closed or merged change request is
  always `409`; see `GoodFlows.Review.answer/4` for the order of the other
  checks.
  """
  use GoodFlowsWeb, :controller
  use OpenApiSpex.ControllerSpecs

  alias GoodFlows.ChangeRequests
  alias GoodFlows.Review
  alias GoodFlowsWeb.ApiParams
  alias GoodFlowsWeb.Plugs.{JsonBody, LoadChangeRequest}

  alias GoodFlowsWeb.Schemas.{
    ErrorResponse,
    ReviewAnswerListResponse,
    ReviewAnswerRequest,
    ReviewAnswerResponse,
    ReviewPacketResponse,
    ReviewReapplyRequest,
    ReviewTaskListResponse,
    ReviewTaskResponse,
    StaleHeadResponse,
    ValidationErrorResponse
  }

  alias OpenApiSpex.Schema

  plug LoadChangeRequest
  plug :require_active when action in [:answer, :reapply]

  plug JsonBody,
       [limit: :change_request_max_body_bytes, default: 65_536]
       when action in [:answer, :reapply]

  action_fallback GoodFlowsWeb.FallbackController

  tags(["Review"])

  @number_param [
    number: [in: :path, type: :integer, description: "Change request number", required: true]
  ]

  @unauthorized {"Missing, expired or revoked API key", "application/json", ErrorResponse}
  @forbidden {"Public or cache keys", "application/json", ErrorResponse}
  @not_found {"No such project or change request", "application/json", ErrorResponse}
  @not_acceptable {"`Accept` does not allow JSON", "application/json", ErrorResponse}
  @invalid_path {"Invalid project slug or number", "application/json", ValidationErrorResponse}

  operation(:show,
    summary: "Read the review packet",
    description: """
    The items at the change request's current head that need a person: one
    per `needs_review` reason of the stored verdict (`open_items` split into
    `question` and `open_item` items), plus a `scenario_set_approval` item
    while the verdict has that reason for an uploaded intent set. A linked
    change approved as a `chore` gives no such reason. Every other `pending`
    and `blocked` reason is listed as context and is not answerable. Each
    item has its `data`, the `answers` it allows and its current `answer` at
    the head. Artifact URLs are presigned on each read for 15 minutes. Hunks
    come only from the claims' `decisions`.
    """,
    parameters: ApiParams.project() ++ @number_param,
    responses: [
      ok: {"The packet", "application/json", ReviewPacketResponse},
      unauthorized: @unauthorized,
      forbidden: @forbidden,
      not_found: @not_found,
      not_acceptable: @not_acceptable,
      unprocessable_entity: @invalid_path
    ]
  )

  @doc "Reads the review packet."
  def show(conn, _params) do
    render(conn, :packet, packet: Review.packet(conn.assigns.change_request))
  end

  operation(:answer,
    summary: "Answer a review packet item",
    description: """
    Stores an answer bound to `head` (`201`): `approve`, `reject`,
    `request_change` or `choose` (with an `option` of the question),
    as the item's `answers` allow. A later answer to the same item at the
    same head replaces the earlier one, whose `open` task becomes `stale`.
    `request_change` and `reject` create a task. `approve` and `reject` on
    a `scenario_set_approval` item record the same decision on the set
    digest as the approval and rejection calls and follow
    `scenarios.approver`; any private key answers other items. The policy's
    `orchestrator.answer_reviews` also limits the project's orchestrator:
    `none` allows no item, `ordinary` every item except `sensitive_path`,
    `one_way_door`, `question`, `code_review` and a `merge_conflict_resolved`
    whose subject names a policy glob, and `any` every item. A new head
    starts a full review: answers count only at the head they were given
    at. Checked in order: the change request is `draft` or `open` (`409`),
    the body (`422`), `head` is current (`409` with the current `head`),
    the item exists at the head (`404`), the answer suits it (`422`), the
    approver (`403`), the orchestrator's limit (`403`
    `orchestrator_forbidden`). Strict JSON, 64 KiB.
    """,
    parameters:
      ApiParams.project() ++
        @number_param ++
        [item_id: [in: :path, type: :string, description: "Item `id`", required: true]],
    request_body: {"Answer", "application/json", ReviewAnswerRequest, required: true},
    responses: [
      created: {"Stored", "application/json", ReviewAnswerResponse},
      bad_request: {"Malformed JSON or unreadable body", "application/json", ErrorResponse},
      unauthorized: @unauthorized,
      forbidden:
        {"Public or cache keys, refused by `scenarios.approver`, or `orchestrator_forbidden`",
         "application/json", ErrorResponse},
      not_found:
        {"No such project or change request, or no such item at the current head",
         "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      conflict:
        {"Not `draft` or `open`, or not the current head", "application/json", StaleHeadResponse},
      request_entity_too_large: {"Body exceeds 64 KiB", "application/json", ErrorResponse},
      unsupported_media_type:
        {"Not `application/json`, or a `Content-Encoding` other than `identity`",
         "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid body, answer or option, or invalid project slug or number", "application/json",
         ValidationErrorResponse}
    ]
  )

  @doc "Stores an answer."
  def answer(conn, %{"item_id" => item_id}) do
    %{change_request: change_request, current_api_key: api_key} = conn.assigns

    with {:ok, answer} <-
           Review.answer(
             change_request,
             Review.cli_actor(conn.assigns.current_account_user, api_key),
             item_id,
             conn.private.json_body
           ) do
      conn |> put_status(:created) |> render(:answer, answer: answer)
    end
  end

  operation(:reapply,
    summary: "Re-apply earlier answers",
    description: """
    Stores, for each of `item_ids` at `head`, a copy of the item's
    `earlier_answer` (its `answer`, `option` and `note`), made by this key and
    its membership with channel `cli`, all or nothing in one transaction, and
    recomputes the verdict once (`201`, the answers in `item_ids` order). Each
    stored answer has `reapplied_from`: the answer it copied, that answer's
    head, and the person and time of the original decision, followed back
    through `carried_from`. A re-applied answer then behaves as an answer
    given at the head. Checked in order: the change request is `draft` or
    `open` (`409` without `errors.head`), the body (`422`), `head` is current
    (`409` with the current `head`), then every id is an item at the head
    whose `earlier_answer.reapplicable` is true (`422` with an error on
    `item_ids[<index>]` naming its `not_reapplicable_reason`, or that it is not
    an item at the head), then the project's orchestrator may answer every
    item, as on the answer route (`403` `orchestrator_forbidden`). Strict
    JSON, 64 KiB.
    """,
    parameters: ApiParams.project() ++ @number_param,
    request_body: {"Items to re-apply", "application/json", ReviewReapplyRequest, required: true},
    responses: [
      created: {"Stored", "application/json", ReviewAnswerListResponse},
      bad_request: {"Malformed JSON or unreadable body", "application/json", ErrorResponse},
      unauthorized: @unauthorized,
      forbidden:
        {"Public or cache keys, or `orchestrator_forbidden`", "application/json", ErrorResponse},
      not_found: @not_found,
      not_acceptable: @not_acceptable,
      conflict:
        {"Not `draft` or `open`, or not the current head", "application/json", StaleHeadResponse},
      request_entity_too_large: {"Body exceeds 64 KiB", "application/json", ErrorResponse},
      unsupported_media_type:
        {"Not `application/json`, or a `Content-Encoding` other than `identity`",
         "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid body, an id that is not re-applicable at the head, or invalid project slug " <>
           "or number", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Re-applies earlier answers."
  def reapply(conn, _params) do
    %{change_request: change_request, current_api_key: api_key} = conn.assigns

    with {:ok, answers} <-
           Review.reapply(
             change_request,
             Review.cli_actor(conn.assigns.current_account_user, api_key),
             conn.private.json_body
           ) do
      conn |> put_status(:created) |> render(:answers, answers: answers)
    end
  end

  operation(:tasks,
    summary: "List review tasks",
    description:
      "Tasks oldest first. `state` filters (`open`, `stale` or `done`); without it, " <>
        "`open` and `stale` tasks.",
    parameters:
      ApiParams.project() ++
        @number_param ++
        [
          state: [
            in: :query,
            schema: %Schema{type: :string, enum: ~w(open stale done)},
            required: false
          ]
        ],
    responses: [
      ok: {"The tasks", "application/json", ReviewTaskListResponse},
      unauthorized: @unauthorized,
      forbidden: @forbidden,
      not_found: @not_found,
      not_acceptable: @not_acceptable,
      unprocessable_entity:
        {"Invalid state, project slug or number", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Lists tasks."
  def tasks(conn, params) do
    change_request = conn.assigns.change_request

    with {:ok, tasks} <- Review.list_tasks(change_request, Map.take(params, ["state"])) do
      render(conn, :tasks, tasks: tasks, number: change_request.number)
    end
  end

  operation(:done,
    summary: "Mark a review task done",
    description:
      "Sets an `open` or `stale` task to `done` with the membership and time. A `done` " <>
        "task is `200` unchanged. Takes no body.",
    parameters:
      ApiParams.project() ++
        @number_param ++
        [task_id: [in: :path, type: :string, description: "Task `id`", required: true]],
    responses: [
      ok: {"The task", "application/json", ReviewTaskResponse},
      unauthorized: @unauthorized,
      forbidden: @forbidden,
      not_found: {"No such project, change request or task", "application/json", ErrorResponse},
      not_acceptable: @not_acceptable,
      unprocessable_entity: @invalid_path
    ]
  )

  @doc "Marks a task done."
  def done(conn, %{"task_id" => task_id}) do
    change_request = conn.assigns.change_request

    with {:ok, task} <-
           Review.complete_task(
             change_request,
             Review.cli_actor(conn.assigns.current_account_user, conn.assigns.current_api_key),
             task_id
           ) do
      render(conn, :task, task: task, number: change_request.number)
    end
  end

  defp require_active(conn, _opts) do
    case ChangeRequests.require_active(conn.assigns.change_request) do
      :ok -> conn
      {:error, reason} -> conn |> GoodFlowsWeb.FallbackController.call({:error, reason}) |> halt()
    end
  end
end
