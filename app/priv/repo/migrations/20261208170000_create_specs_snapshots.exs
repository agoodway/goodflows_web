defmodule GoodFlows.Repo.Migrations.CreateSpecsSnapshots do
  @moduledoc """
  Creates `specs_snapshots`: each uploaded set of a project's durable
  specs (`files`, path to text) with its `commit` and `archived` change
  ids. At most one snapshot of a project is `current`; the others carry
  `superseded_at`, when they stopped being current. Snapshots are deleted
  with their project, so they never block a project delete.
  """
  use Ecto.Migration

  def change do
    create table(:specs_snapshots, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :commit, :text, null: false
      add :files, :map, null: false
      add :archived, {:array, :text}, null: false
      add :file_count, :integer, null: false
      add :digest, :binary, null: false
      add :current, :boolean, null: false
      add :superseded_at, :utc_datetime_usec
      add :account_user_id, references(:account_users, type: :binary_id, on_delete: :nilify_all)
      add :api_key_id, references(:api_keys, type: :binary_id, on_delete: :nilify_all)

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create unique_index(:specs_snapshots, [:project_id],
             where: "current",
             name: :specs_snapshots_current_index
           )

    create index(:specs_snapshots, [:project_id])
    create index(:specs_snapshots, [:superseded_at], where: "NOT current")
    create index(:specs_snapshots, [:account_user_id])
    create index(:specs_snapshots, [:api_key_id])
  end
end
