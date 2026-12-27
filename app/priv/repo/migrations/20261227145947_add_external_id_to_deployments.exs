defmodule GoodFlows.Repo.Migrations.AddExternalIdToDeployments do
  @moduledoc """
  Adds `external_id`, the caller's own id for a deployment, unique in its
  project. It is nullable without a default, so adding it rewrites no row,
  code from before this migration keeps inserting deployments, and the
  unique index lets any number of them have none.
  """
  use Ecto.Migration

  def change do
    alter table(:deployments) do
      add :external_id, :text
    end

    create unique_index(:deployments, [:project_id, :external_id])
  end
end
