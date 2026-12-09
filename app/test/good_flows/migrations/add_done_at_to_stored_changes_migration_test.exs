defmodule GoodFlows.Migrations.AddDoneAtToStoredChangesMigrationTest do
  # The Done column's order for changes already in done (add-change-board
  # D23): the newest recorded move into done, else the latest push time,
  # else the creation time. Migrates inside the sandbox transaction.
  use GoodFlows.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures

  alias Ecto.Migrator
  alias GoodFlows.StoredChanges.Change

  @version 20_261_209_120_000
  @migration GoodFlows.Repo.Migrations.AddDoneAtToStoredChanges

  setup_all do
    unless Code.ensure_loaded?(@migration),
      do:
        Code.require_file(
          "#{@version}_add_done_at_to_stored_changes.exs",
          Migrator.migrations_path(Repo)
        )

    :ok
  end

  defp run(direction) do
    Migrator.run(Repo, [{@version, @migration}], direction,
      to: @version,
      log: false,
      migration_lock: false
    )
  end

  defp insert!(project, change_id, state, pushed_at, created_at) do
    id = Ecto.UUID.generate()

    {1, _} =
      Repo.insert_all("stored_changes", [
        %{
          id: Ecto.UUID.dump!(id),
          project_id: Ecto.UUID.dump!(project.id),
          change_id: change_id,
          title: change_id,
          state: state,
          last_pushed_at: pushed_at,
          listed_at: created_at,
          updated_at: created_at,
          inserted_at: created_at
        }
      ])

    id
  end

  test "changes in done get their done time; later moves into and out of done stamp it" do
    project = project_fixture(account_fixture())
    t = fn seconds -> DateTime.add(~U[2026-12-01 12:00:00.000000Z], seconds, :second) end
    assert run(:down) == [@version]

    moved = insert!(project, "moved", "done", t.(10), t.(0))

    Repo.insert_all("stored_change_transitions", [
      %{
        stored_change_id: Ecto.UUID.dump!(moved),
        from_state: "in_review",
        to_state: "done",
        cause: "change_request",
        inserted_at: t.(500)
      }
    ])

    insert!(project, "pushed", "done", t.(300), t.(0))
    insert!(project, "created", "done", nil, t.(200))
    insert!(project, "open", "backlog", nil, t.(100))

    assert run(:up) == [@version]

    done_at = fn id -> Repo.get_by!(Change, project_id: project.id, change_id: id).done_at end

    assert {done_at.("moved"), done_at.("pushed"), done_at.("created"), done_at.("open")} ==
             {t.(500), t.(300), t.(200), nil}

    Repo.update_all(from(c in Change, where: c.change_id == "open"), set: [state: "done"])
    assert %DateTime{} = done_at.("open")
    Repo.update_all(from(c in Change, where: c.change_id == "open"), set: [state: "abandoned"])
    assert done_at.("open") == nil
  end
end
