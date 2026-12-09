defmodule GoodFlows.Migrations.AddWorkFieldsToStoredChangesMigrationTest do
  # Migrates inside the sandbox transaction, like the other migration tests;
  # the sandbox rollback restores the migrated state.
  use GoodFlows.DataCase, async: false

  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures

  alias Ecto.Migrator
  alias GoodFlows.StoredChanges

  @version 20_261_208_220_000
  @migration GoodFlows.Repo.Migrations.AddWorkFieldsToStoredChanges

  setup_all do
    unless Code.ensure_loaded?(@migration) do
      Code.require_file(
        "#{@version}_add_work_fields_to_stored_changes.exs",
        Migrator.migrations_path(Repo)
      )
    end

    :ok
  end

  # `migration_lock: false`: the lock would hold the shared sandbox
  # connection in this process while the migrator's task waits for it.
  defp migrate(direction) do
    Migrator.run(Repo, [{@version, @migration}], direction,
      to: @version,
      log: false,
      migration_lock: false
    )
  end

  defp insert_change(project, change_id, created, pushed) do
    id = Ecto.UUID.generate()

    {1, _} =
      Repo.insert_all("stored_changes", [
        %{
          id: Ecto.UUID.dump!(id),
          project_id: Ecto.UUID.dump!(project.id),
          change_id: change_id,
          state: "backlog",
          title: change_id,
          latest_version: pushed && 1,
          last_pushed_at: pushed,
          listed_at: pushed || created,
          inserted_at: created
        }
      ])

    id
  end

  defp insert_move(change_id, at) do
    {1, _} =
      Repo.insert_all("stored_change_transitions", [
        %{
          stored_change_id: Ecto.UUID.dump!(change_id),
          from_state: "backlog",
          to_state: "ready_for_human",
          cause: "person",
          inserted_at: at
        }
      ])
  end

  test "scenario 16: changes stored before this change get default fields", _ctx do
    account = account_fixture()
    project = project_fixture(account)
    other = project_fixture(account)
    owner = account_user_fixture(account, user_fixture(), :owner)
    {api_key, _token} = api_key_fixture(owner, %{type: :private})
    t = fn seconds -> DateTime.add(~U[2026-12-01 10:00:00.000000Z], seconds) end

    [@version] = migrate(:down)

    # old-2 is created after old-1 but pushed first; old-3 was moved last.
    insert_change(project, "old-1", t.(0), t.(50))
    insert_change(project, "old-2", t.(10), t.(20))
    old3 = insert_change(project, "old-3", t.(30), nil)
    insert_move(old3, t.(90))
    insert_change(other, "elsewhere", t.(5), nil)

    [@version] = migrate(:up)

    {:ok, %{changes: changes}} = StoredChanges.list(project, %{"sort" => "rank"})
    assert Enum.map(changes, & &1.change_id) == ~w(old-1 old-2 old-3)

    for change <- changes do
      assert %{priority: :none, assignee_id: nil, tags: []} = change
    end

    assert Map.new(changes, &{&1.change_id, &1.updated_at}) == %{
             "old-1" => t.(50),
             "old-2" => t.(20),
             "old-3" => t.(90)
           }

    {:ok, %{changes: by_updated}} = StoredChanges.list(project, %{})
    assert Enum.map(by_updated, & &1.change_id) == ~w(old-3 old-1 old-2)

    # A change created now goes to the bottom of the board order.
    {:ok, _new} = StoredChanges.create(project, api_key, %{"id" => "new-1", "title" => "New"})
    {:ok, %{changes: ranked}} = StoredChanges.list(project, %{"sort" => "rank"})
    assert Enum.map(ranked, & &1.change_id) == ~w(old-1 old-2 old-3 new-1)

    # The previous release still serves while this release deploys and
    # after a rollback; it inserts no rank or updated_at. Its change goes
    # to the bottom, and the next new change below it.
    insert_change(project, "from-old-release", t.(100), nil)

    {:ok, _new} = StoredChanges.create(project, api_key, %{"id" => "new-2", "title" => "New"})
    {:ok, %{changes: ranked}} = StoredChanges.list(project, %{"sort" => "rank"})

    assert Enum.map(ranked, & &1.change_id) ==
             ~w(old-1 old-2 old-3 new-1 from-old-release new-2)

    from_old = Enum.find(ranked, &(&1.change_id == "from-old-release"))
    assert %{updated_at: updated_at, priority: :none} = from_old
    assert updated_at == t.(100)

    {:ok, %{changes: by_updated}} = StoredChanges.list(project, %{})
    assert "from-old-release" in Enum.map(by_updated, & &1.change_id)

    # The previous release's push writes listed_at and last_pushed_at, and
    # its move writes state, without updated_at; both still set it.
    old_release = from(c in "stored_changes", where: c.change_id == "from-old-release")
    updated_at = fn -> Repo.one(select(old_release, [c], c.updated_at)) end

    Repo.update_all(old_release,
      set: [latest_version: 1, last_pushed_at: t.(200), listed_at: t.(200)]
    )

    assert updated_at.() == DateTime.to_naive(t.(200))

    Repo.update_all(old_release, set: [state: "ready_for_human", approved_version: nil])
    moved_at = updated_at.()
    assert NaiveDateTime.compare(moved_at, DateTime.to_naive(t.(200))) == :gt
    assert NaiveDateTime.diff(NaiveDateTime.utc_now(), moved_at) in 0..60

    # This release's own writes keep the updated_at they set, and an update
    # of other columns (a renumbering) leaves it alone.
    Repo.update_all(old_release, set: [state: "backlog", updated_at: t.(300)])
    assert updated_at.() == DateTime.to_naive(t.(300))
    Repo.update_all(old_release, set: [listed_at: t.(400), updated_at: t.(350)])
    assert updated_at.() == DateTime.to_naive(t.(350))
    Repo.update_all(old_release, inc: [rank: 1])
    assert updated_at.() == DateTime.to_naive(t.(350))

    # The status columns add-change-states left in place stay.
    %{rows: columns} =
      Repo.query!("""
      SELECT table_name FROM information_schema.columns
      WHERE table_name IN ('stored_changes', 'stored_change_versions') AND column_name = 'status'
      ORDER BY table_name
      """)

    assert columns == [["stored_change_versions"], ["stored_changes"]]

    [@version] = migrate(:down)
    [@version] = migrate(:up)
  end
end
