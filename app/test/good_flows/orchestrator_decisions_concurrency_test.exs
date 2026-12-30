defmodule GoodFlows.OrchestratorDecisionsConcurrencyTest do
  # Not async and outside the SQL sandbox: each racer needs its own
  # connection, or the locks would never contend. Rows are committed and
  # the account (cascading to its project) is deleted in on_exit.
  use ExUnit.Case, async: false

  import Ecto.Query
  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures

  alias Ecto.Adapters.SQL.Sandbox
  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.{Account, User}
  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.OrchestratorDecisions
  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.ReviewPolicies

  setup do
    ctx =
      unboxed(fn ->
        owner = user_fixture()
        bot = user_fixture()

        {:ok, account} =
          Accounts.create_account(owner, %{name: "Decisions #{System.unique_integer()}"})

        owner_membership = Accounts.get_account_user(owner, account)
        {owner_key, _token} = api_key_fixture(owner_membership, %{type: :private})
        bot_membership = account_user_fixture(account, bot, :member)
        {bot_key, _token} = api_key_fixture(bot_membership, %{type: :private})
        project = project_fixture(account)

        {:ok, :created, _version} =
          ReviewPolicies.write(project, owner_membership, owner_key, %{
            "previous_version" => 0,
            "policy" => %{
              "format" => "review-policy/1",
              "orchestrator" => %{"user_id" => bot.id, "merge" => "any"}
            }
          })

        {:ok, cr} =
          ChangeRequests.create(account, project, owner_key, %{
            "title" => "t",
            "source_branch" => "b",
            "target_branch" => "main"
          })

        %{
          account: account,
          users: [owner.id, bot.id],
          cr: cr,
          owner_key: owner_key,
          owner: Review.cli_actor(owner_membership, owner_key),
          bot: Review.cli_actor(bot_membership, bot_key)
        }
      end)

    on_exit(fn ->
      unboxed(fn ->
        Repo.delete_all(from c in ChangeRequest, where: c.account_id == ^ctx.account.id)
        Repo.delete_all(from a in Account, where: a.id == ^ctx.account.id)
        Repo.delete_all(from u in User, where: u.id in ^ctx.users)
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

  defp ask(ctx, text),
    do: fn -> OrchestratorDecisions.ask(ctx.cr, ctx.owner, %{"question" => text}) end

  defp questions(ctx), do: unboxed(fn -> OrchestratorDecisions.questions(ctx.cr) end)

  defp event_count(ctx, type) do
    events = from e in Event, where: e.project_id == ^ctx.cr.project_id and e.type == ^type
    unboxed(fn -> Repo.aggregate(events, :count) end)
  end

  test "of two different answers sent at once exactly one is stored", ctx do
    {:ok, :created, question} =
      unboxed(fn ->
        OrchestratorDecisions.ask(ctx.cr, ctx.owner, %{"question" => "Q", "risk" => "ordinary"})
      end)

    answer = fn actor, text ->
      fn ->
        OrchestratorDecisions.answer(ctx.cr, actor, question.id, %{"answer" => text})
      end
    end

    results = race(ctx, [answer.(ctx.owner, "Yes"), answer.(ctx.bot, "No")])

    assert [{:ok, :created, stored}] = Enum.filter(results, &match?({:ok, _, _}, &1))
    assert [{:error, :already_answered}] = Enum.filter(results, &match?({:error, _}, &1))
    assert [current] = questions(ctx)
    assert {current.answer, current.by_orchestrator} == {stored.answer, stored.by_orchestrator}
    assert {current.answer, current.by_orchestrator} in [{"Yes", false}, {"No", true}]
    assert event_count(ctx, "question_answered") == 1
  end

  test "the same answer sent twice at once is stored once", ctx do
    {:ok, :created, question} = unboxed(ask(ctx, "Q"))

    answer = fn ->
      OrchestratorDecisions.answer(ctx.cr, ctx.owner, question.id, %{"answer" => "Yes"})
    end

    results = race(ctx, [answer, answer])
    assert results |> Enum.map(&elem(&1, 1)) |> Enum.sort() == [:created, :existing]
    assert [_one] = results |> Enum.map(&elem(&1, 2).answered_at) |> Enum.uniq()
    assert event_count(ctx, "question_answered") == 1
  end

  test "the same question posted at once is stored once", ctx do
    results = race(ctx, List.duplicate(ask(ctx, "Same?"), 4))

    assert results |> Enum.map(&elem(&1, 1)) |> Enum.sort() ==
             [:created, :existing, :existing, :existing]

    assert [id] = results |> Enum.map(&elem(&1, 2).id) |> Enum.uniq()
    assert [%{id: ^id}] = questions(ctx)
    assert event_count(ctx, "question_asked") == 1
  end

  test "different questions posted at once stop at 200", ctx do
    unboxed(fn -> for n <- 1..198, do: {:ok, :created, _} = ask(ctx, "Q#{n}").() end)

    results = race(ctx, for(n <- 1..4, do: ask(ctx, "Late #{n}")))

    assert Enum.count(results, &match?({:ok, :created, _}, &1)) == 2
    assert Enum.count(results, &(&1 == {:error, :too_many_questions})) == 2
    assert length(questions(ctx)) == 200
  end

  test "a merge approval posted twice at once is stored once", ctx do
    approve = fn -> OrchestratorDecisions.approve_merge(ctx.cr, ctx.bot, %{}) end

    results = race(ctx, [approve, approve])
    assert results |> Enum.map(&elem(&1, 1)) |> Enum.sort() == [:created, :existing]
    assert [_id] = results |> Enum.map(&elem(&1, 2).id) |> Enum.uniq()
    assert event_count(ctx, "merge_approved") == 1
  end

  test "a question posted while the change request closes is refused", ctx do
    parent = self()

    close = fn ->
      {:ok, _closed} = ChangeRequests.transition(ctx.cr, ctx.owner_key, :close)
      send(parent, :closed)
      receive(do: (:commit -> :ok))
    end

    closing = Task.async(fn -> unboxed(fn -> Repo.transaction(close) end) end)
    assert_receive :closed, 5_000
    asking = Task.async(fn -> unboxed(ask(ctx, "Late?")) end)
    await_lock_waits(1)
    send(closing.pid, :commit)
    Task.await(closing, 10_000)

    assert Task.await(asking, 10_000) == {:error, {:decisions_closed, "closed"}}
    assert questions(ctx) == []
  end
end
