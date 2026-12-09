defmodule GoodFlows.Repo.Migrations.AddValidationToStoredChanges do
  @moduledoc """
  Stores each stored change version's validation result
  (`stored_change_versions.validation`, null for versions stored before
  validation existed), the latest version's `valid` on the change for the
  list, and the specs snapshot the change's approving move validated
  against (`approval_snapshot_id`), which keeps that snapshot from the
  sweep while the change is being built. Nothing is backfilled.
  """
  use Ecto.Migration

  def change do
    alter table(:stored_change_versions) do
      add :validation, :map
    end

    alter table(:stored_changes) do
      add :valid, :boolean

      add :approval_snapshot_id,
          references(:specs_snapshots, type: :binary_id, on_delete: :nilify_all)
    end

    create index(:stored_changes, [:approval_snapshot_id],
             where: "approval_snapshot_id IS NOT NULL"
           )
  end
end
