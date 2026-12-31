defmodule GoodFlows.CodeReviewsConcurrencyTest do
  # Not async and outside the SQL sandbox: each racer needs its own
  # connection, or the locks would never contend. Rows are committed and
  # the account (cascading to its project) is deleted in on_exit.
  use ExUnit.Case, async: false

  import Ecto.Query
  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures, only: [sha: 1]
  import GoodFlows.CodeReviewFixtures, only: [code_review: 1]
  import GoodFlows.SpryFixtures
  import GoodFlows.StoredChangeFixtures, only: [approved_change!: 3]

  alias Ecto.Adapters.SQL.Sandbox
  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.{Account, User}
  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.CodeReviews
  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.StoredChanges.{Change, Follow}

  setup do
    ctx =
      unboxed(fn ->
        user = user_fixture()

        {:ok, account} =
          Accounts.create_account(user, %{name: "Reviews #{System.unique_integer()}"})

        membership = Accounts.get_account_user(user, account)
        {key, _token} = api_key_fixture(membership, %{type: :private})
        body = %{"title" => "t", "source_branch" => "b", "target_branch" => "main"}
        project = project_fixture(account)
        {:ok, cr} = ChangeRequests.create(account, project, key, body)

        %{
          account: account,
          project: project,
          user: user,
          cr: cr,
          key: key,
          actor: Review.cli_actor(membership, key)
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

  # Runs `funs` at once, each on its own connection. The change request's
  # row is held until every one of them waits for a lock, so they all began
  # before any could finish.
  defp race(ctx, funs) do
    parent = self()
    holder = Task.async(fn -> unboxed(fn -> hold(parent, ctx.cr.id) end) end)
    assert_receive :held, 5_000
    tasks = for fun <- funs, do: Task.async(fn -> unboxed(fun) end)
    await_lock_waits(length(funs))
    send(holder.pid, :release)
    Task.await(holder, 10_000)
    Task.await_many(tasks, 30_000)
  end

  defp hold(parent, id) do
    Repo.transaction(fn ->
      Repo.one!(from c in ChangeRequest, where: c.id == ^id, lock: "FOR UPDATE")
      send(parent, :held)
      receive(do: (:release -> :ok))
    end)
  end

  defp await_lock_waits(count, tries \\ 500) do
    %{rows: [[waiting]]} =
      unboxed(fn ->
        Repo.query!(
          "SELECT count(*) FROM pg_stat_activity " <>
            "WHERE datname = current_database() AND wait_event_type = 'Lock'"
        )
      end)

    cond do
      waiting >= count ->
        :ok

      tries == 0 ->
        flunk("#{waiting} of #{count} connections waited on a lock")

      true ->
        Process.sleep(10)
        await_lock_waits(count, tries - 1)
    end
  end

  defp post(ctx, review), do: fn -> CodeReviews.post(ctx.cr, ctx.actor, review) end
  defp stored(ctx), do: unboxed(fn -> CodeReviews.list(ctx.cr) end)

  test "the same review posted 5 times at once is stored once", ctx do
    results = race(ctx, List.duplicate(post(ctx, code_review(sha(1))), 5))

    assert results |> Enum.map(&elem(&1, 1)) |> Enum.frequencies() == %{created: 1, existing: 4}
    assert [id] = results |> Enum.map(&elem(&1, 2).id) |> Enum.uniq()
    assert [%{id: ^id}] = stored(ctx)

    events = from e in Event, where: e.project_id == ^ctx.cr.project_id
    posted = where(events, type: "code_review_posted")
    assert unboxed(fn -> Repo.aggregate(posted, :count) end) == 1
  end

  test "different reviews posted at once stop at 100", ctx do
    unboxed(fn ->
      for _n <- 1..99, do: {:ok, :created, _} = post(ctx, code_review(sha(1))).()
    end)

    results = race(ctx, for(_n <- 1..5, do: post(ctx, code_review(sha(1)))))

    assert Enum.count(results, &match?({:ok, :created, _}, &1)) == 1
    assert Enum.count(results, &(&1 == {:error, :code_review_limit})) == 4
    assert length(stored(ctx)) == 100
  end

  defp move_head(ctx, head) do
    query = from c in ChangeRequest, where: c.id == ^ctx.cr.id
    {1, _rows} = Repo.update_all(query, set: [head: head])
  end

  test "reads finish with the committed head while a new one is being stored", ctx do
    review = code_review(sha(1))

    unboxed(fn ->
      move_head(ctx, sha(1))
      {:ok, :created, _review} = post(ctx, review).()
    end)

    parent = self()

    store_head = fn ->
      Repo.one!(from c in ChangeRequest, where: c.id == ^ctx.cr.id, lock: "FOR UPDATE")
      move_head(ctx, sha(2))
      send(parent, :stored)
      receive(do: (:commit -> :ok))
    end

    storing = Task.async(fn -> unboxed(fn -> Repo.transaction(store_head) end) end)
    assert_receive :stored, 5_000

    read = fn ->
      {CodeReviews.list(ctx.cr), CodeReviews.get(ctx.cr, review["review_id"])}
    end

    assert {[%{covers_head: true}], {:ok, %{covers_head: true}}} =
             Task.await(Task.async(fn -> unboxed(read) end), 5_000)

    send(storing.pid, :commit)
    Task.await(storing, 10_000)

    assert {[%{covers_head: false}], {:ok, %{covers_head: false}}} = unboxed(read)
  end

  test "the reviews and the head they are compared with are of the same moment", ctx do
    unboxed(fn ->
      move_head(ctx, sha(1))
      {:ok, :created, _review} = post(ctx, code_review(sha(1))).()
    end)

    reader = self()
    ref = make_ref()

    # Commits a new head and a review of it right after the reader's first query.
    store = fn _event, _measurements, _metadata, _config ->
      if self() == reader and Process.put(ref, :stored) == nil do
        fn ->
          unboxed(fn ->
            move_head(ctx, sha(2))
            {:ok, :created, _review} = post(ctx, code_review(sha(2))).()
          end)
        end
        |> Task.async()
        |> Task.await()
      end
    end

    :telemetry.attach(ref, [:good_flows, :repo, :query], store, nil)
    on_exit(fn -> :telemetry.detach(ref) end)

    [first, second] = [sha(1), sha(2)]
    read = fn -> CodeReviews.list(ctx.cr) end

    assert [%{commit: ^first, covers_head: true}] = unboxed(read)

    assert [%{commit: ^second, covers_head: true}, %{commit: ^first, covers_head: false}] =
             unboxed(read)
  end

  # Every transaction locks the linked change before it records an event. A
  # post that recorded first would hold the event feed the other one needs
  # while it waits for the change the other one holds.
  test "a review posts while another change request of the same change closes", ctx do
    [cr, sibling] =
      unboxed(fn ->
        approved_change!(ctx.project, ctx.key, "shared")

        for branch <- ["one", "two"] do
          body = %{"title" => "t", "source_branch" => branch, "change_id" => "shared"}
          {:ok, cr} = ChangeRequests.create(ctx.account, ctx.project, ctx.key, body)
          cr
        end
      end)

    ctx = %{ctx | cr: cr}
    parent = self()

    close = fn ->
      Repo.one!(from c in ChangeRequest, where: c.id == ^sibling.id, lock: "FOR UPDATE")
      Follow.lock(ctx.project.id, [sibling])
      send(parent, :locked)
      receive(do: (:close -> :ok))
      ChangeRequests.transition(sibling, ctx.key, :close)
    end

    closing = Task.async(fn -> unboxed(fn -> Repo.transaction(close) end) end)
    assert_receive :locked, 5_000
    posting = Task.async(fn -> unboxed(post(ctx, code_review(sha(1)))) end)
    await_lock_waits(1)
    send(closing.pid, :close)

    assert {:ok, {:ok, %{state: "closed"}}} = Task.await(closing, 10_000)
    assert {:ok, :created, _review} = Task.await(posting, 10_000)
    assert [_review] = stored(ctx)
  end

  test "a review posted while the change request closes is refused", ctx do
    parent = self()

    close = fn ->
      {:ok, _closed} = ChangeRequests.transition(ctx.cr, ctx.key, :close)
      send(parent, :closed)
      receive(do: (:commit -> :ok))
    end

    closing = Task.async(fn -> unboxed(fn -> Repo.transaction(close) end) end)
    assert_receive :closed, 5_000
    posting = Task.async(fn -> unboxed(post(ctx, code_review(sha(1)))) end)
    await_lock_waits(1)
    send(closing.pid, :commit)
    Task.await(closing, 10_000)

    assert Task.await(posting, 10_000) == {:error, {:change_request_not_active, "closed"}}
    assert stored(ctx) == []
  end
end
