defmodule GoodFlows.Migrations.AddStatesToStoredChangesMigrationTest do
  # Migrates inside the sandbox transaction, like the other migration tests:
  # not alongside async tests, and the sandbox rollback restores the
  # migrated state even when an assertion fails midway.
  use GoodFlows.DataCase, async: false

  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures

  alias Ecto.Migrator

  @version 20_261_208_100_000
  @migration GoodFlows.Repo.Migrations.AddStatesToStoredChanges

  setup_all do
    unless Code.ensure_loaded?(@migration) do
      Code.require_file(
        "#{@version}_add_states_to_stored_changes.exs",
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

    %{rows: pushes} = Repo.query!("SELECT id FROM stored_change_pushes")
    ids = Enum.map(pushes, fn [id] -> Ecto.UUID.load!(id) end)
    refute pending in ids
    assert committed in ids
  end
end
