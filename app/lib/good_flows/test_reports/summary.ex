defmodule GoodFlows.TestReports.Summary do
  @moduledoc """
  The summary of a test report: what `GoodFlows.CiHealth` needs of its tests,
  so that it does not have to unpack the report.

  `test_report_summaries` has at most one row per report, with one entry per
  test in each of its arrays. `GoodFlows.TestReports.ingest/4` stores it with
  the report, and `backfill/0` adds it to reports that have none. Reports never
  change, so neither does a summary. To replace summaries, delete them and run
  the backfill: until then CI health reads the reports themselves.

  `tests_sql/0` is the only code that reads the tests out of a report, for the
  stored summary and for that fallback, so the two always agree. The queries
  run with `log: false`, and errors are logged by SQLSTATE only: a summary
  holds test names and file paths, and a Postgres message can quote them.
  """

  alias GoodFlows.Repo
  alias GoodFlows.TestReports
  alias GoodFlows.TestReports.Store

  require Logger

  # `jsonb_array_elements` fails on a report without a list of records, also
  # when they are missing: such a report must not pass for one without tests.
  @tests_sql """
  SELECT
    jsonb_build_array(record->>'group', record->'path', record->>'name',
      nullif(record->'meta'->'parameter_id', 'null'))::text AS key,
    (array_agg(record->>'outcome' ORDER BY i DESC))[1] AS outcome,
    bool_or(record->>'outcome' IN ('failed', 'errored')) AS ever_failed,
    (array_agg((record->>'duration_us')::bigint ORDER BY i DESC))[1] AS duration_us,
    (array_agg(record->>'file' ORDER BY i DESC))[1] AS file,
    (array_agg((record->>'line')::bigint ORDER BY i DESC))[1] AS line
  FROM jsonb_array_elements(coalesce(r.payload->'report'->'records', 'null'))
    WITH ORDINALITY AS entry(record, i)
  WHERE coalesce(record->>'event' = 'test_finished', false)
  GROUP BY record->>'group', record->'path', record->>'name',
    nullif(record->'meta'->'parameter_id', 'null')
  """

  @insert_sql """
  INSERT INTO test_report_summaries
    (report_id, keys, outcomes, ever_failed, durations_us, files, lines)
  SELECT r.id, summary.*
  FROM test_reports r
  CROSS JOIN LATERAL (
    SELECT coalesce(array_agg(key), '{}'), coalesce(array_agg(outcome), '{}'),
      coalesce(array_agg(ever_failed), '{}'), coalesce(array_agg(duration_us), '{}'),
      coalesce(array_agg(file), '{}'), coalesce(array_agg(line), '{}')
    FROM (#{@tests_sql}) AS tests
  ) AS summary
  WHERE r.id = $1
  ON CONFLICT (report_id) DO NOTHING
  """

  @batch_size 1_000

  @missing_sql """
  SELECT id FROM test_reports r
  WHERE id > $1 AND NOT EXISTS (SELECT 1 FROM test_report_summaries WHERE report_id = r.id)
  ORDER BY id
  LIMIT $2
  """

  @still_missing_sql """
  SELECT id::text FROM test_reports r
  WHERE id = ANY($1) AND NOT EXISTS (SELECT 1 FROM test_report_summaries WHERE report_id = r.id)
  ORDER BY id
  """

  @doc """
  The query for the tests of the `test_reports` row `r`, to join laterally.

  It returns one row per test, which is one `group`, `path`, `name` and
  `parameter_id`: `key`, the JSON text of an array of these four, then the
  `outcome`, `duration_us`, `file` and `line` of its last execution, and
  `ever_failed`, whether any of its executions failed or errored.
  """
  @spec tests_sql() :: String.t()
  def tests_sql, do: @tests_sql

  @doc """
  Stores the summary of the stored report `id` (a dumped UUID), unless it has
  one or the report is gone. Call it in a `Store.transaction/2`, which limits
  its time.
  """
  @spec insert!(binary()) :: :ok
  def insert!(id) do
    Repo.query!(@insert_sql, [id], log: false)
    :ok
  end

  @doc """
  Stores the summary of every report that has none, and returns the ids of the
  reports it could not summarize, each logged with its error. A report that is
  deleted or gets a summary from another run before this one ends is not among
  them.

  Each summary is a transaction of its own, so uploads continue, and the run
  can be stopped, run again or run twice at once. A report that takes longer
  than `GoodFlows.TestReports.db_timeout_ms/0` counts as a failure.
  """
  @spec backfill() :: [Ecto.UUID.t()]
  def backfill, do: backfill(Ecto.UUID.dump!("00000000-0000-0000-0000-000000000000"), [])

  defp backfill(after_id, failed) do
    %{rows: rows} = Repo.query!(@missing_sql, [after_id, @batch_size], log: false)

    case List.flatten(rows) do
      [] -> still_missing(failed)
      ids -> backfill(List.last(ids), failed ++ Enum.flat_map(ids, &summarize/1))
    end
  end

  defp still_missing(ids) do
    %{rows: rows} = Repo.query!(@still_missing_sql, [ids], log: false)
    List.flatten(rows)
  end

  # The id of the report when it could not be summarized.
  defp summarize(id) do
    Store.transaction(fn -> insert!(id) end, TestReports.db_timeout_ms())
    []
  rescue
    error in [Postgrex.Error, DBConnection.ConnectionError] ->
      if deleted?(error), do: [], else: [log_failure(id, error)]
  end

  # The report was deleted while its summary was being stored.
  defp deleted?(%Postgrex.Error{postgres: %{code: :foreign_key_violation}}), do: true
  defp deleted?(_error), do: false

  defp log_failure(id, error) do
    Logger.error("Could not summarize test report #{Ecto.UUID.load!(id)}: #{reason(error)}")
    id
  end

  defp reason(%Postgrex.Error{postgres: %{pg_code: "57014"}}),
    do: "it ran out of time (SQLSTATE 57014)"

  defp reason(%Postgrex.Error{postgres: %{pg_code: code}}), do: "SQLSTATE #{code}"
  defp reason(_error), do: "the database did not answer in time"
end
