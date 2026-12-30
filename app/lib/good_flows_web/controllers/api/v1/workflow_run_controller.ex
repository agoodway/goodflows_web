defmodule GoodFlowsWeb.Api.V1.WorkflowRunController do
  @moduledoc """
  Stores and reads workflow runs under
  `/api/v1/projects/:project/workflow-runs`.

  `POST` is on the project write pipeline (`:api`, `:api_authenticated`,
  `:api_write`, `:load_project`) so a public key is `403` and a missing
  key is `401` before `GoodFlowsWeb.Plugs.WorkflowRunBody` reads the body.
  `GET` is on the project read pipeline (`:api`, `:api_authenticated`,
  `:load_project`): any valid key of the account can list and show. The
  tests of a run have a pipeline of their own (`:run_tests_read`), which
  takes private keys only.
  `LoadProject` resolves the slug before the body plug, so an invalid slug
  is `422` and an unknown slug is `404` without reading the body.

  The create action passes only the decoded body from `conn.private` to
  `GoodFlows.WorkflowRuns.ingest/4`, never `conn.params`.
  """
  use GoodFlowsWeb, :controller
  use OpenApiSpex.ControllerSpecs

  alias GoodFlows.Accounts.ApiKey
  alias GoodFlows.TestReports.RunTests
  alias GoodFlows.WorkflowRuns
  alias GoodFlowsWeb.ApiParams
  alias GoodFlowsWeb.Plugs.WorkflowRunBody
  alias GoodFlowsWeb.Schemas.WorkflowRunParts

  alias GoodFlowsWeb.Schemas.{
    ConflictResponse,
    ErrorResponse,
    RunTestListResponse,
    ValidationErrorResponse,
    WorkflowRunAcknowledgement,
    WorkflowRunListResponse,
    WorkflowRunRequest,
    WorkflowRunResponse
  }

  alias OpenApiSpex.Schema

  plug WorkflowRunBody when action in [:create]

  action_fallback GoodFlowsWeb.FallbackController

  tags(["Workflow runs"])

  @document_props WorkflowRunParts.document().properties

  @list_parameters ApiParams.project() ++
                     [
                       limit: [
                         in: :query,
                         schema: %Schema{type: :integer, minimum: 1, maximum: 200, default: 50},
                         description: "Page size from 1 to 200. The default is 50.",
                         required: false
                       ],
                       cursor: [
                         in: :query,
                         type: :string,
                         description:
                           "The `next_cursor` of the previous page. Any other value is `422`.",
                         required: false
                       ],
                       workflow: [
                         in: :query,
                         schema: @document_props["workflow"],
                         description:
                           "Exact workflow name. A value that breaks the name rule is `422`.",
                         required: false
                       ],
                       environment: [
                         in: :query,
                         schema: @document_props["environment"],
                         description:
                           "Exact environment name. A value that breaks the name rule is `422`.",
                         required: false
                       ],
                       outcome: [
                         in: :query,
                         schema: @document_props["outcome"],
                         description: "Exact outcome: `passed`, `failed` or `cancelled`.",
                         required: false
                       ],
                       commit: [
                         in: :query,
                         schema: @document_props["source"].properties["commit"],
                         description:
                           "Exact `source.commit` (40 or 64 lowercase hex characters). " <>
                             "Any other value is `422`.",
                         required: false
                       ],
                       branch: [
                         in: :query,
                         schema: @document_props["source"].properties["branch"],
                         description:
                           "Exact `source.branch` (1 to 256 bytes, no control characters). " <>
                             "Runs without a branch never match. Any other value is `422`.",
                         required: false
                       ],
                       event: [
                         in: :query,
                         schema: @document_props["ci"].properties["event"],
                         description:
                           "Exact `ci.event`, such as `push`. Runs without `ci.event` never " <>
                             "match. A value that breaks the name rule is `422`.",
                         required: false
                       ],
                       graph_sha256: [
                         in: :query,
                         schema: @document_props["graph_sha256"],
                         description:
                           "Exact graph hash (64 lowercase hex characters). Any other value is `422`.",
                         required: false
                       ],
                       ticket: [
                         in: :query,
                         schema: @document_props["links"].properties["tickets"].items,
                         description:
                           "A ticket in `links.tickets`, matched ignoring ASCII case. Runs " <>
                             "without tickets never match. A value that breaks the ticket rule " <>
                             "(1 to 64 bytes of printable ASCII other than `,`) is `422`.",
                         required: false
                       ],
                       scope: [
                         in: :query,
                         schema: %Schema{type: :string, enum: WorkflowRunParts.scope_filters()},
                         description:
                           "Exact `execution.scope` (`full`, `selected`, `retry` or " <>
                             "`diagnostic`), or `unreported` for runs that reported no " <>
                             "`execution` (legacy records). Any other value is `422`.",
                         required: false
                       ],
                       thread_url: [
                         in: :query,
                         schema: %Schema{type: :string},
                         description:
                           "A thread URL in `links.threads`. The scheme and host are " <>
                             "lowercased, an empty or 443 port is dropped and an empty path " <>
                             "becomes `/`; percent triplets are matched as written. The result " <>
                             "must be a valid thread URL (no query or fragment), or it is " <>
                             "`422`. Runs without threads never match. Any key may filter.",
                         required: false
                       ]
                     ]

  operation(:create,
    summary: "Store a workflow run",
    description: """
    Stores one `schema_version` 1 run-history document for the project in the
    URL, including the CLI upload envelope (`source.branch`, `ci` and
    `graph`) and `links` (thread URLs and tickets) when sent. Thread URLs
    must already be normalized and are never rewritten. The body has no
    `project` or `account_id`. The first upload is
    `201`. An exact retry (equal JSON ignoring object key order) is `200`
    with the same `id` and `duplicate: true`. Any other body under that
    `run_id` is `409` and does not reveal the stored id or document.
    Acknowledgements return only `id`, `run_id` and `duplicate`.

    On `503` the run may or may not be stored: retry the same body. There
    is no admission cap on this route.
    """,
    parameters: ApiParams.project(),
    request_body:
      {"Run-history document", "application/json", WorkflowRunRequest, required: true},
    responses: [
      created: {"Stored", "application/json", WorkflowRunAcknowledgement},
      ok: {"Exact retry of a stored run", "application/json", WorkflowRunAcknowledgement},
      bad_request: {"Malformed JSON or unreadable body", "application/json", ErrorResponse},
      request_timeout:
        {"The body was not received before the read deadline", "application/json", ErrorResponse},
      unauthorized: {"Missing, expired or revoked API key", "application/json", ErrorResponse},
      forbidden: {"Public keys cannot write", "application/json", ErrorResponse},
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      not_acceptable: {"`Accept` does not allow JSON", "application/json", ErrorResponse},
      conflict:
        {"A different run is stored under this run id", "application/json", ConflictResponse},
      request_entity_too_large: {"Body exceeds 4 MiB", "application/json", ErrorResponse},
      unsupported_media_type:
        {"Not `application/json`, or a `Content-Encoding` other than `identity`",
         "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid document, nesting deeper than 8 levels (on `body`) or invalid project slug",
         "application/json", ValidationErrorResponse},
      service_unavailable:
        {"Storage unavailable; retry the same body after `Retry-After`", "application/json",
         ErrorResponse}
    ]
  )

  @doc """
  Validates and stores the normalized document from `WorkflowRunBody`.
  """
  def create(conn, _params) do
    %{current_account: account, project: project, current_api_key: api_key} = conn.assigns
    document = conn.private.workflow_run_document

    case WorkflowRuns.ingest(account, project, api_key, document) do
      {:ok, ack} ->
        conn
        |> put_status(if(ack.duplicate, do: :ok, else: :created))
        |> render(:show, ack: ack)

      {:error, _reason} = error ->
        error
    end
  end

  operation(:index,
    summary: "List a project's workflow runs",
    description: """
    Newest `started_at` first, with ties broken by `run_id` descending.
    Pages use keyset pagination on that order. Pass `next_cursor` as
    `cursor`. A run stored after a page was read does not shift the next
    page. Unknown query parameters are ignored. Summaries do not include
    `results` or `links`. Any valid key of the account can list, and filter
    by `ticket` or `thread_url`.

    Each summary carries the run's enforcement fields: `scope`,
    `config_mode` and `root_run_id` from `execution`, and `requirements` as
    stored (job names and codes only), each null on a run that reported
    none, plus `eligibility` (`state` `eligible`, `failed`, `informational`
    or `ineligible`, with a `detail`), how the run stands as merge evidence
    before any policy floor. While the server's producer binding offers no
    strict authorization (see `strict_authorization` on the review policy),
    no root is `eligible`: each passing root is `ineligible` with
    `untrusted_producer`.
    """,
    parameters: @list_parameters,
    responses: [
      ok: {"One page of run summaries", "application/json", WorkflowRunListResponse},
      unauthorized: {"Missing, expired or revoked API key", "application/json", ErrorResponse},
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      not_acceptable: {"`Accept` does not allow JSON", "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid filter, limit, cursor or project slug", "application/json",
         ValidationErrorResponse}
    ]
  )

  @doc "Lists one page of the project's workflow runs."
  def index(conn, params) do
    filters =
      Map.take(
        params,
        ~w(limit cursor workflow environment outcome commit branch event graph_sha256 ticket thread_url scope)
      )

    %{current_account: account, project: project} = conn.assigns

    with {:ok, page} <- WorkflowRuns.list_runs(account, project, filters) do
      render(conn, :index, runs: page.runs, next_cursor: page.next_cursor)
    end
  end

  operation(:show,
    summary: "Show a workflow run",
    description: """
    Returns the stored document and the test reports in this account and
    project whose `workflow_run_id` equals the run, ordered by `job` then
    `report_id`, without report contents. `run_id` must be a lowercase
    canonical UUID. Any other spelling, including uppercase, is `404` and
    is not looked up.

    A public (`pk_`) key receives each result's `command` and `error`, and
    each `graph` job's and step's `command` and condition `text`, as null.
    It also receives `links.threads` as null when the run has threads; a
    `links` without threads gains no `threads` key, and `links.tickets` is
    as stored. A private key sees them as stored. The stored row does not
    change. `execution`, `requirements` and each result's `executed` are
    returned as stored to every key; they hold no command text.
    """,
    parameters:
      ApiParams.project() ++
        [
          run_id: [
            in: :path,
            type: :string,
            description:
              "Lowercase canonical UUID. Any other spelling, including uppercase, is `404`.",
            required: true
          ]
        ],
    responses: [
      ok: {"The stored run", "application/json", WorkflowRunResponse},
      unauthorized: {"Missing, expired or revoked API key", "application/json", ErrorResponse},
      not_found:
        {"No such project, or no run with that lowercase id", "application/json", ErrorResponse},
      not_acceptable: {"`Accept` does not allow JSON", "application/json", ErrorResponse},
      unprocessable_entity: {"Invalid project slug", "application/json", ValidationErrorResponse}
    ]
  )

  @doc "Shows one run. Public keys do not receive command text, errors or thread URLs."
  def show(conn, %{"run_id" => run_id}) do
    %{current_account: account, project: project, current_api_key: api_key} = conn.assigns

    with {:ok, result} <- WorkflowRuns.get_run(account, project, run_id) do
      render(conn, :show, Map.put(result, :redact?, not ApiKey.can_write?(api_key)))
    end
  end

  operation(:tests,
    summary: "List the tests of a workflow run",
    description: """
    The tests of every test report stored for the run, one row per `group`,
    `path`, `name` and `parameter_id` in each report. `sort=slowest` puts the
    longest first. A test that ran more than once in a report is its last
    attempt, with every attempt in `attempts`. A test that never finished is
    not listed.

    `reports` lists every report of the run, whatever the filters. A report
    whose `status` is `incomplete` was cut off, so tests may be missing from
    it. `counts` has the tests under each `outcome` that match `job` and
    `search`; a test that passed on retry counts as `passed` and `retried`.

    Pass `next_cursor` as `cursor`, with the same filters and `sort`, for the
    next page. A report stored in between neither repeats nor skips a test of
    the reports stored before it. A cursor sent with other filters goes on
    from its position under them. Unknown query parameters are ignored.

    Private keys only: test names and file paths describe private code. A
    read that is not done after 15 seconds is `503`. At most 3 reads run at
    once on a server node, and 2 for one account; one more is refused with
    the same `503` without waiting.
    """,
    parameters:
      ApiParams.project() ++
        [
          run_id: [
            in: :path,
            type: :string,
            description:
              "Lowercase canonical UUID. Any other spelling, including uppercase, is `404`.",
            required: true
          ],
          outcome: [
            in: :query,
            schema: %Schema{type: :string, enum: RunTests.outcomes(), default: "all"},
            description:
              "`failed` keeps tests whose last outcome is `failed` or `errored`; `retried` " <>
                "keeps those that passed after a failed or errored attempt.",
            required: false
          ],
          job: [
            in: :query,
            schema: @document_props["workflow"],
            description: "Exact job name. A value that breaks the name rule is `422`.",
            required: false
          ],
          search: [
            in: :query,
            schema: %Schema{type: :string, minLength: 1, maxLength: RunTests.max_search_bytes()},
            description:
              "Keeps tests whose group, path and name, joined with ` › `, contain it, " <>
                "ignoring case. 1 to #{RunTests.max_search_bytes()} bytes without U+0000, and " <>
                "not only whitespace.",
            required: false
          ],
          sort: [
            in: :query,
            schema: %Schema{type: :string, enum: RunTests.sorts(), default: "order"},
            description:
              "`order` is by `job`, then `report_id`, then the test's first finish in the " <>
                "report. `slowest` is by `duration_us`, longest first and nulls last, with " <>
                "ties in `order`.",
            required: false
          ],
          limit: [
            in: :query,
            schema: %Schema{type: :integer, minimum: 1, maximum: 200, default: 50},
            description: "Page size from 1 to 200. The default is 50.",
            required: false
          ],
          cursor: [
            in: :query,
            type: :string,
            description:
              "The `next_cursor` of the previous page. A value from another run or `sort`, " <>
                "or any other value, is `422`.",
            required: false
          ]
        ],
    responses: [
      ok: {"One page of tests", "application/json", RunTestListResponse},
      unauthorized: {"Missing, expired or revoked API key", "application/json", ErrorResponse},
      forbidden: {"Public or cache keys", "application/json", ErrorResponse},
      not_found:
        {"No such project, or no stored run with that lowercase id, even when test reports " <>
           "name it", "application/json", ErrorResponse},
      not_acceptable: {"`Accept` does not allow JSON", "application/json", ErrorResponse},
      unprocessable_entity:
        {"Invalid filter, sort, limit, cursor or project slug", "application/json",
         ValidationErrorResponse},
      service_unavailable:
        {"Too many reads are running, the read took over 15 seconds or the database could " <>
           "not answer; retry after `Retry-After`", "application/json", ErrorResponse}
    ]
  )

  @doc "Lists one page of the tests of a run's test reports."
  def tests(conn, %{"run_id" => run_id} = params) do
    %{current_account: account, project: project} = conn.assigns

    case RunTests.list(account, project, run_id, params) do
      {:ok, page} ->
        render(conn, :tests, page: page)

      {:error, :not_found} ->
        {:error,
         {:not_found,
          "The project stores no workflow run with this run_id; list its runs with GET " <>
            "/api/v1/projects/#{project.slug}/workflow-runs"}}

      {:error, _reason} = error ->
        error
    end
  end
end
