defmodule GoodFlows.TestReportsConcurrencyTest do
  # Not async and outside the SQL sandbox: each racing request needs its own
  # real database connection, so a sandboxed (single-connection) test would
  # run the inserts one after another. Rows are committed for real; the
  # account (cascading to its project and reports) is deleted in on_exit.
  use ExUnit.Case, async: false

  import Ecto.Query
  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures
  import GoodFlows.TestReportFixtures

  alias Ecto.Adapters.SQL.Sandbox
  alias GoodFlows.Accounts.Account
  alias GoodFlows.Repo
  alias GoodFlows.TestReports
  alias GoodFlows.TestReports.Report

  @rounds 5

  setup do
    {account, project} =
      unboxed(fn ->
        account = account_fixture()
        {account, project_fixture(account)}
      end)

    on_exit(fn ->
      unboxed(fn -> Repo.delete_all(from a in Account, where: a.id == ^account.id) end)
    end)

    %{account: account, project: project}
  end

  defp unboxed(fun), do: Sandbox.unboxed_run(Repo, fun)

  # Each task checks out its own connection, then waits at a barrier until
  # every task holds one, so the inserts start together.
  defp race(ctx, bodies) do
    parent = self()

    tasks = for body <- bodies, do: Task.async(fn -> racer(parent, ctx, body) end)

    for _task <- tasks, do: assert_receive({:ready, _pid}, 5_000)
    Enum.each(tasks, &send(&1.pid, :go))
    Task.await_many(tasks, 15_000)
  end

  defp racer(parent, ctx, body), do: unboxed(fn -> ingest_at_barrier(parent, ctx, body) end)

  defp ingest_at_barrier(parent, ctx, body) do
    send(parent, {:ready, self()})

    receive do
      :go -> TestReports.ingest(ctx.account, ctx.project, nil, body)
    end
  end

  defp rows(ctx, report_id) do
    unboxed(fn ->
      Repo.aggregate(
        from(r in Report, where: r.project_id == ^ctx.project.id and r.report_id == ^report_id),
        :count
      )
    end)
  end

  test "concurrent exact retries store one row and acknowledge it to every request", ctx do
    for round <- 1..@rounds do
      body = with_report_id(report("complete"), "race-#{round}")
      results = race(ctx, List.duplicate(body, 4))

      assert [{:ok, %{id: id}} | _] = results
      assert Enum.all?(results, &match?({:ok, %{id: ^id}}, &1)), inspect(results)
      assert Enum.count(results, &match?({:ok, %{duplicate: false}}, &1)) == 1
      assert Enum.count(results, &match?({:ok, %{duplicate: true}}, &1)) == 3
      assert rows(ctx, "race-#{round}") == 1
      assert unboxed(fn -> Map.keys(summaries()) end) |> Enum.count(&(&1 == id)) == 1
    end
  end

  test "concurrent different bodies store one row; the other conflicts", ctx do
    for round <- 1..@rounds do
      body = with_report_id(report("complete"), "conflict-#{round}")
      results = race(ctx, [body, Map.put(body, "job_status", "unknown")])

      assert Enum.count(results, &match?({:ok, %{duplicate: false}}, &1)) == 1, inspect(results)
      assert Enum.count(results, &(&1 == {:error, :test_report_conflict})) == 1
      assert rows(ctx, "conflict-#{round}") == 1
    end
  end

  describe "backfill_report_summaries" do
    # Reports as the previous version stored them, in the order the command
    # takes them.
    setup ctx do
      ids =
        unboxed(fn ->
          for n <- 1..5 do
            document = with_report_id(report("complete"), "old-#{n}")
            stored_report_fixture(ctx.account, ctx.project, document).id
          end
        end)

      unboxed(&delete_summaries/0)
      %{ids: Enum.sort(ids)}
    end

    # Runs `fun` once the command waits for the last report, whose row another
    # connection holds; `fun` gets that connection and the command's task.
    defp while_stalled(ids, fun) do
      {:ok, holder} =
        Repo.config()
        |> Keyword.take([:username, :password, :hostname, :port, :database])
        |> Postgrex.start_link()

      last = [Ecto.UUID.dump!(List.last(ids))]

      Postgrex.transaction(holder, fn conn ->
        Postgrex.query!(conn, "SELECT 1 FROM test_reports WHERE id = $1 FOR UPDATE", last)
        command = Task.async(fn -> unboxed(&backfill/0) end)
        assert eventually(fn -> map_size(unboxed(&summaries/0)) == length(ids) - 1 end)
        fun.(conn, command)
      end)
    end

    # `:ok`, or the exception with what the command logged.
    defp backfill do
      {result, log} =
        ExUnit.CaptureLog.with_log(fn ->
          try do
            GoodFlows.Release.backfill_report_summaries()
          rescue
            error -> error
          end
        end)

      if result == :ok, do: :ok, else: {result, log}
    end

    defp eventually(check, attempts \\ 200) do
      cond do
        check.() -> true
        attempts == 0 -> false
        true -> Process.sleep(10) && eventually(check, attempts - 1)
      end
    end

    test "keeps what it stored when it is stopped, and finishes on the next run", ctx do
      kept =
        while_stalled(ctx.ids, fn _conn, command ->
          Task.shutdown(command, :brutal_kill)
          unboxed(&summaries/0)
        end)
        |> elem(1)

      assert Enum.sort(Map.keys(kept)) == Enum.drop(ctx.ids, -1)

      assert unboxed(&GoodFlows.Release.backfill_report_summaries/0) == :ok
      summaries = unboxed(&summaries/0)
      assert Enum.sort(Map.keys(summaries)) == ctx.ids
      assert Map.take(summaries, Map.keys(kept)) == kept
    end

    test "leaves uploads alone, and a report deleted meanwhile is no failure", ctx do
      {:ok, {command, new}} =
        while_stalled(ctx.ids, fn conn, command ->
          new = unboxed(fn -> stored_report_fixture(ctx.account, ctx.project).id end)
          last = Ecto.UUID.dump!(List.last(ctx.ids))
          Postgrex.query!(conn, "DELETE FROM test_reports WHERE id = $1", [last])
          {command, new}
        end)

      assert Task.await(command) == :ok

      assert Enum.sort(Map.keys(unboxed(&summaries/0))) ==
               Enum.sort([new | Enum.drop(ctx.ids, -1)])
    end

    test "does not name a report that failed and was then deleted or summarized", ctx do
      [deleted, summarized, damaged | rest] = ctx.ids
      unboxed(fn -> Enum.each([deleted, summarized, damaged], &damage_report/1) end)

      {:ok, command} =
        while_stalled(rest, fn conn, command ->
          id = Ecto.UUID.dump!(deleted)
          Postgrex.query!(conn, "DELETE FROM test_reports WHERE id = $1", [id])

          Postgrex.query!(
            conn,
            "INSERT INTO test_report_summaries VALUES ($1, '{}', '{}', '{}', '{}', '{}', '{}')",
            [Ecto.UUID.dump!(summarized)]
          )

          command
        end)

      assert {%RuntimeError{message: message}, log} = Task.await(command)
      assert log =~ deleted
      assert log =~ summarized
      assert message =~ "Could not summarize 1 test report(s): #{damaged}."
    end

    test "gives up on a report that takes too long, and names it", ctx do
      GoodFlows.BoundedReadHelpers.put_config(:test_report_db_timeout_ms, 300)
      test = self()

      while_stalled(ctx.ids, fn _conn, command ->
        send(test, {:failed, Task.await(command)})
      end)

      assert_received {:failed, {%RuntimeError{message: message}, log}}
      assert message =~ List.last(ctx.ids)
      assert message =~ "one that ran out of time needs no repair, only that run"
      assert log =~ "ran out of time"
    end

    test "can run twice at once", ctx do
      {results, log} =
        ExUnit.CaptureLog.with_log(fn ->
          for(_ <- 1..2, do: Task.async(fn -> unboxed(&backfill/0) end)) |> Task.await_many()
        end)

      assert results == [:ok, :ok]
      refute log =~ "Could not summarize"
      assert Enum.sort(Map.keys(unboxed(&summaries/0))) == ctx.ids
    end
  end
end
