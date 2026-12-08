defmodule GoodFlows.Repo.Migrations.CreateDeployments do
  @moduledoc """
  Creates `deployments`: one row per deployment of a published release of
  a project to a named environment. A deployment blocks deleting its
  project and its release (no cascade on either foreign key).
  """
  use Ecto.Migration

  def change do
    create table(:deployments, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :project_id, references(:projects, type: :binary_id), null: false
      add :release_id, references(:releases, type: :binary_id), null: false
      add :environment, :text, null: false
      add :url, :text
      add :status, :text, null: false
      add :started_at, :utc_datetime_usec, null: false
      add :finished_at, :utc_datetime_usec
      add :account_user_id, references(:account_users, type: :binary_id, on_delete: :nilify_all)
      add :api_key_id, references(:api_keys, type: :binary_id, on_delete: :nilify_all)
    end

    create index(:deployments, [:project_id, "started_at DESC", "id DESC"],
             name: :deployments_project_id_started_at_index
           )

    create index(:deployments, [:project_id, :environment, "finished_at DESC", "id DESC"],
             where: "status = 'succeeded'",
             name: :deployments_project_id_environment_succeeded_index
           )

    create index(:deployments, [:release_id])
    create index(:deployments, [:account_user_id])
    create index(:deployments, [:api_key_id])

    create constraint(:deployments, :deployments_status_check,
             check: "status IN ('in_progress', 'succeeded', 'failed')"
           )
  end
end
