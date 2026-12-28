defmodule GoodFlows.Repo.Migrations.AddExternalIdToDeployments do
  @moduledoc """
  Adds `external_id`, the caller's own id for a deployment, unique in its
  project and environment. It is nullable without a default, so adding it
  rewrites no row, code from before this migration keeps inserting
  deployments, and the unique index lets any number of them have none.

  `environment` is the index's last column so that the index also finds a
  project's deployments by `external_id` in every environment.
  """
  use Ecto.Migration

  def change do
    alter table(:deployments) do
      add :external_id, :text
    end

    create unique_index(:deployments, [:project_id, :external_id, :environment])
  end
end
