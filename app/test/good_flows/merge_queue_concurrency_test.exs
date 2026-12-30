defmodule GoodFlows.MergeQueueConcurrencyTest do
  # Not async and outside the SQL sandbox: each racer needs its own
  # connection, or the locks would never contend. Rows are committed and
  # the accounts (cascading to their projects) are deleted in on_exit.
  use ExUnit.Case, async: false

  import Ecto.Query
  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.SpryFixtures

  alias Ecto.Adapters.SQL.Sandbox
  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.{Account, User}
  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.MergeLeases
  alias GoodFlows.MergeLeases.Lease
  alias GoodFlows.MergeQueue
  alias GoodFlows.MergeQueue.Entry
  alias GoodFlows.ProjectEvents
  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Projects
  alias GoodFlows.Repo
  alias GoodFlows.ReviewPolicies

  setup do
    ctx =
      unboxed(fn ->
        user = user_fixture()

        {:ok, account} =
          Accounts.create_account(user, %{name: "Queue #{System.unique_integer()}"})

        account_user = Accounts.get_account_user(user, account)
        {api_key, _token} = api_key_fixture(account_user, %{type: :private})

        %{
          account: account,
          account_user: account_user,
          user: user,
          api_key: api_key,
          project: project_fixture(account)
        }
      end)

    on_exit(fn ->
      unboxed(fn ->
        Repo.delete_all(from c in ChangeRequest, where: c.account_id == ^ctx.account.id)
        Repo.delete_all(from a in Account, where: a.id == ^ctx.account.id)
        Repo.delete_all(from u in User, where: u.id == ^ctx.user.id)
      end)
    end)

    ctx
  end

  defp unboxed(fun), do: Sandbox.unboxed_run(Repo, fun)

  defp mergeable(ctx, head, project \\ nil) do
    unboxed(fn ->
      {:ok, cr} =
        ChangeRequests.create(ctx.account, project || ctx.project, ctx.api_key, %{
          "title" => "t",
          "source_branch" => "b#{System.unique_integer([:positive])}",
          "target_branch" => "main"
        })

      {:ok, cr} = ChangeRequests.transition(cr, ctx.api_key, :ready)
      {:ok, :created, cr} = ChangeRequests.report_git_facts(cr, ctx.api_key, git_facts(head))
      claims = claims(front_matter(head, %{"cr" => cr.number}))
      {:ok, :created, cr} = ChangeRequests.upload_claims(cr, ctx.api_key, claims)
      assert ChangeRequests.verdict(cr).state == "mergeable"
      cr
    end)
  end

  defp race(funs) do
    parent = self()
    tasks = for fun <- funs, do: Task.async(fn -> racer(parent, fun) end)
    pids = for _ <- tasks, do: receive(do: ({:ready, pid} -> pid))
    Enum.each(pids, &send(&1, :go))
    Task.await_many(tasks, 30_000)
  end

  defp racer(parent, fun), do: unboxed(fn -> at_barrier(parent, fun) end)

  defp at_barrier(parent, fun) do
    send(parent, {:ready, self()})

    receive do
      :go -> fun.()
    end
  end

  # Holds the row locks of `change_requests` in its own transaction until
  # sent `:release`; returns the task once they are held.
  defp hold_rows(change_requests) do
    parent = self()

    ids = Enum.map(change_requests, & &1.id)
    task = Task.async(fn -> unboxed(fn -> hold(parent, ids) end) end)

    assert_receive {:held, _pid}, 5_000
    task
  end

  defp hold(parent, ids) do
    Repo.transaction(fn ->
      MergeLeases.lock_change_requests(ids)
      send(parent, {:held, self()})
      receive(do: (:release -> :ok))
    end)
  end

  # Holds `project_id`'s archive lock, `:exclusive` as an archive or
  # unarchive takes it or `:shared` as an advance does, in its own
  # transaction until sent `:release`; returns the task once it is held.
  defp hold_archive_lock(project_id, mode) do
    parent = self()

    task = Task.async(fn -> unboxed(fn -> hold_archive(project_id, mode, parent) end) end)

    assert_receive {:held, _pid}, 5_000
    task
  end

  defp hold_archive(project_id, mode, parent) do
    Repo.transaction(fn ->
      take_archive_lock(project_id, mode)
      send(parent, {:held, self()})
      receive(do: (:release -> :ok))
    end)
  end

  defp take_archive_lock(project_id, mode) do
    if mode == :exclusive,
      do: MergeQueue.lock_archive(project_id),
      else:
        Repo.query!(
          "SELECT pg_advisory_xact_lock_shared(hashtextextended('merge_archive:' || $1, 0))",
          [project_id]
        )
  end

  defp unboxed_task(fun), do: Task.async(fn -> unboxed(fun) end) |> Task.await(10_000)

  defp release_rows(task) do
    send(task.pid, :release)
    Task.await(task, 10_000)
  end

  # Waits until some other connection of this database waits on a lock.
  defp await_lock_wait(tries \\ 500) do
    %{rows: [[waiting]]} =
      unboxed(fn ->
        Repo.query!(
          "SELECT count(*) FROM pg_stat_activity " <>
            "WHERE datname = current_database() AND wait_event_type = 'Lock'"
        )
      end)

    cond do
      waiting > 0 ->
        :ok

      tries == 0 ->
        flunk("no connection waited on a lock")

      true ->
        Process.sleep(10)
        await_lock_wait(tries - 1)
    end
  end

  defp with_lock_timeout(fun) do
    unboxed(fn ->
      Repo.query!("SET lock_timeout = '300ms'")

      try do
        fun.()
      after
        Repo.query!("RESET lock_timeout")
      end
    end)
  end

  defp advance_rows(project_id) do
    unboxed(fn ->
      Repo.aggregate(
        from(a in "merge_queue_advances", where: a.project_id == type(^project_id, :binary_id)),
        :count
      )
    end)
  end

  defp join(ctx, cr),
    do: fn ->
      MergeQueue.join(cr, ctx.api_key, %{"head" => cr.head, "target_branch" => "main"})
    end

  defp entries(ctx, states) do
    unboxed(fn ->
      Repo.all(
        from e in Entry,
          where: e.project_id == ^ctx.project.id and e.state in ^states,
          order_by: [e.joined_at, e.id]
      )
    end)
  end

  defp queue_events(ctx) do
    unboxed(fn ->
      Repo.all(
        from e in Event,
          where:
            e.project_id == ^ctx.project.id and
              e.type in ~w(merge_queue_ready merge_queue_removed),
          order_by: e.id
      )
    end)
  end

  test "simultaneous joins of one change request make one entry", ctx do
    holder = mergeable(ctx, sha(1))
    cr = mergeable(ctx, sha(2))

    {:ok, :created, _} =
      unboxed(fn ->
        MergeLeases.acquire(holder, ctx.api_key, %{"head" => sha(1), "base" => sha(0)})
      end)

    results = race([join(ctx, cr), join(ctx, cr), join(ctx, cr)])

    assert results |> Enum.map(&elem(&1, 1)) |> Enum.sort() == [:created, :existing, :existing]
    assert [%{entry_id: id}] = results |> Enum.map(&elem(&1, 2)) |> Enum.uniq()
    assert [%Entry{id: ^id, state: "waiting"}] = entries(ctx, ~w(waiting ready))
  end

  test "a release racing a direct acquire and a policy write promotes the first in line", ctx do
    a = mergeable(ctx, sha(1))
    b = mergeable(ctx, sha(2))
    c = mergeable(ctx, sha(3))

    {:ok, :created, lease} =
      unboxed(fn ->
        MergeLeases.acquire(a, ctx.api_key, %{"head" => sha(1), "base" => sha(0)})
      end)

    {:ok, :created, _} = unboxed(join(ctx, b))
    {:ok, :created, _} = unboxed(join(ctx, c))

    policy = %{
      "previous_version" => 0,
      "policy" => %{"format" => "review-policy/1", "merge" => %{"lease_ttl" => "10m"}}
    }

    [released, acquired, written] =
      race([
        fn -> MergeLeases.release(ctx.project, ctx.api_key, lease.id) end,
        fn -> MergeLeases.acquire(c, ctx.api_key, %{"head" => sha(3), "base" => sha(0)}) end,
        fn -> ReviewPolicies.write(ctx.project, ctx.account_user, ctx.api_key, policy) end
      ])

    assert released == :ok
    assert {:error, {:coded_conflict, "slot_taken", _}} = acquired
    assert {:ok, :created, _} = written

    unboxed(fn -> MergeQueue.sweep() end)

    assert [%Entry{state: "ready", change_request_id: b_id}, %Entry{state: "waiting"}] =
             entries(ctx, ~w(waiting ready))

    assert b_id == b.id

    assert {:error, {:coded_conflict, "slot_taken", %{next_change_request: next, position: 2}}} =
             unboxed(fn ->
               MergeLeases.acquire(c, ctx.api_key, %{"head" => sha(3), "base" => sha(0)})
             end)

    assert next == b.number
    assert unboxed(fn -> Repo.all(from l in Lease, where: l.change_request_id == ^c.id) end) == []

    [ready] = entries(ctx, ~w(ready))
    claim_by = DateTime.to_iso8601(ready.claim_by)

    assert [%Event{type: "merge_queue_ready", data: data, change_request_number: number}] =
             queue_events(ctx)

    assert number == b.number

    assert data == %{
             "entry_id" => ready.id,
             "head" => sha(2),
             "target_branch" => "main",
             "claim_by" => claim_by
           }
  end

  test "concurrent advances promote one change request once", ctx do
    holder = mergeable(ctx, sha(1))
    b = mergeable(ctx, sha(2))
    c = mergeable(ctx, sha(3))

    {:ok, :created, lease} =
      unboxed(fn ->
        MergeLeases.acquire(holder, ctx.api_key, %{"head" => sha(1), "base" => sha(0)})
      end)

    {:ok, :created, _} = unboxed(join(ctx, b))
    {:ok, :created, _} = unboxed(join(ctx, c))

    # Free the slot without advancing, so the racers do the promotion.
    unboxed(fn ->
      Repo.update_all(from(l in Lease, where: l.id == ^lease.id),
        set: [state: "released", release_reason: "released"]
      )
    end)

    project_id = ctx.project.id
    Phoenix.PubSub.subscribe(GoodFlows.PubSub, ProjectEvents.topic(project_id))
    race(for _ <- 1..4, do: fn -> MergeQueue.advance(ctx.project.id, "main") end)
    assert_receive {:project_event, ^project_id}, 2_000

    assert [
             %Entry{state: "ready", change_request_id: b_id, promoted_at: %DateTime{}},
             %Entry{state: "waiting", promoted_at: nil}
           ] =
             entries(ctx, ~w(waiting ready))

    assert b_id == b.id
    assert [%Event{type: "merge_queue_ready", change_request_number: number}] = queue_events(ctx)
    assert number == b.number
  end

  test "a committed join that records no event tells the project's open pages", ctx do
    holder = mergeable(ctx, sha(1))
    b = mergeable(ctx, sha(2))

    {:ok, :created, _} =
      unboxed(fn ->
        MergeLeases.acquire(holder, ctx.api_key, %{"head" => sha(1), "base" => sha(0)})
      end)

    project_id = ctx.project.id
    Phoenix.PubSub.subscribe(GoodFlows.PubSub, MergeQueue.topic(project_id))

    {:ok, :created, _} = unboxed(join(ctx, b))
    assert_receive {:merge_queue_changed, ^project_id}, 2_000
    assert queue_events(ctx) == []

    {:ok, :existing, _} = unboxed(join(ctx, b))
    refute_receive {:merge_queue_changed, ^project_id}, 500
  end

  test "a turn that ends while the acquire waits for its locks is not claimed", ctx do
    a = mergeable(ctx, sha(1))
    b = mergeable(ctx, sha(2))
    c = mergeable(ctx, sha(3))

    {:ok, :created, lease} =
      unboxed(fn ->
        MergeLeases.acquire(a, ctx.api_key, %{"head" => sha(1), "base" => sha(0)})
      end)

    {:ok, :created, _} = unboxed(join(ctx, b))
    {:ok, :created, _} = unboxed(join(ctx, c))

    # A's lease passes expires_at unmarked, so B's acquire must lock A's row.
    past = DateTime.add(DateTime.utc_now(), -1, :second)

    unboxed(fn ->
      Repo.update_all(from(l in Lease, where: l.id == ^lease.id), set: [expires_at: past])
      MergeQueue.advance(ctx.project.id, "main")
    end)

    assert [%Entry{change_request_id: b_id} = ready] = entries(ctx, ~w(ready))
    assert b_id == b.id

    holder = hold_rows([a])

    acquiring =
      Task.async(fn ->
        unboxed(fn ->
          MergeLeases.acquire(b, ctx.api_key, %{"head" => sha(2), "base" => sha(0)})
        end)
      end)

    await_lock_wait()

    unboxed(fn ->
      Repo.update_all(from(e in Entry, where: e.id == ^ready.id),
        set: [claim_by: DateTime.utc_now()]
      )
    end)

    Process.sleep(10)
    release_rows(holder)

    assert {:error, {:coded_conflict, "slot_taken", %{next_change_request: next}}} =
             Task.await(acquiring, 10_000)

    assert next == c.number
    assert unboxed(fn -> Repo.all(from l in Lease, where: l.change_request_id == ^b.id) end) == []
  end

  test "advance rows never wait, so an end and a removal on one line cannot deadlock", ctx do
    project_id = ctx.project.id
    parent = self()

    attempt = fn steps ->
      Task.async(fn ->
        unboxed(fn ->
          try do
            Repo.transaction(steps)
          rescue
            error in Postgrex.Error -> {:error, error.postgres.code}
          end
        end)
      end)
    end

    # A release or merge: the advance row, then the event feed lock.
    ending =
      attempt.(fn ->
        MergeQueue.schedule(project_id, "main")
        send(parent, {:scheduled, self()})
        receive(do: (:go -> :ok))
        ProjectEvents.lock_feed(project_id)
      end)

    assert_receive {:scheduled, ending_pid}, 5_000

    # An advance: an event, then a removal that writes an advance row.
    removing =
      attempt.(fn ->
        ProjectEvents.lock_feed(project_id)
        send(parent, :feed_locked)
        MergeQueue.schedule(project_id, "main")
      end)

    assert_receive :feed_locked, 5_000
    send(ending_pid, :go)

    assert Task.await_many([ending, removing], 15_000) == [{:ok, :ok}, {:ok, :ok}]
    assert advance_rows(project_id) == 2
  end

  test "join returns the entry it made, not one made after it", ctx do
    d = mergeable(ctx, sha(1))
    b = mergeable(ctx, sha(2))
    {:ok, :created, %{state: "ready"}} = unboxed(join(ctx, d))

    # B's join commits, then its advance waits for D's row.
    holder = hold_rows([d])
    joining = Task.async(fn -> unboxed(join(ctx, b)) end)
    await_lock_wait()

    [%Entry{id: joined_id}] =
      entries(ctx, ~w(waiting)) |> Enum.filter(&(&1.change_request_id == b.id))

    # Meanwhile B moves to release/2 and joins that line. The move runs in
    # one transaction in its own process, so it leaves main's advance to
    # the sweep instead of waiting for it.
    b =
      unboxed_task(fn ->
        {:ok, b} =
          Repo.transaction(fn ->
            {:ok, b} =
              ChangeRequests.retarget(b, ctx.api_key, %{"target_branch" => "release/2"})

            facts = git_facts(sha(2), target: "release/2")
            {:ok, _, b} = ChangeRequests.report_git_facts(b, ctx.api_key, facts)
            b
          end)

        b
      end)

    assert {:ok, :created, %{target_branch: "release/2", entry_id: other}} =
             unboxed_task(fn ->
               MergeQueue.join(b, ctx.api_key, %{"head" => sha(2), "target_branch" => "release/2"})
             end)

    release_rows(holder)

    assert {:ok, :created, %{entry_id: ^joined_id, target_branch: "main"}} =
             Task.await(joining, 10_000)

    assert other != joined_id
  end

  test "a line whose advance fails does not stop the sweep", ctx do
    other = unboxed(fn -> project_fixture(ctx.account) end)
    stuck = mergeable(ctx, sha(1))
    holder = mergeable(ctx, sha(2), other)
    waiting = mergeable(ctx, sha(3), other)
    {:ok, :created, _} = unboxed(join(ctx, stuck))

    {:ok, :created, lease} =
      unboxed(fn ->
        MergeLeases.acquire(holder, ctx.api_key, %{"head" => sha(2), "base" => sha(0)})
      end)

    {:ok, :created, %{state: "waiting"}} = unboxed(join(ctx, waiting))

    # Free the other project's slot without advancing, so only the sweep does.
    unboxed(fn ->
      Repo.update_all(from(l in Lease, where: l.id == ^lease.id),
        set: [state: "released", release_reason: "released"]
      )
    end)

    rows = hold_rows([stuck])

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert with_lock_timeout(fn -> MergeQueue.sweep() end) == 1
      end)

    release_rows(rows)

    assert log =~ "merge queue advance of #{ctx.project.id} main failed"

    assert unboxed(fn -> Repo.get_by!(Entry, change_request_id: waiting.id) end).state ==
             "ready"
  end

  test "a release whose advance fails still answers ok and leaves the line to the sweep",
       ctx do
    holder = mergeable(ctx, sha(1))
    b = mergeable(ctx, sha(2))

    {:ok, :created, lease} =
      unboxed(fn ->
        MergeLeases.acquire(holder, ctx.api_key, %{"head" => sha(1), "base" => sha(0)})
      end)

    {:ok, :created, _} = unboxed(join(ctx, b))
    rows = hold_rows([b])

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert with_lock_timeout(fn ->
                 MergeLeases.release(ctx.project, ctx.api_key, lease.id)
               end) ==
                 :ok
      end)

    release_rows(rows)

    assert log =~ "merge queue advance of #{ctx.project.id} main failed"
    assert unboxed(fn -> Repo.get!(Lease, lease.id).state end) == "released"
    assert advance_rows(ctx.project.id) == 1
    assert [%Entry{state: "waiting"}] = entries(ctx, ~w(waiting ready))

    unboxed(fn -> MergeQueue.sweep() end)
    assert [%Entry{state: "ready"}] = entries(ctx, ~w(waiting ready))
    assert advance_rows(ctx.project.id) == 0
  end

  test "archiving waits for an advance in progress, and an advance waits for an unarchive",
       ctx do
    advance = hold_archive_lock(ctx.project.id, :shared)

    archiving =
      Task.async(fn -> unboxed(fn -> Projects.archive_project(ctx.account, ctx.project) end) end)

    await_lock_wait()
    refute unboxed(fn -> Projects.archived_id?(ctx.project.id) end)
    release_rows(advance)
    assert {:ok, %{archived_at: %DateTime{}}} = Task.await(archiving, 10_000)

    unarchive = hold_archive_lock(ctx.project.id, :exclusive)

    advancing =
      Task.async(fn -> unboxed(fn -> MergeQueue.advance(ctx.project.id, "main") end) end)

    await_lock_wait()
    refute Task.yield(advancing, 50)
    release_rows(unarchive)
    assert :ok = Task.await(advancing, 10_000)
  end
end
