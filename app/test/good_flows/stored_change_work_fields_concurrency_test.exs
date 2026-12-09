defmodule GoodFlows.StoredChangeWorkFieldsConcurrencyTest do
  # Field edits, board placements, tag deletes and member removals racing
  # each other. Not async and outside the SQL sandbox, so each racer has its
  # own connection and the locks really contend. Rows are committed and
  # deleted in on_exit.
  use ExUnit.Case, async: false

  import Ecto.Query
  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures

  alias Ecto.Adapters.SQL.Sandbox
  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.{Account, AccountUser, User}
  alias GoodFlows.ChangeTags
  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Repo
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.Change

  setup do
    ctx =
      unboxed(fn ->
        user = user_fixture()
        {:ok, account} = Accounts.create_account(user, %{name: "Work #{System.unique_integer()}"})
        account_user = Accounts.get_account_user(user, account)
        {api_key, _token} = api_key_fixture(account_user, %{type: :private})
        %{account: account, user: user, api_key: api_key, project: project_fixture(account)}
      end)

    on_exit(fn ->
      unboxed(fn ->
        Repo.delete_all(from c in Change, where: c.project_id == ^ctx.project.id)

        user_ids =
          Repo.all(
            from u in User,
              where: u.id == ^ctx.user.id or like(u.email, "work-race-%"),
              select: u.id
          )

        account_ids =
          Repo.all(
            from au in AccountUser,
              where: au.user_id in ^user_ids or au.account_id == ^ctx.account.id,
              select: au.account_id
          )

        Repo.delete_all(from a in Account, where: a.id in ^[ctx.account.id | account_ids])
        Repo.delete_all(from u in User, where: u.id in ^user_ids)
      end)
    end)

    ctx
  end

  defp unboxed(fun), do: Sandbox.unboxed_run(Repo, fun)

  # A member of the account, deleted in on_exit by its email prefix even
  # after a test removed it from the account.
  defp member!(ctx) do
    unboxed(fn ->
      user = user_fixture(%{email: "work-race-#{System.unique_integer([:positive])}@example.com"})
      account_user_fixture(ctx.account, user, :member)
      user
    end)
  end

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
    Task.await_many(tasks, 30_000)
  end

  # The data of the project's `change_updated` events that set or clear an
  # assignee, oldest first.
  defp assignee_events(ctx) do
    unboxed(fn ->
      Repo.all(
        from e in Event,
          where:
            e.project_id == ^ctx.project.id and e.type == "change_updated" and
              fragment("? \\? 'assignee'", e.data),
          order_by: e.id,
          select: e.data
      )
    end)
  end

  defp create!(ctx, id) do
    {:ok, _change} =
      unboxed(fn ->
        StoredChanges.create(ctx.project, ctx.api_key, %{"id" => id, "title" => id})
      end)
  end

  defp edit(ctx, id, body), do: StoredChanges.update(ctx.project, ctx.api_key, id, body)

  defp read(ctx, id), do: unboxed(fn -> StoredChanges.get(ctx.project, id) end) |> elem(1)

  defp rank_order(ctx) do
    unboxed(fn ->
      Repo.all(
        from c in Change,
          where: c.project_id == ^ctx.project.id,
          order_by: c.rank,
          select: c.change_id
      )
    end)
  end

  test "scenario 9: concurrent edits of different fields both stick", ctx do
    for round <- 1..5 do
      id = "f-#{round}"
      create!(ctx, id)

      assert [{:ok, _}, {:ok, _}] =
               race([
                 fn -> edit(ctx, id, %{"priority" => "urgent"}) end,
                 fn -> edit(ctx, id, %{"title" => "Both stick"}) end
               ])

      assert %{priority: :urgent, title: "Both stick"} = read(ctx, id).change
    end
  end

  test "scenario 9: concurrent placements never share or lose a place", ctx do
    for n <- 1..10, do: create!(ctx, "r-#{n}")

    results =
      race(for n <- 2..10, do: fn -> edit(ctx, "r-#{n}", %{"rank" => %{"before" => "r-1"}}) end)

    assert Enum.all?(results, &match?({:ok, %Change{}}, &1))

    order = rank_order(ctx)
    assert Enum.sort(order) == Enum.sort(for n <- 1..10, do: "r-#{n}")
    assert List.last(order) == "r-1"

    ranks =
      unboxed(fn ->
        Repo.all(from c in Change, where: c.project_id == ^ctx.project.id, select: c.rank)
      end)

    assert length(Enum.uniq(ranks)) == 10
  end

  test "a placement lands next to a neighbour another placement just moved", ctx do
    for id <- ~w(a b c n z), do: create!(ctx, id)

    for _round <- 1..5 do
      start = rank_order(ctx)

      assert [{:ok, _}, {:ok, _}] =
               race([
                 fn -> edit(ctx, "a", %{"rank" => %{"before" => "n"}}) end,
                 fn -> edit(ctx, "n", %{"rank" => %{"after" => "z"}}) end
               ])

      # Either placement may take effect first, and each lands next to its
      # neighbour as that neighbour stands then.
      a_first = start |> place("a", :before, "n") |> place("n", :after, "z")
      n_first = start |> place("n", :after, "z") |> place("a", :before, "n")
      assert rank_order(ctx) in [a_first, n_first]

      unboxed(fn -> edit(ctx, "n", %{"rank" => %{"before" => "b"}}) end)
    end
  end

  defp place(order, id, side, neighbor) do
    rest = List.delete(order, id)
    index = Enum.find_index(rest, &(&1 == neighbor))
    List.insert_at(rest, if(side == :before, do: index, else: index + 1), id)
  end

  test "creates racing placements each land last or where placed", ctx do
    create!(ctx, "anchor")

    results =
      race(
        for(
          n <- 1..5,
          do: fn ->
            StoredChanges.create(ctx.project, ctx.api_key, %{"id" => "new-#{n}", "title" => "t"})
          end
        ) ++
          [fn -> edit(ctx, "anchor", %{"rank" => %{"after" => "anchor"}}) end]
      )

    assert Enum.count(results, &match?({:ok, %Change{}}, &1)) == 5
    order = rank_order(ctx)
    assert hd(order) == "anchor"
    assert length(order) == 6
  end

  test "scenario 9: a tag delete and a PATCH adding that tag never leave a link", ctx do
    create!(ctx, "f-3")

    for round <- 1..5 do
      name = "race-#{round}"

      {:ok, _tag} =
        unboxed(fn -> ChangeTags.create(ctx.project, ctx.api_key, %{"name" => name}) end)

      [patched, deleted] =
        race([
          fn -> edit(ctx, "f-3", %{"tags" => [name]}) end,
          fn -> ChangeTags.delete(ctx.project, ctx.api_key, name) end
        ])

      assert deleted == :ok
      assert match?({:ok, %Change{}}, patched) or patched == {:error, {:unknown_tag, [name]}}
      assert read(ctx, "f-3").change.tags == []
      assert unboxed(fn -> ChangeTags.list(ctx.project) end) == []
    end

    links =
      unboxed(fn ->
        Repo.aggregate(
          from(l in "stored_change_tags",
            join: c in Change,
            on: c.id == l.stored_change_id,
            where: c.project_id == ^ctx.project.id
          ),
          :count
        )
      end)

    assert links == 0
  end

  describe "removing a member" do
    test "unassigns every change assigned to them and sets its updated_at", ctx do
      member = member!(ctx)
      create!(ctx, "mine")
      create!(ctx, "kept")

      {:ok, assigned} = unboxed(fn -> edit(ctx, "mine", %{"assignee" => member.email}) end)
      {:ok, _} = unboxed(fn -> edit(ctx, "kept", %{"assignee" => ctx.user.email}) end)

      assert {:ok, _removed} =
               unboxed(fn -> Accounts.remove_user_from_account(ctx.account, member) end)

      mine = read(ctx, "mine").change
      assert mine.assignee_id == nil
      assert DateTime.after?(mine.updated_at, assigned.updated_at)
      assert read(ctx, "kept").change.assignee.user_id == ctx.user.id

      assert [%{"change_id" => "mine", "assignee" => nil}] =
               ctx |> assignee_events() |> Enum.drop(2)

      assert {:error, :unknown_assignee} =
               unboxed(fn -> edit(ctx, "mine", %{"assignee" => member.email}) end)

      assert {:error, :not_found} =
               unboxed(fn -> Accounts.remove_user_from_account(ctx.account, member) end)
    end

    test "a removal racing an assignment never leaves the change assigned", ctx do
      create!(ctx, "contested")

      for _round <- 1..8 do
        member = member!(ctx)

        [assigned, removed] =
          race([
            fn -> edit(ctx, "contested", %{"assignee" => member.email}) end,
            fn -> Accounts.remove_user_from_account(ctx.account, member) end
          ])

        assert {:ok, _} = removed
        change = read(ctx, "contested").change
        assert change.assignee_id == nil

        case assigned do
          # The removal came second and unassigned the change itself, with
          # its event, after the assignment's event.
          {:ok, edited} ->
            assert DateTime.after?(change.updated_at, edited.updated_at)

            assert [%{"assignee" => assignee}, %{"assignee" => nil}] =
                     ctx |> assignee_events() |> Enum.take(-2)

            assert assignee == member.id

          {:error, :unknown_assignee} ->
            :ok
        end
      end
    end
  end
end
