defmodule GoodFlowsWeb.Api.V1.CodeReviewController do
  @moduledoc """
  The code reviews of a change request, under
  `/api/v1/projects/:project/change-requests/:number/code-reviews`.

  Posting is on the project write pipeline (`sk_` keys). The reads are on
  the project read pipeline (`sk_` and `pk_` keys), and public keys get the
  outline only (`GoodFlowsWeb.Api.V1.CodeReviewJSON`). The body is read and
  checked in every state of the change request, because a merged or closed
  one still answers a retry. See `GoodFlows.CodeReviews` for the rules.
  """
  use GoodFlowsWeb, :controller
  use OpenApiSpex.ControllerSpecs

  alias GoodFlows.Accounts.ApiKey
  alias GoodFlows.CodeReviews
  alias GoodFlows.Review
  alias GoodFlowsWeb.ApiParams
  alias GoodFlowsWeb.Plugs.{JsonBody, LoadChangeRequest}

  alias GoodFlowsWeb.Schemas.{
    CodeReviewConflictResponse,
    CodeReviewListResponse,
    CodeReviewRequest,
    CodeReviewResponse,
    ErrorResponse,
    ValidationErrorResponse
  }

  plug LoadChangeRequest

  plug JsonBody,
       [limit: :code_review_max_body_bytes, default: 2_097_152] when action in [:create]

  action_fallback GoodFlowsWeb.FallbackController

  tags(["Code reviews"])

  @number_param [
    number: [in: :path, type: :integer, description: "Change request number", required: true]
  ]

  @read_errors [
    unauthorized: {"Missing, expired or revoked API key", "application/json", ErrorResponse},
    forbidden: {"Cache keys", "application/json", ErrorResponse},
    not_found: {"No such project or change request", "application/json", ErrorResponse},
    not_acceptable: {"`Accept` does not allow JSON", "application/json", ErrorResponse},
    unprocessable_entity:
      {"Invalid project slug or number", "application/json", ValidationErrorResponse}
  ]

  operation(:create,
    summary: "Post a code review",
    description: """
    Stores one `code-review/1` document on the change request (`201`). The
    reviewed `commit` need not be the head or a commit the change request
    knows, and the outcome is not checked against the findings. A stored
    review never changes. A new one that is not `dirty` counts for the
    verdict, which is recomputed before the response, as the policy's
    `code_review` section says; by default it changes nothing there.

    Checked in order: the body (`413`, `422`), the `review_id`, the state,
    the limit. A `review_id` the change request already has answers `200`
    with the stored review when the document is the same JSON value, also
    after merge or close and at the limit, and `409` `review_id_conflict`
    when it is not. A new review of a merged or closed change request is
    `409` `change_request_not_active`, and one past 100 is `409`
    `code_review_limit`.

    Strict JSON, 2 MiB. The server does not look for secrets in a review and
    cannot remove one, so revoke a secret that was sent.
    """,
    parameters: ApiParams.project() ++ @number_param,
    request_body:
      {"code-review/1 document", "application/json", CodeReviewRequest, required: true},
    responses:
      Keyword.merge(@read_errors,
        created: {"Stored", "application/json", CodeReviewResponse},
        ok: {"Already stored", "application/json", CodeReviewResponse},
        bad_request: {"Malformed JSON or unreadable body", "application/json", ErrorResponse},
        forbidden: {"Public or cache keys", "application/json", ErrorResponse},
        request_timeout: {"Body was not received in time", "application/json", ErrorResponse},
        conflict: {"Nothing was stored", "application/json", CodeReviewConflictResponse},
        request_entity_too_large: {"Body exceeds 2 MiB", "application/json", ErrorResponse},
        unsupported_media_type:
          {"Not `application/json`, or a `Content-Encoding` other than `identity`",
           "application/json", ErrorResponse},
        unprocessable_entity:
          {"Invalid document, project slug or number", "application/json",
           ValidationErrorResponse}
      )
  )

  @doc "Stores a code review."
  def create(conn, _params) do
    %{change_request: change_request, current_account_user: member, current_api_key: api_key} =
      conn.assigns

    actor = Review.cli_actor(member, api_key)

    with {:ok, status, review} <-
           CodeReviews.post(change_request, actor, conn.private.json_body) do
      conn
      |> put_status(if(status == :created, do: :created, else: :ok))
      |> render(:show, review: review, redact?: false)
    end
  end

  operation(:index,
    summary: "List a change request's code reviews",
    description:
      "Every review, newest stored first, without findings and reports, in one response. " <>
        "Works in every state. Public keys see `reviewer` and `posted_by` as null.",
    parameters: ApiParams.project() ++ @number_param,
    responses: [ok: {"The reviews", "application/json", CodeReviewListResponse}] ++ @read_errors
  )

  @doc "Lists the change request's code reviews."
  def index(conn, _params) do
    reviews = CodeReviews.list(conn.assigns.change_request)
    render(conn, :index, reviews: reviews, redact?: redact?(conn))
  end

  operation(:show,
    summary: "Show a code review",
    description:
      "One review with its `findings` and `report` as sent. Public keys see `reviewer`, " <>
        "`posted_by`, `findings` and `report` as null.",
    parameters:
      ApiParams.project() ++
        @number_param ++
        [
          review_id: [
            in: :path,
            type: :string,
            description: "Lowercase canonical UUID. Any other spelling is `404`.",
            required: true
          ]
        ],
    responses:
      [ok: {"The review", "application/json", CodeReviewResponse}] ++
        Keyword.merge(@read_errors,
          not_found:
            {"No such project, change request or review", "application/json", ErrorResponse}
        )
  )

  @doc "Shows one code review."
  def show(conn, %{"review_id" => review_id}) do
    case CodeReviews.get(conn.assigns.change_request, review_id) do
      {:ok, review} ->
        render(conn, :show, review: review, redact?: redact?(conn))

      {:error, :not_found} ->
        {:error,
         {:not_found,
          "The change request has no code review with this review_id; list its reviews with " <>
            "GET /api/v1/projects/:project/change-requests/:number/code-reviews"}}
    end
  end

  defp redact?(conn), do: not ApiKey.can_write?(conn.assigns.current_api_key)
end
