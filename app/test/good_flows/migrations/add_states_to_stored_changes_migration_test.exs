defmodule GoodFlows.Migrations.AddStatesToStoredChangesMigrationTest do
  # Migrates inside the sandbox transaction, like the other migration tests:
  # not alongside async tests, and the sandbox rollback restores the
  # migrated state even when an assertion fails midway.
  use GoodFlows.DataCase, async: false

  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures
  import GoodFlows.StoredChangeFixtures, only: [store_change!: 3]

  alias Ecto.Migrator
  alias GoodFlows.StoredChanges

  @version 20_261_208_100_000
  @migration GoodFlows.Repo.Migrations.AddStatesToStoredChanges

  # The work fields migration replaces this one's list indexes, so it is
  # rolled back first and migrated up again after.
  @work_fields_version 20_261_208_220_000
  @work_fields GoodFlows.Repo.Migrations.AddWorkFieldsToStoredChanges

  # The done_at migration's trigger and index read `state`, so it is
  # rolled back before the work fields one and migrated up after it.
  @done_at_version 20_261_209_120_000
  @done_at GoodFlows.Repo.Migrations.AddDoneAtToStoredChanges

  # The type migration's archive trigger reads `archived` and
  # `approved_version`, so it is rolled back first and migrated up last.
  @type_version 20_261_230_210_000
  @type_migration GoodFlows.Repo.Migrations.AddTypeToStoredChanges

  setup_all do
    for {module, file} <- [
          {@migration, "#{@version}_add_states_to_stored_changes.exs"},
          {@work_fields, "#{@work_fields_version}_add_work_fields_to_stored_changes.exs"},
          {@done_at, "#{@done_at_version}_add_done_at_to_stored_changes.exs"},
          {@type_migration, "#{@type_version}_add_type_to_stored_changes.exs"}
        ],
        not Code.ensure_loaded?(module) do
      Code.require_file(file, Migrator.migrations_path(Repo))
    end

    :ok
  end

  defp migrate(:down) do
    [@type_version] = run(@type_version, @type_migration, :down)
    [@done_at_version] = run(@done_at_version, @done_at, :down)
    [@work_fields_version] = run(@work_fields_version, @work_fields, :down)
    run(@version, @migration, :down)
  end

  defp migrate(:up) do
    result = run(@version, @migration, :up)
    [@work_fields_version] = run(@work_fields_version, @work_fields, :up)
    [@done_at_version] = run(@done_at_version, @done_at, :up)
    [@type_version] = run(@type_version, @type_migration, :up)
    result
  end

  # `migration_lock: false`: the lock would hold the shared sandbox
  # connection in this process while the migrator's task waits for it.
  defp run(version, migration, direction) do
    Migrator.run(Repo, [{version, migration}], direction,
      to: version,
      log: false,
      migration_lock: false
    )
  end

  defp insert_change(project, change_id, statuses) do
    id = Ecto.UUID.generate()
    now = DateTime.utc_now()

    {1, _} =
      Repo.insert_all("stored_changes", [
        %{
          id: Ecto.UUID.dump!(id),
          project_id: Ecto.UUID.dump!(project.id),
          change_id: change_id,
          latest_version: length(statuses),
          status: List.last(statuses),
          last_pushed_at: now,
          inserted_at: now
        }
      ])

    for {status, n} <- Enum.with_index(statuses, 1) do
      files = %{
        "change.md" =>
          "---\nformat: goodflows-change/1\nid: #{change_id}\nstatus: #{status}\n---\nv#{n} é\r\n"
      }

      {1, _} =
        Repo.insert_all("stored_change_versions", [
          %{
            id: Ecto.UUID.dump!(Ecto.UUID.generate()),
            stored_change_id: Ecto.UUID.dump!(id),
            version: n,
            status: status,
            files: files,
            digest: :crypto.hash(:sha256, "#{change_id}#{n}"),
            dirty: true,
            inserted_at: now
          }
        ])
    end

    id
  end

  defp insert_push(project, api_key, status) do
    id = Ecto.UUID.generate()

    {1, _} =
      Repo.insert_all("stored_change_pushes", [
        %{
          id: Ecto.UUID.dump!(id),
          project_id: Ecto.UUID.dump!(project.id),
          change_id: "old-p",
          api_key_id: Ecto.UUID.dump!(api_key.id),
          body_sha256: :crypto.hash(:sha256, id),
          body: %{},
          status: status,
          expires_at: DateTime.add(DateTime.utc_now(), 3600),
          inserted_at: DateTime.utc_now()
        }
      ])

    id
  end

  test "scenario 13: changes stored before states existed get a state", _ctx do
    account = account_fixture()
    project = project_fixture(account)
    owner = account_user_fixture(account, user_fixture(), :owner)
    {api_key, _token} = api_key_fixture(owner, %{type: :private})

    [@version] = migrate(:down)

    insert_change(project, "old-p", ~w(approved proposed))
    insert_change(project, "old-a", ~w(proposed approved))
    insert_change(project, "old-x", ~w(approved archived))
    pending = insert_push(project, api_key, "pending")
    committed = insert_push(project, api_key, "committed")

    files_before =
      Repo.query!(
        "SELECT stored_change_id, version, files FROM stored_change_versions ORDER BY 1, 2"
      ).rows

    [@version] = migrate(:up)

    %{rows: rows} =
      Repo.query!(
        "SELECT change_id, state, title, approved_version FROM stored_changes WHERE project_id = $1 ORDER BY change_id",
        [Ecto.UUID.dump!(project.id)]
      )

    assert rows == [
             ["old-a", "ready_for_human", "old-a", nil],
             ["old-p", "backlog", "old-p", nil],
             ["old-x", "done", "old-x", nil]
           ]

    %{rows: archived} =
      Repo.query!("""
      SELECT c.change_id, v.version FROM stored_change_versions v
      JOIN stored_changes c ON c.id = v.stored_change_id WHERE v.archived
      """)

    assert archived == [["old-x", 2]]

    assert Repo.query!("SELECT count(*) FROM stored_change_transitions").rows == [[0]]

    assert Repo.query!(
             "SELECT stored_change_id, version, files FROM stored_change_versions ORDER BY 1, 2"
           ).rows ==
             files_before

    # The old status columns stay, nullable, with their values, so the
    # previous release can still read migrated rows.
    %{rows: nullable} =
      Repo.query!("""
      SELECT table_name, is_nullable FROM information_schema.columns
      WHERE table_name IN ('stored_changes', 'stored_change_versions') AND column_name = 'status'
      ORDER BY table_name
      """)

    assert nullable == [["stored_change_versions", "YES"], ["stored_changes", "YES"]]

    assert Repo.query!(
             "SELECT change_id, status FROM stored_changes WHERE project_id = $1 ORDER BY change_id",
             [Ecto.UUID.dump!(project.id)]
           ).rows == [["old-a", "approved"], ["old-p", "proposed"], ["old-x", "archived"]]

    assert Repo.query!("""
           SELECT c.change_id, v.version, v.status FROM stored_change_versions v
           JOIN stored_changes c ON c.id = v.stored_change_id ORDER BY 1, 2
           """).rows == [
             ["old-a", 1, "proposed"],
             ["old-a", 2, "approved"],
             ["old-p", 1, "approved"],
             ["old-p", 2, "proposed"],
             ["old-x", 1, "approved"],
             ["old-x", 2, "archived"]
           ]

    %{rows: pushes} = Repo.query!("SELECT id FROM stored_change_pushes")
    ids = Enum.map(pushes, fn [id] -> Ecto.UUID.load!(id) end)
    refute pending in ids
    assert committed in ids
  end

  test "down fills the status of changes the new code stored, and up runs again", _ctx do
    account = account_fixture()
    project = project_fixture(account)
    owner = account_user_fixture(account, user_fixture(), :owner)
    {api_key, _token} = api_key_fixture(owner, %{type: :private})

    store_change!(project, api_key, "new-b")
    {:ok, _change} = StoredChanges.create(project, api_key, %{"id" => "bare", "title" => "bare"})

    project_id = Ecto.UUID.dump!(project.id)

    assert Repo.query!(
             "SELECT change_id, state, status FROM stored_changes WHERE project_id = $1 ORDER BY change_id",
             [project_id]
           ).rows == [["bare", "backlog", nil], ["new-b", "backlog", nil]]

    [@version] = migrate(:down)

    assert Repo.query!(
             "SELECT change_id, status FROM stored_changes WHERE project_id = $1",
             [project_id]
           ).rows == [["new-b", "proposed"]]

    assert Repo.query!(
             """
             SELECT v.version, v.status FROM stored_change_versions v
             JOIN stored_changes c ON c.id = v.stored_change_id WHERE c.project_id = $1
             """,
             [project_id]
           ).rows == [[1, "proposed"]]

    %{rows: nullable} =
      Repo.query!("""
      SELECT table_name, is_nullable FROM information_schema.columns
      WHERE table_name IN ('stored_changes', 'stored_change_versions') AND column_name = 'status'
      ORDER BY table_name
      """)

    assert nullable == [["stored_change_versions", "NO"], ["stored_changes", "NO"]]

    [@version] = migrate(:up)

    assert Repo.query!(
             "SELECT change_id, state, status FROM stored_changes WHERE project_id = $1",
             [project_id]
           ).rows == [["new-b", "backlog", "proposed"]]
  end
end
