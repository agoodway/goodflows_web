defmodule GoodFlows.StoredChanges.DoneListTest do
  # The board's Done column (add-change-board, sort "done"): paging with
  # next_cursor returns every done change once, newest done_at first, then
  # change id, also across changes that share one done_at.
  use GoodFlows.DataCase, async: true

  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.Change

  test "next_cursor pages through Done in done_at desc, change_id asc order" do
    project = project_fixture(account_fixture())
    now = DateTime.utc_now()

    # Every fifth change shares its done_at with the four after it.
    done =
      for i <- 1..205 do
        %{
          id: Ecto.UUID.generate(),
          change_id: "d-#{String.pad_leading("#{i}", 3, "0")}",
          done_at: DateTime.add(now, -div(i, 5), :second)
        }
      end

    others = for i <- 1..3, do: %{id: Ecto.UUID.generate(), change_id: "open-#{i}"}

    rows =
      for {{row, state}, i} <-
            Enum.with_index(Enum.map(done, &{&1, "done"}) ++ Enum.map(others, &{&1, "backlog"})) do
        %{
          id: row.id,
          project_id: project.id,
          change_id: row.change_id,
          title: row.change_id,
          state: state,
          priority: :none,
          rank: i * 1_000,
          listed_at: now,
          updated_at: now,
          inserted_at: now
        }
      end

    Repo.insert_all(Change, rows)

    for %{id: id, done_at: at} <- done,
        do: Repo.update_all(from(c in Change, where: c.id == ^id), set: [done_at: at])

    expected =
      done
      |> Enum.sort_by(&{-DateTime.to_unix(&1.done_at, :microsecond), &1.change_id})
      |> Enum.map(& &1.change_id)

    assert page_through(project, nil, []) == expected
  end

  defp page_through(project, cursor, acc) do
    params = %{"limit" => "50"}
    params = if cursor, do: Map.put(params, "cursor", cursor), else: params
    {:ok, page} = StoredChanges.list(project, params, sort: "done")
    acc = acc ++ Enum.map(page.changes, & &1.change_id)

    if page.next_cursor,
      do: page_through(project, page.next_cursor, acc),
      else: acc
  end
end
