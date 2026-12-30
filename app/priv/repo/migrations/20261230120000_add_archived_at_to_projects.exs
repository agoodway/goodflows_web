defmodule GoodFlows.Repo.Migrations.AddArchivedAtToProjects do
  @moduledoc """
  Adds `projects.archived_at`: when the project was archived, or `NULL`
  while it is active. Every existing project starts active, so there is no
  backfill.
  """
  use Ecto.Migration

  def change do
    alter table(:projects) do
      add :archived_at, :utc_datetime_usec
    end
  end
end
