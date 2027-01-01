defmodule GoodFlows.StoredChangeListSpeedTest do
  # The change list's filters and sorts, and board placements, at 10,000
  # changes in one project: each list query uses an index, and the median
  # of 5 calls stays under 100 ms.
  use GoodFlows.DataCase, async: false

  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.ChangeTags
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.Change

  @count 10_000
  @gap 4_294_967_296

  setup do
    account = account_fixture()
    owner = account_user_fixture(account, user_fixture(), :owner)
    member_user = user_fixture()
    member = account_user_fixture(account, member_user, :member)
    {api_key, _token} = api_key_fixture(owner, %{type: :private})
    project = project_fixture(account)
    {:ok, hot} = ChangeTags.create(project, api_key, %{"name" => "hot"})
    {:ok, common} = ChangeTags.create(project, api_key, %{"name" => "common"})
    now = DateTime.utc_now()

    rows =
      for i <- 1..@count do
        at = DateTime.add(now, -i, :second)

        %{
          id: Ecto.UUID.generate(),
          project_id: project.id,
          change_id: "c-#{i}",
          title: "c-#{i}",
          state: Enum.at(Change.states(), rem(i, 7)),
          priority: if(rem(i, 100) == 1, do: :urgent, else: :none),
          assignee_id: if(rem(i, 100) == 2, do: member.id),
          rank: i * @gap,
          listed_at: at,
          updated_at: at,
          inserted_at: at
        }
      end

    for chunk <- Enum.chunk_every(rows, 2_000), do: Repo.insert_all(Change, chunk)

    links =
      for %{id: id, change_id: "c-" <> n} <- rows, rem(String.to_integer(n), 100) == 3 do
        %{stored_change_id: Ecto.UUID.dump!(id), tag_id: Ecto.UUID.dump!(hot.id)}
      end

    # Every change also carries `common`, so the link table is large.
    common_links =
      for %{id: id} <- rows,
          do: %{stored_change_id: Ecto.UUID.dump!(id), tag_id: Ecto.UUID.dump!(common.id)}

    for chunk <- Enum.chunk_every(links ++ common_links, 5_000),
        do: Repo.insert_all("stored_change_tags", chunk)

    Repo.query!("ANALYZE stored_changes")
    Repo.query!("ANALYZE stored_change_tags")

    %{project: project, api_key: api_key, member: member_user}
  end

  defp median(fun) do
    times =
      for _ <- 1..5 do
        {micros, _result} = :timer.tc(fun)
        micros
      end

    times |> Enum.sort() |> Enum.at(2) |> div(1000)
  end

  @tag :slow
  test "every filter and sort uses an index and returns matching rows", ctx do
    check_list(ctx)
  end

  @tag :performance
  test "scenario 13: every filter and sort uses an index and answers in under 100 ms", ctx do
    check_list(ctx)
  end

  defp check_list(ctx) do
    cases = [
      {%{"state" => "backlog"}, &(&1.state == "backlog")},
      {%{"tag" => "hot"}, &(Enum.sort(Enum.map(&1.tags, fn t -> t.name end)) == ~w(common hot))},
      {%{"assignee" => ctx.member.email}, &(&1.assignee.user_id == ctx.member.id)},
      {%{"assignee" => "none"}, &(&1.assignee_id == nil)},
      {%{"priority" => "urgent"}, &(&1.priority == :urgent)},
      {%{"sort" => "updated"}, fn _change -> true end},
      {%{"sort" => "rank"}, fn _change -> true end},
      {%{"sort" => "priority"}, fn _change -> true end}
    ]

    for {params, matches?} <- cases do
      params = Map.put(params, "limit", "50")
      {sql, args} = StoredChanges.list_query(ctx.project, params)
      %{rows: plan} = Repo.query!("EXPLAIN " <> sql, args)
      plan = Enum.map_join(plan, "\n", &hd/1)
      assert plan =~ "Index", "#{inspect(params)}\n#{plan}"
      refute plan =~ "Seq Scan", "#{inspect(params)}\n#{plan}"

      {:ok, page} = StoredChanges.list(ctx.project, params)
      assert length(page.changes) == 50
      assert Enum.all?(page.changes, matches?), inspect(params)

      if ctx[:performance] do
        ms = median_list_time(ctx.project, params)
        assert ms < 100, "#{inspect(params)} took #{ms} ms"
      end
    end

    # Two tags, one on every change: reading that tag's links in full is
    # the cheapest plan, and the list is still fast.
    two_tags = %{"tag" => "hot,common", "limit" => "50"}
    {:ok, page} = StoredChanges.list(ctx.project, two_tags)
    assert length(page.changes) == 50
    assert Enum.all?(page.changes, &(length(&1.tags) == 2))

    if ctx[:performance] do
      assert median_list_time(ctx.project, two_tags) < 100
    end

    {:ok, page} = StoredChanges.list(ctx.project, %{"sort" => "priority", "limit" => "200"})
    assert page.changes |> Enum.take(100) |> Enum.all?(&(&1.priority == :urgent))
  end

  defp median_list_time(project, params) do
    median(fn -> StoredChanges.list(project, params) end)
  end

  @tag :performance
  test "scenario 13: placements at one spot stay under 100 ms after 1,000", ctx do
    place = fn id, neighbor ->
      {:ok, _change} =
        StoredChanges.update(ctx.project, ctx.api_key, id, %{"rank" => %{"before" => neighbor}})
    end

    first = fn ->
      {:ok, %{changes: [first]}} =
        StoredChanges.list(ctx.project, %{"sort" => "rank", "limit" => "1"})

      first.change_id
    end

    # Before the first change, alternating two changes, as the scenario does.
    for i <- 1..1_000, do: place.(if(rem(i, 2) == 0, do: "c-500", else: "c-501"), first.())

    ms =
      median(fn ->
        moved = if first.() == "c-500", do: "c-501", else: "c-500"
        place.(moved, first.())
      end)

    assert ms < 100, "a placement took #{ms} ms"

    {:ok, page} = StoredChanges.list(ctx.project, %{"sort" => "rank", "limit" => "200"})
    ids = Enum.map(page.changes, & &1.change_id)
    assert Enum.uniq(ids) == ids
    assert Enum.sort(Enum.take(ids, 2)) == ~w(c-500 c-501)

    # Between two fixed neighbours, which halves the gap each time and
    # renumbers the project when none is left.
    times =
      for i <- 1..1_000 do
        {micros, _} =
          :timer.tc(fn -> place.(if(rem(i, 2) == 0, do: "c-7", else: "c-8"), "c-5000") end)

        micros
      end

    assert times |> Enum.sort() |> Enum.at(500) |> div(1000) < 100

    ranks = Repo.all(from c in Change, where: c.project_id == ^ctx.project.id, select: c.rank)
    assert length(Enum.uniq(ranks)) == @count

    {:ok, page} = StoredChanges.list(ctx.project, %{"sort" => "rank", "limit" => "200"})
    ids = Enum.map(page.changes, & &1.change_id)
    assert Enum.uniq(ids) == ids
  end

  # add-change-board scenario 10: the board reads one page of each of its
  # six columns. Each column's query uses an index, alone and under a tag
  # filter: the proxy for the board's 1 second bar, which is not timed here.
  @tag :slow
  test "add-change-board scenario 10: every board column's query uses an index", ctx do
    columns =
      for(
        state <- ~w(backlog ready_for_human ready_for_agent in_progress in_review),
        do: {%{"state" => state, "sort" => "rank"}, []}
      ) ++ [{%{"sort" => "done"}, [sort: "done"]}]

    for {params, opts} <- columns, filter <- [%{}, %{"tag" => "hot"}] do
      params = params |> Map.merge(filter) |> Map.put("limit", "51")
      {sql, args} = StoredChanges.list_query(ctx.project, params)
      %{rows: plan} = Repo.query!("EXPLAIN " <> sql, args)
      plan = Enum.map_join(plan, "\n", &hd/1)
      assert plan =~ "Index", "#{inspect(params)}\n#{plan}"
      refute plan =~ "Seq Scan", "#{inspect(params)}\n#{plan}"

      {:ok, page} = StoredChanges.list(ctx.project, params, opts)
      assert length(page.changes) <= 51
    end

    {:ok, done} = StoredChanges.list(ctx.project, %{"limit" => "50"}, sort: "done")
    assert length(done.changes) == 50
    assert Enum.all?(done.changes, &(&1.state == "done"))
    times = Enum.map(done.changes, & &1.done_at)
    assert times == Enum.sort(times, {:desc, DateTime})
  end
end
