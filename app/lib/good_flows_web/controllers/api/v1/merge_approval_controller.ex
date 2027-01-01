defmodule GoodFlowsWeb.Api.V1.MergeApprovalController do
  @moduledoc """
  The orchestrator's merge approval of a change request, at
  `/api/v1/projects/:project/change-requests/:number/merge-approval`.

  Both routes are on the project write pipeline, like the review routes:
  `sk_` keys of the account only. A write to a change request that is not
  `draft` or `open` is `409` before its body is read. See
  `GoodFlows.OrchestratorDecisions.approve_merge/3` for the other rules.
  """
  use GoodFlowsWeb, :controller
  use OpenApiSpex.ControllerSpecs

  import GoodFlowsWeb.Api.V1.OrchestratorDecisionOperations

  alias GoodFlows.OrchestratorDecisions
  alias GoodFlows.Review
  alias GoodFlowsWeb.ApiParams
  alias GoodFlowsWeb.Plugs.{JsonBody, LoadChangeRequest}

  alias GoodFlowsWeb.Schemas.{
    DecisionForbiddenResponse,
    ErrorResponse,
    MergeApprovalRequest,
    MergeApprovalResponse
  }

  plug LoadChangeRequest
  plug :require_active when action in [:create]

  plug JsonBody,
       [limit: :change_request_max_body_bytes, default: 65_536] when action in [:create]

  action_fallback GoodFlowsWeb.FallbackController

  tags(["Orchestrator decisions"])

  @number_param [
    number: [in: :path, type: :integer, description: "Change request number", required: true]
  ]

  operation(:show,
    summary: "Read the merge approval",
    description:
      "The orchestrator's stored approval, or `data: null` when there is none. Works in " <>
        "every state of the change request.",
    parameters: ApiParams.project() ++ @number_param,
    responses:
      [ok: {"The approval, or null", "application/json", MergeApprovalResponse}] ++ read_errors()
  )

  @doc "Reads the change request's merge approval."
  def show(conn, _params) do
    approval = OrchestratorDecisions.merge_approval(conn.assigns.change_request)
    render(conn, :show, approval: approval)
  end

  operation(:create,
    summary: "Approve the merge",
    description: """
    Records the orchestrator's yes to merging the change request (`201`),
    with an optional `note`; send `{}` for none. Only the member the review
    policy names in `orchestrator.user_id` may (`403` `not_orchestrator`).
    A change request has one approval: once stored it is returned as it is
    (`200`), and it stays at a new head, after a policy change, and when the
    change request closes and reopens. When it is another member's and no
    longer counts under the current policy, such as a former orchestrator's
    after a handoff, it stays theirs and the call is refused (`409`
    `merge_approval_lapsed`, whose `detail` names its author): a person's
    merge approval is needed. A new one needs the policy's
    `orchestrator.merge` to allow it (`403` `orchestrator_forbidden`):
    `two_way` allows only a change request whose linked change's approved
    version has `door` `two_way`. It does not change the verdict, and no
    lease or merge report needs it. Only a `draft` or `open` change request
    takes one (`409`, before the body is read). Strict JSON, 64 KiB.
    """,
    parameters: ApiParams.project() ++ @number_param,
    request_body: {"Approval", "application/json", MergeApprovalRequest, required: true},
    responses:
      [
        created: {"Recorded", "application/json", MergeApprovalResponse},
        ok: {"Already recorded", "application/json", MergeApprovalResponse},
        conflict:
          {"Not `draft` or `open`, or another member's approval that no longer counts",
           "application/json", ErrorResponse}
      ] ++
        Keyword.merge(write_errors(),
          forbidden:
            {"`not_orchestrator` or `orchestrator_forbidden`, or, without an `error`, a " <>
               "public or cache key", "application/json", DecisionForbiddenResponse}
        )
  )

  @doc "Records the orchestrator's merge approval."
  def create(conn, _params) do
    actor = Review.cli_actor(conn.assigns.current_account_user, conn.assigns.current_api_key)

    with {:ok, status, approval} <-
           OrchestratorDecisions.approve_merge(
             conn.assigns.change_request,
             actor,
             conn.private.json_body
           ) do
      conn
      |> put_status(if(status == :created, do: :created, else: :ok))
      |> render(:show, approval: approval)
    end
  end
end
