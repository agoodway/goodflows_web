defmodule GoodFlowsWeb.Api.V1.CiHealthController do
  @moduledoc """
  The CI health of one workflow at `/api/v1/projects/:project/ci-health`, for
  private keys only (the `:ci_health_read` pipeline). See `GoodFlows.CiHealth`.
  """
  use GoodFlowsWeb, :controller
  use OpenApiSpex.ControllerSpecs

  alias GoodFlows.CiHealth
  alias GoodFlowsWeb.ApiParams

  alias GoodFlowsWeb.Schemas.{
    CiHealthResponse,
    ErrorResponse,
    ValidationErrorResponse,
    WorkflowRunParts
  }

  alias OpenApiSpex.Schema

  action_fallback GoodFlowsWeb.FallbackController

  tags(["Workflow runs"])

  @document_props WorkflowRunParts.document().properties
  @max_runs CiHealth.max_runs()
  @days CiHealth.days()
  @limits CiHealth.limits()

  operation(:show,
    summary: "Read the CI health of a workflow",
    description: """
    Finds the slow tests, flaky tests and job durations of one workflow over
    its recent runs, and compares them with the window before.

    `current` is the last `days` days and `previous` the same length of time
    right before it, by `started_at`. Runs whose `execution.scope` is `full`
    count, whatever their outcome and including runs another workflow called:
    in each window the #{@max_runs} newest that match, across all environments.
    `capped` says whether that left any out. A median over few `runs` is weak
    evidence.

    Every list belongs to one environment. A test is one `job`, `group`,
    `path`, `name` and `parameter_id`, whichever partition ran it.

    - `slow_tests` has the median duration, in microseconds, of the last
      execution in each report, when it passed.
    - `flaky_tests` has the tests that failed in one run and passed in another
      on the same commit (`mixed_commits`), or passed after a failed attempt in
      the same report (`retried_runs`). A test failed in a run when any of the
      run's reports for the job ends in a failure of it. Runs with uncommitted
      changes or without a commit count for retries only. `last_run_id` is the
      run to read next, with
      `GET /api/v1/projects/{project}/workflow-runs/{run_id}/tests`.
    - `jobs` has the median duration, in milliseconds, of every job. In each
      run it is the longest partition, and counts only when every partition is
      there, executed and passed.

    Unknown query parameters are ignored. Private keys only: test names and
    file paths describe private code. When the rows of all lists together take
    more than 4 MiB as JSON, the answer is `422` on `limit`: send a lower
    `limit`, name one environment or ask for fewer days. Ordinary answers stay
    far below that. A read that is not done after 15 seconds
    is `503`; ask for fewer days, one environment or one branch. At most 2
    reads run at once on a server node, and 1 for one account; one more is
    refused with a `503` without waiting.
    """,
    parameters:
      ApiParams.project() ++
        [
          workflow: [
            in: :query,
            schema: @document_props["workflow"],
            description: "Exact workflow name. Missing, or breaking the name rule, is `422`.",
            required: true
          ],
          environment: [
            in: :query,
            schema: @document_props["environment"],
            description: "Exact environment. The default is every environment.",
            required: false
          ],
          branch: [
            in: :query,
            schema: @document_props["source"].properties["branch"],
            description: "Exact `source.branch`. The default is every branch.",
            required: false
          ],
          days: [
            in: :query,
            schema: %Schema{
              type: :integer,
              minimum: 1,
              maximum: elem(@days, 1),
              default: elem(@days, 0)
            },
            description: "Length of each window, from 1 to 30 days. The default is 7.",
            required: false
          ],
          limit: [
            in: :query,
            schema: %Schema{
              type: :integer,
              minimum: 1,
              maximum: elem(@limits, 1),
              default: elem(@limits, 0)
            },
            description:
              "Most `slow_tests` and most `flaky_tests` per environment, from 1 to 100. The " <>
                "default is 20. `jobs` is never cut.",
            required: false
          ]
        ],
    responses: [
      ok: {"The CI health", "application/json", CiHealthResponse},
      unauthorized: {"Missing, expired or revoked API key", "application/json", ErrorResponse},
      forbidden: {"Public or cache keys", "application/json", ErrorResponse},
      not_found: {"No such project in this account", "application/json", ErrorResponse},
      not_acceptable: {"`Accept` does not allow JSON", "application/json", ErrorResponse},
      unprocessable_entity:
        {"Missing `workflow`, an invalid parameter or project slug, or an answer of more than " <>
           "4 MiB, which is on `limit`", "application/json", ValidationErrorResponse},
      service_unavailable:
        {"Too many reads are running, the read took over 15 seconds or the database could " <>
           "not answer; retry after `Retry-After`", "application/json", ErrorResponse}
    ]
  )

  @doc "Reads the CI health of one workflow."
  def show(conn, params) do
    %{current_account: account, project: project} = conn.assigns

    with {:ok, health} <- CiHealth.read(account, project, params),
         do: render(conn, :show, health: health)
  end
end
