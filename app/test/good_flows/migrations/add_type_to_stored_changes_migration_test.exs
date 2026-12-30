defmodule GoodFlows.Migrations.AddTypeToStoredChangesMigrationTest do
  # add-change-types scenario 7: changes and versions stored before the
  # upgrade read as features, their validation untouched. Migrates inside
  # the sandbox transaction, like the other migration tests.
  use GoodFlows.DataCase, async: false

  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures

  alias Ecto.Migrator
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.{Change, Version}

  @version 20_261_230_210_000
  @migration GoodFlows.Repo.Migrations.AddTypeToStoredChanges

  setup_all do
    unless Code.ensure_loaded?(@migration),
      do:
        Code.require_file(
          "#{@version}_add_type_to_stored_changes.exs",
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

  # A change in `in_progress` as the previous release writes it.
  defp insert_change!(project, change_id, approved_version) do
    id = Ecto.UUID.bingenerate()
    now = DateTime.utc_now()

    Repo.insert_all("stored_changes", [
      %{
        id: id,
        project_id: Ecto.UUID.dump!(project.id),
        change_id: change_id,
        title: change_id,
        state: "in_progress",
        latest_version: 1,
        approved_version: approved_version,
        listed_at: now,
        updated_at: now,
        inserted_at: now
      }
    ])

    id
  end

  defp insert_version!(id, version, fields) do
    Repo.insert_all("stored_change_versions", [
      Map.merge(
        %{
          id: Ecto.UUID.bingenerate(),
          stored_change_id: id,
          version: version,
          archived: false,
          files: %{"change.md" => "---\ntype: chore\n---\n"},
          digest: "old",
          dirty: false,
          inserted_at: DateTime.utc_now()
        },
        fields
      )
    ])
  end

  test "a change and version stored before the migration read as features" do
    project = project_fixture(account_fixture())
    validation = %{"valid" => false, "errors" => [%{"path" => "change.md", "message" => "old"}]}
    assert run(:down) == [@version]

    project |> insert_change!("old", nil) |> insert_version!(1, %{validation: validation})

    assert run(:up) == [@version]

    assert {:ok, %{change: change, version: version}} = StoredChanges.get(project, "old")
    assert {Change.type(change), Change.type(version)} == {"feature", "feature"}
    assert version.validation == validation
  end

  test "an archived version of another type than the approved one is refused" do
    project = project_fixture(account_fixture())

    for {approved, archived, stored?} <- [
          {"fix", nil, false},
          {"chore", "feature", false},
          {nil, "chore", false},
          {"fix", "fix", true},
          {"feature", nil, true},
          {nil, "feature", true},
          {nil, nil, true}
        ] do
      id = insert_change!(project, "c#{System.unique_integer([:positive])}", 1)
      insert_version!(id, 1, %{type: approved})
      insert_version!(id, 2, %{type: "chore"})

      # Through the schema, as a push stores it: Ecto replaces an error that
      # names a constraint with one of its own, without the message and hint.
      archive = fn ->
        Repo.insert!(%Version{
          stored_change_id: Ecto.UUID.load!(id),
          version: 3,
          archived: true,
          type: archived,
          files: %{},
          digest: "new",
          dirty: false
        })
      end

      if stored?,
        do: assert(%Version{} = archive.()),
        else:
          assert_raise(
            Postgrex.Error,
            ~r/must keep the approved version's type, #{approved || "feature"}\b.*hint: set type in change\.md to/s,
            archive
          )
    end

    unapproved = insert_change!(project, "unapproved", nil)
    insert_version!(unapproved, 1, %{type: "fix"})
    assert {1, _} = insert_version!(unapproved, 2, %{archived: true})
  end
end
