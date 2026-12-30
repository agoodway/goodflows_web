defmodule GoodFlowsWeb.Api.V1.QuestionController do
  @moduledoc """
  The questions a builder holds on a change request and their answers,
  under `/api/v1/projects/:project/change-requests/:number/questions`.

  Every route is on the project write pipeline, like the review routes:
  `sk_` keys of the account only. A write to a change request that is not
  `draft` or `open` is `409` before its body is read. See
  `GoodFlows.OrchestratorDecisions` for the other rules.
  """
  use GoodFlowsWeb, :controller
  use OpenApiSpex.ControllerSpecs

  import GoodFlowsWeb.Api.V1.OrchestratorDecisionOperations

  alias GoodFlows.OrchestratorDecisions
  alias GoodFlows.Review
  alias GoodFlowsWeb.ApiParams
  alias GoodFlowsWeb.Plugs.{JsonBody, LoadChangeRequest}

  alias GoodFlowsWeb.Schemas.{
    DecisionConflictResponse,
    DecisionForbiddenResponse,
    ErrorResponse,
    QuestionAnswerRequest,
    QuestionListResponse,
    QuestionRequest,
    QuestionResponse
  }

  plug LoadChangeRequest
  plug :require_active when action in [:create, :answer]

  plug JsonBody,
       [limit: :change_request_max_body_bytes, default: 65_536]
       when action in [:create, :answer]

  action_fallback GoodFlowsWeb.FallbackController

  tags(["Orchestrator decisions"])

  @number_param [
    number: [in: :path, type: :integer, description: "Change request number", required: true]
  ]

  operation(:index,
    summary: "List a builder's questions",
    description:
      "Every question of the change request, oldest first, each with its `answer` or null. " <>
        "Works in every state of the change request.",
    parameters: ApiParams.project() ++ @number_param,
    responses: [ok: {"The questions", "application/json", QuestionListResponse}] ++ read_errors()
  )

  @doc "Lists the change request's questions."
  def index(conn, _params) do
    render(conn, :index, questions: OrchestratorDecisions.questions(conn.assigns.change_request))
  end

  operation(:create,
    summary: "Ask a question",
    description: """
    Stores a question the builder holds (`201`), with its `recommendation`
    and `risk`. Without a `risk` it is `risky`. Asking a question the change
    request already has, with the same `question` text, returns that one
    unchanged, with its answer if it has one (`200`). A change request holds
    at most 200 questions (`409` `too_many_questions`), and only a `draft`
    or `open` one takes any (`409`, before the body is read). Questions stay
    at a new head. Strict JSON, 64 KiB.
    """,
    parameters: ApiParams.project() ++ @number_param,
    request_body: {"Question", "application/json", QuestionRequest, required: true},
    responses:
      [
        created: {"Stored", "application/json", QuestionResponse},
        ok: {"Already asked", "application/json", QuestionResponse},
        conflict:
          {"`too_many_questions`, or, without an `error`, not `draft` or `open`",
           "application/json", DecisionConflictResponse}
      ] ++ write_errors()
  )

  @doc "Stores a question."
  def create(conn, _params) do
    with {:ok, status, question} <-
           OrchestratorDecisions.ask(
             conn.assigns.change_request,
             actor(conn),
             conn.private.json_body
           ),
         do: show(conn, status, question)
  end

  operation(:answer,
    summary: "Answer a question",
    description: """
    Stores the question's one answer (`201`) from any private key of the
    account. The same member sending the same `answer` and `note` again gets
    the stored one (`200`); any other answer to an answered question is `409`
    `already_answered`. When the key's member is the project's orchestrator,
    the review policy's `orchestrator.answer_questions` must allow an open
    question's `risk` (`403` `orchestrator_forbidden`). Checked in order: the
    change request is `draft` or `open` (`409`), the body (`422`), the
    question exists (`404`), it is open (`409`), the orchestrator's limit
    (`403`). Strict JSON, 64 KiB.
    """,
    parameters:
      ApiParams.project() ++
        @number_param ++
        [question_id: [in: :path, type: :string, description: "Question `id`", required: true]],
    request_body: {"Answer", "application/json", QuestionAnswerRequest, required: true},
    responses:
      [
        created: {"Stored", "application/json", QuestionResponse},
        ok: {"Already answered so", "application/json", QuestionResponse},
        conflict:
          {"`already_answered`, or, without an `error`, not `draft` or `open`",
           "application/json", DecisionConflictResponse}
      ] ++
        Keyword.merge(write_errors(),
          forbidden:
            {"`orchestrator_forbidden`, or, without an `error`, a public or cache key",
             "application/json", DecisionForbiddenResponse},
          not_found:
            {"No such project, change request or question", "application/json", ErrorResponse}
        )
  )

  @doc "Stores a question's answer."
  def answer(conn, %{"question_id" => question_id}) do
    with {:ok, status, question} <-
           OrchestratorDecisions.answer(
             conn.assigns.change_request,
             actor(conn),
             question_id,
             conn.private.json_body
           ),
         do: show(conn, status, question)
  end

  defp actor(conn),
    do: Review.cli_actor(conn.assigns.current_account_user, conn.assigns.current_api_key)

  defp show(conn, status, question) do
    conn
    |> put_status(if(status == :created, do: :created, else: :ok))
    |> render(:show, question: question)
  end
end
