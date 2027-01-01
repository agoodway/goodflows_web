defmodule GoodFlows.TestReports.SummaryTest do
  # Not async: locks tables, adds triggers, changes the storage limit, runs the
  # release command over every report and raises the log level.
  use GoodFlowsWeb.ConnCase, async: false

  import ExUnit.CaptureLog
  import GoodFlows.BoundedReadHelpers
  import GoodFlows.SpryFixtures, only: [project_fixture: 1]
  import GoodFlows.TestReportFixtures

  alias GoodFlows.Release
  alias GoodFlows.Repo
  alias GoodFlows.TestReports
  alias GoodFlows.TestReports.Report

  setup :api_setup

  setup ctx, do: %{project: project_fixture(ctx.account)}

  defp upload(ctx, document) do
    ctx.sk_conn
    |> put_req_header("content-type", "application/json")
    |> post("/api/v1/projects/#{ctx.project.slug}/test-reports", Jason.encode!(document))
  end

  defp stored(ctx, report_id, document \\ report("complete")) do
    stored_report_fixture(ctx.account, ctx.project, with_report_id(document, report_id)).id
  end

  # Tests with the longest texts the API accepts, which do not compress.
  defp longest_tests(count) do
    text = fn -> 3_072 |> :crypto.strong_rand_bytes() |> Base.encode64() end

    for _ <- 1..count do
      %{
        "name" => text.(),
        "group" => text.(),
        "path" => for(_ <- 1..32, do: text.()),
        "file" => text.()
      }
    end
  end

  describe "an upload" do
    test "stores one summary, which an exact retry neither changes nor adds", ctx do
      assert %{"data" => %{"id" => id}} = ctx |> upload(report("complete")) |> json_response(201)
      assert %{^id => _} = before = summaries()

      assert %{"data" => %{"duplicate" => true}} =
               ctx |> upload(report("complete")) |> json_response(200)

      assert summaries() == before

      delete_summaries()

      assert %{"data" => %{"duplicate" => true}} =
               ctx |> upload(report("complete")) |> json_response(200)

      assert summaries() == %{}
    end

    test "stores a summary for a report without a finished test", ctx do
      document = report_of_tests(Ecto.UUID.generate(), "test", "empty", [])
      id = stored_report_fixture(ctx.account, ctx.project, document).id
      assert %{^id => {_xmin, %{"keys" => []}}} = summaries()
    end

    test "that cannot store the summary in time stores nothing and is 503", ctx do
      put_config(:test_report_db_timeout_ms, 200)

      while_locked("test_report_summaries", fn ->
        response = upload(ctx, report("complete"))
        assert json_response(response, 503)
        assert [_seconds] = get_resp_header(response, "retry-after")
      end)

      assert Repo.aggregate(Report, :count) == 0

      put_config(:test_report_db_timeout_ms, 15_000)
      assert ctx |> upload(report("complete")) |> json_response(201)
      assert map_size(summaries()) == 1
    end

    test "has the whole limit for the summary, whatever the report took", ctx do
      put_config(:test_report_db_timeout_ms, 1_000)

      Repo.query!("""
      CREATE FUNCTION slow_insert() RETURNS trigger AS
      $$ BEGIN PERFORM pg_sleep(0.6); RETURN NEW; END; $$ LANGUAGE plpgsql
      """)

      for table <- ["test_reports", "test_report_summaries"] do
        Repo.query!("""
        CREATE TRIGGER slow_insert BEFORE INSERT ON #{table}
        FOR EACH ROW EXECUTE FUNCTION slow_insert()
        """)
      end

      assert ctx |> upload(report("complete")) |> json_response(201)
    end
  end

  test "a summary goes with its report", ctx do
    id = stored(ctx, "r1")
    kept = stored(ctx, "r2")
    Repo.delete!(%Report{id: id})
    assert Map.keys(summaries()) == [kept]

    Repo.delete!(ctx.account)
    assert summaries() == %{}
  end

  test "the longest texts get a summary, from an upload and from the command", ctx do
    document = report_of_tests(Ecto.UUID.generate(), "test", "long", longest_tests(20))
    assert %{id: id} = stored_report_fixture(ctx.account, ctx.project, document)
    assert %{^id => {_xmin, summary}} = summaries()
    assert length(summary["keys"]) == 20

    delete_summaries()
    assert Release.backfill_report_summaries() == :ok
    assert %{^id => {_xmin, ^summary}} = summaries()
  end

  test "the most tests a report can hold get a summary, from both", ctx do
    document = large_report(100_000, 32 * 1_048_576)
    assert {:ok, %{id: id}} = TestReports.ingest(ctx.account, ctx.project, nil, document)

    count = fn ->
      Repo.query!("SELECT report_id::text, cardinality(keys) FROM test_report_summaries").rows
    end

    assert count.() == [[id, 49_999]]
    delete_summaries()
    assert Release.backfill_report_summaries() == :ok
    assert count.() == [[id, 49_999]]
  end

  describe "backfill_report_summaries" do
    test "adds what is missing and leaves the others as they are", ctx do
      ids = for n <- 1..5, do: stored(ctx, "r#{n}")
      before = summaries()
      delete_summaries(Enum.take(ids, 3))
      left = summaries()

      assert Release.backfill_report_summaries() == :ok
      filled = summaries()
      assert Map.take(filled, Map.keys(left)) == left

      assert Map.new(filled, fn {id, {_xmin, row}} -> {id, row} end) ==
               Map.new(before, fn {id, {_xmin, row}} -> {id, row} end)

      assert Release.backfill_report_summaries() == :ok
      assert summaries() == filled
    end

    test "names a report it cannot summarize, does the others and fails", ctx do
      sentinel = "SENTINEL-test-name"
      tests = [%{"name" => sentinel, "file" => sentinel}]
      document = report_of_tests(Ecto.UUID.generate(), "test", "bad", tests)
      ids = for n <- 1..5, do: stored(ctx, "r#{n}", document)
      # The middle one, and one whose error quotes the value.
      [_, records, _, value, _] = Enum.sort(ids)
      damage_report(records)

      Repo.query!(
        """
        UPDATE test_reports
        SET payload = jsonb_set(payload, '{report,records,2,duration_us}', to_jsonb($2::text))
        WHERE id = $1
        """,
        [Ecto.UUID.dump!(value), sentinel]
      )

      delete_summaries()
      level = Logger.level()
      Logger.configure(level: :debug)
      on_exit(fn -> Logger.configure(level: level) end)

      log =
        capture_log(fn ->
          error = assert_raise RuntimeError, fn -> Release.backfill_report_summaries() end
          assert error.message =~ records
          assert error.message =~ value
          assert error.message =~ "bin/backfill_report_summaries again"
          refute error.message =~ sentinel
        end)

      assert log =~ records
      refute log =~ sentinel
      assert Enum.sort(Map.keys(summaries())) == Enum.sort(ids -- [records, value])
    end

    test "goes on after a full batch of reports with a damaged one", ctx do
      id = stored(ctx, "r1")
      delete_summaries()

      %{rows: copies} =
        Repo.query!("""
        INSERT INTO test_reports
        SELECT copy.*
        FROM test_reports r, generate_series(1, 1000) n, jsonb_populate_record(r,
          jsonb_build_object('id', gen_random_uuid(), 'report_id', 'copy-' || n)) copy
        RETURNING id::text
        """)

      damaged = Enum.min([id | List.flatten(copies)])
      damage_report(damaged)

      capture_log(fn ->
        error = assert_raise RuntimeError, fn -> Release.backfill_report_summaries() end
        assert error.message =~ "Could not summarize 1 test report(s): #{damaged}."
      end)

      assert Repo.query!("""
             SELECT id::text FROM test_reports
             WHERE id NOT IN (SELECT report_id FROM test_report_summaries)
             """).rows == [[damaged]]
    end
  end
end
