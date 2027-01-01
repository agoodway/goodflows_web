defmodule GoodFlows.CiHealth do
  @moduledoc """
  Compares the recent runs of one workflow: its slow tests, flaky tests and
  job durations, for the API and the MCP tool `get_ci_health`.

  The current window is the last `days` days and the previous window the same
  length of time right before it. In each, the 100 newest runs count whose
  `execution.scope` is `full` and that match the filters. Every list belongs
  to one environment, because durations from different machines do not compare.

  A test is one `job`, `group`, `path`, `name` and `parameter_id`, as in
  `GoodFlows.TestReports.RunTests`, whichever partition ran it.

  One SQL statement reads the runs and the summaries of their reports
  (`GoodFlows.TestReports.Summary`) from one snapshot and returns only the rows
  of the answer. It reads a report that has no summary itself, with the same
  result, and fails when it cannot. It runs through
  `GoodFlows.BoundedRead`, which cancels it after 15 seconds
  (`config :good_flows, :ci_health_timeout_ms` can shorten that). At most 2
  reads run at once on a node, and 1 for one account
  (`:ci_health_max_concurrent_reads` and
  `:ci_health_max_concurrent_reads_per_account`, read on every call).

  The rows of all lists together may take 4 MiB as JSON. The statement measures
  them before it builds the lists, so a larger answer never leaves Postgres and
  never reaches Postgres's own limit for one JSON value.
  """

  alias GoodFlows.Accounts.Account
  alias GoodFlows.BoundedRead
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.TestReports.Summary
  alias GoodFlows.WorkflowRuns.Validator

  @max_runs 100
  @default_days 7
  @max_days 30
  @default_limit 20
  @max_limit 100

  @max_reads 2
  @max_account_reads 1

  # An ordinary row takes about 500 bytes, so one environment at the highest
  # `limit` stays near 100 kB.
  @max_bytes 4 * 1_024 * 1_024

  # Enough to sort the tests of a report of some 20,000 in memory. Postgres's
  # default of 4 MB made the largest read slower.
  @work_mem "16MB"

  @types %{
    workflow: :string,
    environment: :string,
    branch: :string,
    days: :integer,
    limit: :integer
  }

  @params Enum.map(Map.keys(@types), &Atom.to_string/1)

  @typedoc """
  A window: the runs that started after `from`, up to and including `to`.
  `capped` is whether more runs matched than the `runs` that count.
  """
  @type window :: %{
          from: DateTime.t(),
          to: DateTime.t(),
          runs: non_neg_integer(),
          capped: boolean()
        }

  @typedoc "The answer. `environments` has string keys, ready to render."
  @type health :: %{current: window(), previous: window(), environments: [map()]}

  @doc "The most runs that count in one window."
  @spec max_runs() :: pos_integer()
  def max_runs, do: @max_runs

  @doc "The default and the highest `days`."
  @spec days() :: {pos_integer(), pos_integer()}
  def days, do: {@default_days, @max_days}

  @doc "The default and the highest `limit`."
  @spec limits() :: {pos_integer(), pos_integer()}
  def limits, do: {@default_limit, @max_limit}

  @doc "The most reads that run at once on a node, each on one `GoodFlows.Repo` connection."
  @spec max_concurrent_reads() :: pos_integer()
  def max_concurrent_reads,
    do: Application.get_env(:good_flows, :ci_health_max_concurrent_reads, @max_reads)

  @doc """
  The CI health of one workflow of `project`, for the windows that end `now`.

  Params (string keys, as from a query string): `"workflow"` (required),
  `"environment"`, `"branch"`, `"days"` and `"limit"`, which cuts the lists of
  tests but not the jobs. Unknown keys are ignored.

  Errors: `:not_found` when the project is not the account's, a changeset for
  a param that breaks its rule, `:ci_health_busy` when too many reads are
  running, `:ci_health_unavailable` when the database did not answer in time,
  and `:ci_health_too_large` when the lists take more than 4 MiB.
  """
  @spec read(Account.t(), Project.t(), map(), DateTime.t()) ::
          {:ok, health()}
          | {:error,
             :not_found
             | :ci_health_busy
             | :ci_health_unavailable
             | :ci_health_too_large
             | Ecto.Changeset.t()}
  def read(account, project, params, now \\ DateTime.utc_now())

  def read(%Account{id: account_id}, %Project{account_id: account_id} = project, params, now) do
    with {:ok, filters} <- cast(params) do
      # Runs start on a whole second.
      to = DateTime.truncate(now, :second)
      from = DateTime.add(to, -filters.days, :day)
      previous_from = DateTime.add(from, -filters.days, :day)

      case query(project, filters, previous_from, from, to) do
        {:ok, [true | _nothing_listed]} ->
          {:error, :ci_health_too_large}

        {:ok, [false, current, capped, previous, previous_capped, environments]} ->
          {:ok,
           %{
             current: %{from: from, to: to, runs: current, capped: capped},
             previous: %{from: previous_from, to: from, runs: previous, capped: previous_capped},
             environments: environments
           }}

        {:error, :full} ->
          {:error, :ci_health_busy}

        {:error, :unavailable} ->
          {:error, :ci_health_unavailable}
      end
    end
  end

  def read(%Account{}, %Project{}, _params, _now), do: {:error, :not_found}

  ## Params

  @name_rule "1 to 64 bytes, not only whitespace, without control characters"

  @messages %{
    workflow: "must be a workflow name: " <> @name_rule,
    environment: "must be an environment name: " <> @name_rule,
    branch: "must be a branch name: 1 to 256 bytes without control characters",
    days: "must be an integer from 1 to #{@max_days}",
    limit: "must be an integer from 1 to #{@max_limit}"
  }

  # `empty_values: []` keeps an empty or blank filter, which must be an error
  # and not an unfiltered answer.
  defp cast(params) do
    defaults = %{
      workflow: nil,
      environment: nil,
      branch: nil,
      days: @default_days,
      limit: @default_limit
    }

    {defaults, @types}
    |> Ecto.Changeset.cast(Map.take(params, @params), Map.keys(@types),
      empty_values: [],
      message: fn field, _meta -> @messages[field] end
    )
    |> Ecto.Changeset.validate_required(:workflow,
      message: "is required: send the name of the workflow to read"
    )
    |> validate(:workflow, &Validator.valid_name?/1)
    |> validate(:environment, &Validator.valid_name?/1)
    |> validate(:branch, &Validator.valid_branch?/1)
    |> validate(:days, &(&1 in 1..@max_days))
    |> validate(:limit, &(&1 in 1..@max_limit))
    |> Ecto.Changeset.apply_action(:read)
  end

  defp validate(changeset, field, valid?) do
    Ecto.Changeset.validate_change(changeset, field, fn ^field, value ->
      if valid?.(value), do: [], else: [{field, @messages[field]}]
    end)
  end

  ## Query

  # The `max + 1` newest runs of one window: the extra one tells whether the
  # cap left any out.
  window_sql = fn current, from, to ->
    """
    (SELECT id, run_id, environment, started_at, source_commit, source_dirty,
        #{current} AS current
      FROM workflow_runs
      WHERE account_id = $1 AND project_id = $2 AND workflow = $3 AND execution_scope = 'full'
        AND ($4::text IS NULL OR environment = $4)
        AND ($5::text IS NULL OR source_branch = $5)
        AND started_at > #{from} AND started_at <= #{to}
      ORDER BY started_at DESC, run_id DESC
      LIMIT $10::bigint + 1)
    """
  end

  # The median of an even number of values is the mean of the middle two,
  # rounded half up.
  median_sql = fn array ->
    """
    (SELECT floor(percentile_cont(0.5) WITHIN GROUP (ORDER BY value) + 0.5)::bigint
      FROM unnest(#{array}) AS value)
    """
  end

  distinct_sql = fn array -> "(SELECT count(DISTINCT value) FROM unnest(#{array}) AS value)" end

  identity_json = """
  'job', test->1, 'group', test->2->0, 'path', test->2->1, 'name', test->2->2,
  'parameter_id', test->2->3
  """

  # How it stays fast on 200 reports of 4,000 tests: each report's tests are
  # grouped on their own, `tests` then reads those rows once and hashes them,
  # and no later step goes back to them. So `tests` has everything the lists
  # need, in arrays with one entry per report. Two seconds are lost when
  # Postgres sorts the 800,000 rows there instead, which
  #
  #   - an ordered or DISTINCT aggregate in `tests` forces
  #   - it prefers when it expects as many tests as rows, which it does when
  #     they are grouped by several columns: hence the one key `test`
  #   - it prefers when it expects a single row, which it does for
  #     `->>'event' =` by itself: inside `coalesce` it expects half the records
  #
  # Compiling the statement took up to 3 seconds, hence `jit: "off"`.
  #
  # `test` is `[env, job, [group, path, name, parameter_id]]`, which `results`
  # builds as text around the key of the summary.
  #
  # `run` numbers the counted runs, the newest first, so the lowest number is
  # the newest. `place` is the number of a report, in the same order and with
  # a constant width, then the test's file and line in it: the lowest is that
  # of the newest run. An entry of `outcomes` is the run's number times 4,
  # plus 2 when the test passed on retry and 1 when it failed.
  #
  # `items` has the rows of every list. `lists` aggregates none of them when
  # they are too large together, because Postgres fails on a JSON array of
  # 256 MB.
  @sql """
  WITH matching AS (
    #{window_sql.("true", "$7", "$8")}
    UNION ALL
    #{window_sql.("false", "$6", "$7")}
  ),
  numbered AS (
    SELECT *,
      row_number() OVER (ORDER BY started_at DESC, run_id DESC) AS run,
      row_number() OVER (PARTITION BY current ORDER BY started_at DESC, run_id DESC) AS rank,
      dense_rank() OVER (ORDER BY environment COLLATE "C" NULLS LAST) AS env
    FROM matching
  ),
  counted AS MATERIALIZED (SELECT * FROM numbered WHERE rank <= $10),
  runs AS MATERIALIZED (
    SELECT *, CASE WHEN source_dirty IS NOT TRUE THEN source_commit END AS clean_commit
    FROM counted
    WHERE env IN (SELECT env FROM counted WHERE current)
  ),
  reports AS MATERIALIZED (
    SELECT runs.env, runs.run, runs.current, r.id, r.job,
      1000000 + row_number() OVER (ORDER BY runs.run, r.job COLLATE "C", r.report_id COLLATE "C")
        AS number
    FROM runs
    JOIN test_reports r
      ON r.account_id = $1 AND r.project_id = $2 AND r.workflow_run_id = runs.run_id
  ),
  results AS (
    SELECT reports.run, reports.current, result.outcome, result.duration_us,
      '[' || reports.env || ',' || to_jsonb(reports.job) || ',' || result.key || ']' AS test,
      result.outcome IN ('failed', 'errored') AS failed,
      result.outcome = 'passed' AND result.ever_failed AS retried,
      result.outcome = 'passed' AND result.duration_us IS NOT NULL AS timed,
      ARRAY[reports.number::text, result.file, result.line::text] AS place
    FROM reports
    CROSS JOIN LATERAL (
      SELECT summary.*
      FROM test_report_summaries s
      CROSS JOIN LATERAL unnest(s.keys, s.outcomes, s.ever_failed, s.durations_us, s.files,
        s.lines) AS summary(key, outcome, ever_failed, duration_us, file, line)
      WHERE s.report_id = reports.id
      UNION ALL
      SELECT summary.*
      FROM test_reports r
      CROSS JOIN LATERAL (#{Summary.tests_sql()}) AS summary
      WHERE r.id = reports.id
        AND NOT EXISTS (SELECT 1 FROM test_report_summaries s WHERE s.report_id = r.id)
    ) AS result
  ),
  tests AS MATERIALIZED (
    SELECT (test::jsonb->0)::int AS env, test::jsonb AS test,
      array_agg(duration_us) FILTER (WHERE current AND timed) AS durations,
      array_agg(run) FILTER (WHERE current AND timed) AS timed_runs,
      min(place COLLATE "C") FILTER (WHERE current AND timed) AS timed_place,
      array_agg(duration_us) FILTER (WHERE NOT current AND timed) AS previous_durations,
      array_agg(run) FILTER (WHERE NOT current AND timed) AS previous_runs,
      array_agg(run * 4 + retried::int * 2 + failed::int)
        FILTER (WHERE current AND outcome <> 'skipped') AS outcomes,
      min(run) FILTER (WHERE current AND (failed OR retried)) AS last_run,
      min(place COLLATE "C") FILTER (WHERE current AND (failed OR retried)) AS last_place
    FROM results
    GROUP BY results.test
  ),
  slow AS (
    SELECT *, row_number() OVER (PARTITION BY env ORDER BY median DESC, test) AS rank
    FROM (
      SELECT *, #{median_sql.("durations")} AS median FROM tests WHERE durations IS NOT NULL
    ) AS timed
  ),
  slow_items AS (
    SELECT env, rank, jsonb_build_object(
      #{identity_json}, 'file', timed_place[2], 'line', timed_place[3]::bigint,
      'median_duration_us', median,
      'runs', #{distinct_sql.("timed_runs")},
      'previous_median_duration_us', #{median_sql.("previous_durations")},
      'previous_runs', #{distinct_sql.("previous_runs")}
    ) AS item
    FROM slow
    WHERE rank <= $9
  ),
  flaky AS (
    SELECT tests.*, flakes.*, last.run_id AS last_run_id,
      row_number() OVER (
        PARTITION BY tests.env
        ORDER BY mixed_commits + retried_runs DESC, last.started_at DESC, test
      ) AS rank
    FROM tests
    JOIN runs AS last ON last.run = tests.last_run
    CROSS JOIN LATERAL (
      SELECT sum(runs)::bigint AS runs, sum(retried)::bigint AS retried_runs,
        count(*) FILTER (WHERE clean_commit IS NOT NULL AND failed BETWEEN 1 AND runs - 1)
          AS mixed_commits
      FROM (
        SELECT clean_commit, count(*) AS runs, count(*) FILTER (WHERE failed) AS failed,
          count(*) FILTER (WHERE retried) AS retried
        FROM (
          SELECT runs.clean_commit, bool_or(value & 1 = 1) AS failed,
            bool_or(value & 2 = 2) AS retried
          FROM unnest(tests.outcomes) AS value
          JOIN runs ON runs.run = value / 4
          GROUP BY runs.run, runs.clean_commit
        ) AS by_run
        GROUP BY clean_commit
      ) AS by_commit
    ) AS flakes
    WHERE mixed_commits + retried_runs > 0
  ),
  flaky_items AS (
    SELECT env, rank, jsonb_build_object(
      #{identity_json}, 'file', last_place[2], 'line', last_place[3]::bigint,
      'runs', runs, 'mixed_commits', mixed_commits, 'retried_runs', retried_runs,
      'last_run_id', last_run_id
    ) AS item
    FROM flaky
    WHERE rank <= $9
  ),
  job_runs AS (
    SELECT runs.env, runs.current, result->>'name' AS name,
      max((result->>'duration_ms')::bigint) AS duration_ms
    FROM runs
    JOIN workflow_runs w ON w.id = runs.id
    CROSS JOIN LATERAL jsonb_array_elements(w.payload->'results') AS result
    CROSS JOIN LATERAL (SELECT (result->'partition'->>'index')::int AS index,
      (result->'partition'->>'count')::int AS count) AS partition
    GROUP BY runs.env, runs.current, runs.run, result->>'name'
    HAVING bool_and(result->>'status' = 'passed' AND result->'executed' = 'true')
      AND count(DISTINCT partition.index) = coalesce(max(partition.count), 0)
      AND min(partition.count) IS NOT DISTINCT FROM max(partition.count)
  ),
  jobs AS (
    SELECT env, name,
      array_agg(duration_ms) FILTER (WHERE current) AS durations,
      array_agg(duration_ms) FILTER (WHERE NOT current) AS previous_durations
    FROM job_runs
    GROUP BY env, name
  ),
  job_items AS (
    SELECT env, row_number() OVER (PARTITION BY env ORDER BY median DESC, name COLLATE "C") AS rank,
      jsonb_build_object(
        'name', name, 'median_duration_ms', median, 'runs', cardinality(durations),
        'previous_median_duration_ms', #{median_sql.("previous_durations")},
        'previous_runs', coalesce(cardinality(previous_durations), 0)
      ) AS item
    FROM (
      SELECT *, #{median_sql.("durations")} AS median FROM jobs WHERE durations IS NOT NULL
    ) AS timed
  ),
  items AS MATERIALIZED (
    SELECT 'slow' AS list, * FROM slow_items
    UNION ALL
    SELECT 'flaky', * FROM flaky_items
    UNION ALL
    SELECT 'job', * FROM job_items
  ),
  size AS (
    SELECT coalesce(sum(octet_length(item::text)), 0) > $11 AS too_large FROM items
  ),
  lists AS (
    SELECT env,
      jsonb_agg(item ORDER BY rank) FILTER (WHERE list = 'slow') AS slow_tests,
      jsonb_agg(item ORDER BY rank) FILTER (WHERE list = 'flaky') AS flaky_tests,
      jsonb_agg(item ORDER BY rank) FILTER (WHERE list = 'job') AS jobs
    FROM items
    WHERE NOT (SELECT too_large FROM size)
    GROUP BY env
  ),
  environments AS (
    SELECT env, environment,
      count(*) FILTER (WHERE current) AS runs,
      count(*) FILTER (WHERE current AND reported) AS reported,
      count(*) FILTER (WHERE NOT current) AS previous_runs,
      count(*) FILTER (WHERE NOT current AND reported) AS previous_reported
    FROM (SELECT *, run IN (SELECT run FROM reports) AS reported FROM runs) AS counted_runs
    GROUP BY env, environment
  ),
  totals AS (
    SELECT count(*) FILTER (WHERE current) AS runs,
      count(*) FILTER (WHERE NOT current) AS previous_runs
    FROM matching
  )
  SELECT (SELECT too_large FROM size),
    least(runs, $10), runs > $10, least(previous_runs, $10), previous_runs > $10,
    (SELECT coalesce(jsonb_agg(jsonb_build_object(
        'environment', environment,
        'current', jsonb_build_object('runs', e.runs, 'runs_with_test_reports', e.reported),
        'previous', jsonb_build_object('runs', e.previous_runs,
          'runs_with_test_reports', e.previous_reported),
        'slow_tests', coalesce(slow_tests, '[]'),
        'flaky_tests', coalesce(flaky_tests, '[]'),
        'jobs', coalesce(jobs, '[]')
      ) ORDER BY env), '[]')
      FROM environments AS e
      LEFT JOIN lists USING (env))
  FROM totals
  """

  defp query(project, filters, previous_from, from, to) do
    params = [
      Ecto.UUID.dump!(project.account_id),
      Ecto.UUID.dump!(project.id),
      filters.workflow,
      filters.environment,
      filters.branch,
      DateTime.to_naive(previous_from),
      DateTime.to_naive(from),
      DateTime.to_naive(to),
      filters.limit,
      @max_runs,
      @max_bytes
    ]

    BoundedRead.one_row(__MODULE__, project.account_id, &Repo.query!(@sql, params, &1),
      caps: caps(),
      timeout_ms: BoundedRead.timeout_ms(:ci_health_timeout_ms),
      work_mem: @work_mem,
      jit: "off",
      label: "Reading CI health failed"
    )
  end

  defp caps do
    [
      node: max_concurrent_reads(),
      account:
        Application.get_env(
          :good_flows,
          :ci_health_max_concurrent_reads_per_account,
          @max_account_reads
        )
    ]
  end
end
