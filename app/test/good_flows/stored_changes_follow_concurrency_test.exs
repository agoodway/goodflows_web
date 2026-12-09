defmodule GoodFlows.StoredChangesFollowConcurrencyTest do
  # Concurrent change request events, pushes, start moves and abandons of
  # one change (drive-change-state-from-change-requests, scenario 6). Not
  # async and outside the SQL sandbox, like StoredChangesConcurrencyTest:
  # each racer needs its own connection for the locks to contend.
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
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.{Change, Follow, Transition, Version}

  setup do
    ctx =
      unboxed(fn ->
        user = user_fixture()
        {:ok, account} = Accounts.create_account(user, %{name: "Race #{System.unique_integer()}"})
        account_user = Accounts.get_account_user(user, account)
        {api_key, _token} = api_key_fixture(account_user, %{type: :private})
        api_key = Repo.preload(api_key, :account_user)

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
        Repo.delete_all(from c in Change, where: c.project_id == ^ctx.project.id)
        Repo.delete_all(from c in ChangeRequest, where: c.account_id == ^ctx.account.id)
        Repo.delete_all(from a in Account, where: a.id == ^ctx.account.id)
        Repo.delete_all(from u in User, where: u.id == ^ctx.user.id)
      end)
    end)

    ctx
  end

  defp unboxed(fun), do: Sandbox.unboxed_run(Repo, fun)

  defp race(funs) do
    parent = self()

    tasks =
      for fun <- funs do
        Task.async(fn ->
          send(parent, {:ready, self()})
          receive do: (:go -> unboxed(fun))
        end)
      end

    pids = for _ <- tasks, do: receive(do: ({:ready, pid} -> pid))
    Enum.each(pids, &send(&1, :go))
    Task.await_many(tasks, 10_000)
  end

  defp body(id, text, base) do
    %{
      "files" => %{
        "change.md" => "---\nformat: goodflows-change/2\nid: #{id}\n---\n#{text}\n",
        "qa-scenarios.md" =>
          "---\nformat: qa-scenarios/2\nsource: intent\nchange: \"#{id}\"\nspecs: uncommitted\n" <>
            "review: null\nscenarios:\n  - id: 1\n    name: \"Log in\"\n    priority: must\n---\n"
      },
      "source" => %{"commit" => nil, "branch" => nil, "dirty" => true},
      "base_version" => base
    }
  end

  # Creates `id` with version 1 and puts it in ready_for_agent approving
  # it, as the approving move would (the approver policy is not under test).
  defp approved!(ctx, id) do
    unboxed(fn ->
      {:ok, _} = StoredChanges.create(ctx.project, ctx.api_key, %{"id" => id, "title" => id})

      {:ok, :created, _, nil} =
        StoredChanges.push(ctx.project, ctx.api_key, id, body(id, "v1", 0))

      Repo.get_by!(Change, project_id: ctx.project.id, change_id: id)
      |> Ecto.Changeset.change(state: "ready_for_agent", approved_version: 1)
      |> Repo.update!()
    end)
  end

  defp change(ctx, id),
    do: unboxed(fn -> Repo.get_by!(Change, project_id: ctx.project.id, change_id: id) end)

  test "a start racing pushes: either the start wins and every push is locked, or a push wins",
       ctx do
    for round <- 1..3 do
      id = "race-#{round}"
      approved!(ctx, id)

      pushes =
        for i <- 1..5,
            do: fn -> StoredChanges.push(ctx.project, ctx.api_key, id, body(id, "p#{i}", 1)) end

      start = fn ->
        StoredChanges.move(ctx.project, ctx.api_key, id, %{"to" => "in_progress"})
      end

      [started | pushed] = race([start | pushes])
      stored = Enum.filter(pushed, &match?({:ok, :created, _, _}, &1))

      case started do
        {:ok, %Change{state: "in_progress"}} ->
          assert stored == []
          assert Enum.all?(pushed, &match?({:error, {:change_locked, "in_progress"}}, &1))

        {:error, {:transition_not_allowed, "ready_for_human", "in_progress"}} ->
          assert [_one] = stored
          assert change(ctx, id).state == "ready_for_human"
      end

      unboxed(fn ->
        change = Repo.get_by!(Change, project_id: ctx.project.id, change_id: id)

        started_at =
          Repo.one(
            from t in Transition,
              where: t.stored_change_id == ^change.id and t.to_state == "in_progress",
              select: max(t.inserted_at)
          )

        newest_push =
          Repo.one(
            from v in Version, where: v.stored_change_id == ^change.id, select: max(v.inserted_at)
          )

        if started_at, do: assert(DateTime.compare(newest_push, started_at) == :lt)
      end)
    end
  end

  defp needs_review!(ctx, id, branch, head) do
    unboxed(fn ->
      {:ok, cr} =
        ChangeRequests.create(ctx.account, ctx.project, ctx.api_key, %{
          "title" => "Build",
          "source_branch" => branch,
          "change_id" => id
        })

      {:ok, _, cr} = ChangeRequests.report_git_facts(cr, ctx.api_key, git_facts(head))

      question = %{
        "id" => "1",
        "text" => "Per IP or per key?",
        "options" => ["Per IP", "Per key"],
        "recommendation" => "Per key"
      }

      fm = front_matter(head, %{"questions" => [question]})
      {:ok, _, cr} = ChangeRequests.upload_claims(cr, ctx.api_key, claims(fm))
      {:ok, cr} = ChangeRequests.transition(cr, ctx.api_key, :ready)
      cr
    end)
  end

  defp implied(ctx, id) do
    unboxed(fn ->
      ChangeRequest
      |> where(project_id: ^ctx.project.id, change_id: ^id)
      |> Repo.all()
      |> Enum.map(fn cr ->
        verdict = ChangeRequests.verdict(cr)

        %{
          state: cr.state,
          verdict: verdict && Map.take(verdict, [:state, :reasons, :review]),
          answers: Review.current_answers(cr)
        }
      end)
      |> Follow.implied_state()
    end)
  end

  test "close, draft, an answer and an abandon at once leave the implied state", ctx do
    for round <- 1..4 do
      id = "race-two-#{round}"
      approved!(ctx, id)

      {:ok, _} =
        unboxed(fn ->
          StoredChanges.move(ctx.project, ctx.api_key, id, %{"to" => "in_progress"})
        end)

      a = needs_review!(ctx, id, "feat/a-#{round}", sha(100 + round))
      b = needs_review!(ctx, id, "feat/b-#{round}", sha(200 + round))
      assert change(ctx, id).state == "in_review"

      [item] = unboxed(fn -> Review.packet(a).items end)
      actor = Review.cli_actor(ctx.account_user, ctx.api_key)

      [_closed, _drafted, _answered, abandoned] =
        race([
          fn -> ChangeRequests.transition(a, ctx.api_key, :close) end,
          fn -> ChangeRequests.transition(b, ctx.api_key, :draft) end,
          fn ->
            Review.answer(a, actor, item.id, %{
              "head" => a.head,
              "answer" => "choose",
              "option" => "Per key"
            })
          end,
          fn -> StoredChanges.move(ctx.project, ctx.api_key, id, %{"to" => "abandoned"}) end
        ])

      final = change(ctx, id)

      case abandoned do
        {:ok, _} ->
          assert final.state == "abandoned"

          refute unboxed(fn ->
                   Repo.exists?(
                     from c in ChangeRequest,
                       where:
                         c.project_id == ^ctx.project.id and c.change_id == ^id and
                           c.state in ~w(draft open)
                   )
                 end)

        {:error, {:change_request_active, [_ | _]}} ->
          assert final.state == implied(ctx, id)
      end
    end
  end

  # Creates lock-3, lock-2 and lock-1 in that order, so the rank order and
  # the rows' order on disk are the reverse of the change id order, with no
  # room between lock-3 and lock-2. `setup` runs on each change in that
  # order after its ranks are set.
  defp reversed_changes!(ctx, setup) do
    ids = ~w(lock-3 lock-2 lock-1)

    for id <- ids do
      {:ok, _} =
        unboxed(fn ->
          StoredChanges.create(ctx.project, ctx.api_key, %{"id" => id, "title" => id})
        end)
    end

    unboxed(fn ->
      for {id, rank} <- Enum.zip(ids, [10, 11, 20]) do
        Repo.update_all(
          from(c in Change, where: c.project_id == ^ctx.project.id and c.change_id == ^id),
          set: [rank: rank]
        )
      end

      Enum.each(ids, setup)
    end)
  end

  # A change request transaction holds lock-1 (the lowest change id) while
  # `racer` runs until it waits on a row lock, then locks lock-1 and lock-2
  # as `Follow.lock/2` does. Returns `racer`'s and the transaction's results,
  # `{:raised, error}` for either that raised (a deadlock aborts one).
  defp against_follow_lock(ctx, racer) do
    parent = self()

    racing =
      Task.async(fn ->
        rescued(fn ->
          send(parent, {:backend, Repo.query!("SELECT pg_backend_pid()").rows})
          receive do: (:go -> racer.())
        end)
      end)

    following = Task.async(fn -> rescued(fn -> hold_then_lock_two(ctx, parent) end) end)

    [[backend]] = receive(do: ({:backend, rows} -> rows))
    receive do: (:holding -> :ok)
    send(racing.pid, :go)
    wait_on_lock(backend, 500)
    send(following.pid, :go)
    Task.await_many([racing, following], 15_000)
  end

  defp rescued(fun) do
    unboxed(fun)
  rescue
    error -> {:raised, error}
  end

  defp hold_then_lock_two(ctx, parent) do
    Repo.transaction(fn ->
      Follow.lock(ctx.project.id, ["lock-1"])
      send(parent, :holding)
      receive do: (:go -> Follow.lock(ctx.project.id, ["lock-1", "lock-2"]))
    end)
  end

  defp wait_on_lock(_backend, 0), do: flunk("the racer never waited on a lock")

  defp wait_on_lock(backend, tries) do
    query = "SELECT wait_event_type FROM pg_stat_activity WHERE pid = $1"

    case unboxed(fn -> Repo.query!(query, [backend]).rows end) do
      [["Lock"]] ->
        :ok

      _running ->
        Process.sleep(10)
        wait_on_lock(backend, tries - 1)
    end
  end

  test "a renumbering placement and a lock of several changes both commit", ctx do
    reversed_changes!(ctx, fn _id -> :ok end)

    place = fn ->
      StoredChanges.update(ctx.project, ctx.api_key, "lock-1", %{"rank" => %{"after" => "lock-3"}})
    end

    assert [{:ok, %Change{}}, {:ok, :ok}] = against_follow_lock(ctx, place)

    order =
      unboxed(fn ->
        Repo.all(
          from c in Change,
            where: c.project_id == ^ctx.project.id,
            order_by: c.rank,
            select: c.change_id
        )
      end)

    assert order == ~w(lock-3 lock-1 lock-2)
  end

  test "unassigning a removed member and a lock of several changes both commit", ctx do
    reversed_changes!(ctx, fn id ->
      {:ok, _} =
        StoredChanges.update(ctx.project, ctx.api_key, id, %{"assignee" => ctx.user.email})
    end)

    unassign = fn ->
      Repo.transaction(fn -> StoredChanges.unassign_member(ctx.account_user) end)
    end

    assert [{:ok, [_, _, _]}, {:ok, :ok}] = against_follow_lock(ctx, unassign)

    assert unboxed(fn ->
             Repo.all(
               from c in Change, where: c.project_id == ^ctx.project.id, select: c.assignee_id
             )
           end) == [nil, nil, nil]
  end
end
