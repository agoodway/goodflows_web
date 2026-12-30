defmodule GoodFlows.TestReports.RunTests do
  @moduledoc """
  Reads the tests of every test report of one workflow run, a page at a
  time, for the API and the MCP tool `list_run_tests`.

  A test is one `group`, `path`, `name` and `parameter_id` of one report;
  `parameter_id` comes from the `meta` of its `test_finished`, so the
  parameter sets of an ExUnit test stay apart. (The dashboard's
  `GoodFlows.TestReports.report_tests/2` groups them together.)

  One SQL statement computes the page, the totals and the report summaries
  from one snapshot, so report records never reach the application. It runs
  with `log: false`, and Postgres itself cancels it after `timeout_ms/0`,
  also while it waits for a lock.

  A read can hold a `GoodFlows.Repo` connection for all that time, so at most
  3 run at once on a node, and 2 for one account
  (`config :good_flows, :run_tests_max_concurrent_reads` and
  `:run_tests_max_concurrent_reads_per_account`, read on every call). A read
  over a cap is refused without waiting. `GoodFlows.Admission` keeps the slots
  under this module's name.
  """

  alias GoodFlows.Accounts.Account
  alias GoodFlows.Admission
  alias GoodFlows.KeysetCursor
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.StorageErrors
  alias GoodFlows.TestReports.{Document, Report, StorageError}
  alias GoodFlows.TestReports.Validator, as: ReportValidator
  alias GoodFlows.WorkflowRuns.Validator

  @outcomes ~w(all failed passed skipped retried)
  @sorts ~w(order slowest)
  @default_page_size 50
  @max_page_size 200
  @max_search_bytes 1_024
  @max_report_id_bytes 128

  @timeout_ms 15_000
  @max_reads 3
  @max_account_reads 2

  # How much longer than the statement the connection may be held, for a
  # database that does not even answer the cancellation.
  @connection_grace_ms 1_000

  @types %{
    outcome: :string,
    job: :string,
    search: :string,
    sort: :string,
    limit: :integer,
    cursor: :string
  }

  @params Enum.map(Map.keys(@types), &Atom.to_string/1)

  @typedoc "One page. `tests`, `counts` and `reports` have string keys, ready to render."
  @type page :: %{
          tests: [map()],
          next_cursor: String.t() | nil,
          counts: %{String.t() => non_neg_integer()},
          reports: [map()]
        }

  @doc "The outcome filters."
  @spec outcomes() :: [String.t()]
  def outcomes, do: @outcomes

  @doc "The sort orders."
  @spec sorts() :: [String.t()]
  def sorts, do: @sorts

  @doc "The longest `search`, in bytes."
  @spec max_search_bytes() :: pos_integer()
  def max_search_bytes, do: @max_search_bytes

  @doc """
  How long one read may take, in milliseconds: 15,000.
  `config :good_flows, :run_tests_timeout_ms` can shorten it, never raise it.
  """
  @spec timeout_ms() :: pos_integer()
  def timeout_ms,
    do: min(Application.get_env(:good_flows, :run_tests_timeout_ms, @timeout_ms), @timeout_ms)

  @doc """
  One page of the tests of the run `run_id` in `project`.

  Params (string keys, as from a query string): `"outcome"`, `"job"`,
  `"search"`, `"sort"`, `"limit"` and `"cursor"`. Unknown keys are ignored.

  Errors: `:not_found` when the project is not the account's or does not
  store the run, a changeset for a param that breaks its rule, and
  `:run_tests_unavailable` when too many reads are running or the database
  did not answer in time.
  """
  @spec list(Account.t(), Project.t(), term(), map()) ::
          {:ok, page()} | {:error, :not_found | :run_tests_unavailable | Ecto.Changeset.t()}
  def list(%Account{id: account_id}, %Project{account_id: account_id} = project, run_id, params) do
    with true <- Validator.canonical_uuid?(run_id) || {:error, :not_found},
         scope = {project.id, run_id},
         {:ok, filters} <- cast(params, scope),
         {:ok, [true, reports, counts, tests]} <- admit(project, run_id, filters) do
      {page, rest} = Enum.split(tests, filters.limit)

      {:ok,
       %{
         tests: Enum.map(page, &Map.delete(&1, "position")),
         next_cursor: if(rest != [], do: encode_cursor(List.last(page), scope, filters.sort)),
         counts: counts,
         reports: reports
       }}
    else
      {:ok, [false | _nothing_read]} -> {:error, :not_found}
      {:error, _reason} = error -> error
    end
  end

  def list(%Account{}, %Project{}, _run_id, _params), do: {:error, :not_found}

  defp admit(project, run_id, filters) do
    case Admission.acquire(__MODULE__, project.account_id, caps()) do
      {:ok, slot} ->
        try do
          query(project, run_id, filters)
        after
          Admission.release(__MODULE__, slot)
        end

      :full ->
        {:error, :run_tests_unavailable}
    end
  end

  defp caps do
    [
      node: Application.get_env(:good_flows, :run_tests_max_concurrent_reads, @max_reads),
      account:
        Application.get_env(
          :good_flows,
          :run_tests_max_concurrent_reads_per_account,
          @max_account_reads
        )
    ]
  end

  ## Params

  @messages %{
    outcome: "must be one of " <> Enum.join(@outcomes, ", "),
    job: "must be a job name: 1 to 64 bytes, not only whitespace, without control characters",
    search: "must be 1 to #{@max_search_bytes} bytes, not only whitespace, without U+0000",
    sort: "must be one of " <> Enum.join(@sorts, ", "),
    limit: "must be an integer from 1 to #{@max_page_size}",
    cursor: "must be the next_cursor of a page of this run with this sort"
  }

  # `empty_values: []` keeps an empty or blank value, which must be an error
  # and not an unfiltered list.
  defp cast(params, scope) do
    defaults = %{
      outcome: "all",
      job: nil,
      search: nil,
      sort: "order",
      limit: @default_page_size,
      cursor: nil
    }

    {defaults, @types}
    |> Ecto.Changeset.cast(Map.take(params, @params), Map.keys(@types),
      empty_values: [],
      message: fn field, _meta -> @messages[field] end
    )
    |> Ecto.Changeset.validate_inclusion(:outcome, @outcomes, message: @messages.outcome)
    |> Ecto.Changeset.validate_inclusion(:sort, @sorts, message: @messages.sort)
    |> Ecto.Changeset.validate_number(:limit,
      greater_than_or_equal_to: 1,
      less_than_or_equal_to: @max_page_size,
      message: @messages.limit
    )
    |> validate(:job, &Validator.valid_name?/1)
    |> validate(:search, &valid_search?/1)
    |> put_cursor(scope)
    |> Ecto.Changeset.apply_action(:list)
  end

  defp validate(changeset, field, valid?) do
    Ecto.Changeset.validate_change(changeset, field, fn ^field, value ->
      if valid?.(value), do: [], else: [{field, @messages[field]}]
    end)
  end

  defp valid_search?(value) do
    byte_size(value) <= @max_search_bytes and String.valid?(value) and
      not String.contains?(value, <<0>>) and String.trim(value) != ""
  end

  ## Cursor: the last test's position, bound to its run and sort by a digest

  defp put_cursor(changeset, scope) do
    sort = Ecto.Changeset.get_field(changeset, :sort)

    KeysetCursor.put_cursor(
      changeset,
      &decode_cursor(&1, cursor_scope(scope, sort)),
      @messages.cursor
    )
  end

  defp encode_cursor(%{"position" => position}, scope, sort),
    do:
      [cursor_scope(scope, sort) | position]
      |> Jason.encode!()
      |> Base.url_encode64(padding: false)

  defp decode_cursor(cursor, scope) do
    with {:ok, json} <- Base.url_decode64(cursor, padding: false),
         {:ok, [^scope, duration, job, report_id, index]} <- Jason.decode(json),
         true <- integer_in?(duration, -1) and integer_in?(index, 1),
         true <- ReportValidator.valid_job?(job) and valid_report_id?(report_id) do
      {:ok, [duration, job, report_id, index]}
    else
      _other -> :error
    end
  end

  defp cursor_scope({project_id, run_id}, sort) do
    :sha256
    |> :crypto.hash([project_id, run_id, sort])
    |> binary_part(0, 12)
    |> Base.url_encode64()
  end

  defp integer_in?(value, min), do: is_integer(value) and value in min..Document.max_integer()

  defp valid_report_id?(value) do
    is_binary(value) and byte_size(value) <= @max_report_id_bytes and
      value =~ ~r/\A[A-Za-z0-9._-]+\z/
  end

  ## Query

  @report_fields Enum.map_join(Report.summary_fields(), ", ", &"'#{&1}', #{&1}")

  # `rank` is the duration, or -1 for none, which sorts last.
  @sql """
  WITH run AS (
    SELECT 1 FROM workflow_runs WHERE account_id = $1 AND project_id = $2 AND run_id = $3
  ),
  reports AS (
    SELECT * FROM test_reports
    WHERE account_id = $1 AND project_id = $2 AND workflow_run_id = $3
      AND EXISTS (SELECT 1 FROM run)
  ),
  finished AS (
    SELECT reports.job, reports.report_id, rec.i,
      rec.r->>'group' AS "group", rec.r->'path' AS path, rec.r->>'name' AS name,
      nullif(rec.r->'meta'->'parameter_id', 'null') AS parameter_id,
      rec.r->>'outcome' AS outcome, (rec.r->>'duration_us')::bigint AS duration_us,
      rec.r->>'file' AS file, (rec.r->>'line')::bigint AS line
    FROM reports
    CROSS JOIN LATERAL jsonb_array_elements(reports.payload->'report'->'records')
      WITH ORDINALITY AS rec(r, i)
    WHERE ($4::text IS NULL OR reports.job = $4) AND rec.r->>'event' = 'test_finished'
  ),
  grouped AS (
    SELECT job, report_id, "group", path, name, parameter_id, min(i) AS first_i, count(*) AS n,
      array_agg(outcome ORDER BY i) AS outcomes, array_agg(duration_us ORDER BY i) AS durations,
      array_agg(file ORDER BY i) AS files, array_agg(line ORDER BY i) AS lines
    FROM finished
    GROUP BY job, report_id, "group", path, name, parameter_id
  ),
  tests AS (
    SELECT *, coalesce(durations[n], -1) AS rank,
      CASE outcomes[n] WHEN 'errored' THEN 'failed' ELSE outcomes[n] END AS kind,
      outcomes[n] = 'passed' AND outcomes && ARRAY['failed', 'errored'] AS retried
    FROM grouped
    WHERE $5::text IS NULL OR strpos(lower(concat_ws(' › ',
      "group",
      (SELECT string_agg(p, ' › ' ORDER BY o)
        FROM jsonb_array_elements_text(path) WITH ORDINALITY AS entry(p, o)),
      name)), lower($5)) > 0
  ),
  page AS (
    SELECT * FROM tests
    WHERE ($6 = 'all' OR kind = $6 OR ($6 = 'retried' AND retried))
      AND ($8::bigint IS NULL OR ($7 = 'slowest' AND rank < $8)
        OR (($7 = 'order' OR rank = $8) AND (job, report_id, first_i) > ($9, $10, $11::bigint)))
    ORDER BY CASE WHEN $7 = 'slowest' THEN rank END DESC, job, report_id, first_i
    LIMIT $12
  )
  SELECT
    EXISTS (SELECT 1 FROM run),
    (SELECT coalesce(jsonb_agg(jsonb_build_object(#{@report_fields}) ORDER BY job, report_id), '[]')
      FROM reports),
    (SELECT jsonb_build_object(
      'all', count(*),
      'failed', count(*) FILTER (WHERE kind = 'failed'),
      'passed', count(*) FILTER (WHERE kind = 'passed'),
      'skipped', count(*) FILTER (WHERE kind = 'skipped'),
      'retried', count(*) FILTER (WHERE retried)
    ) FROM tests),
    (SELECT coalesce(jsonb_agg(
      jsonb_build_object(
        'job', job, 'report_id', report_id,
        'partition', (SELECT partition FROM reports r
          WHERE r.job = page.job AND r.report_id = page.report_id),
        'group', "group", 'path', path, 'name', name, 'parameter_id', parameter_id,
        'file', files[n], 'line', lines[n], 'outcome', outcomes[n],
        'duration_us', durations[n], 'retried', retried,
        'attempts', (SELECT jsonb_agg(
            jsonb_build_object('outcome', a.outcome, 'duration_us', a.duration_us) ORDER BY a.i)
          FROM unnest(outcomes, durations) WITH ORDINALITY AS a(outcome, duration_us, i)),
        'position', jsonb_build_array(rank, job, report_id, first_i)
      ) ORDER BY CASE WHEN $7 = 'slowest' THEN rank END DESC, job, report_id, first_i
    ), '[]') FROM page)
  """

  defp query(project, run_id, filters) do
    [duration, job, report_id, index] = filters.cursor || [nil, nil, nil, nil]

    params = [
      Ecto.UUID.dump!(project.account_id),
      Ecto.UUID.dump!(project.id),
      Ecto.UUID.dump!(run_id),
      filters.job,
      filters.search,
      filters.outcome,
      filters.sort,
      duration,
      job,
      report_id,
      index,
      filters.limit + 1
    ]

    StorageErrors.persist(fn -> run_query(params, timeout_ms()) end,
      unavailable: :run_tests_unavailable,
      project_fkey: "test_reports_project_id_fkey",
      storage_error: StorageError,
      label: "Reading a run's tests failed"
    )
  end

  defp run_query(params, limit_ms) do
    timeout = limit_ms + @connection_grace_ms

    Repo.transaction(
      fn ->
        Repo.query!("SELECT set_config('statement_timeout', $1, true)", ["#{limit_ms}"],
          log: false
        )

        %{rows: [row]} = Repo.query!(@sql, params, log: false, timeout: timeout)
        row
      end,
      timeout: timeout
    )
  end
end
