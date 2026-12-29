defmodule GoodFlows.Repo.Migrations.AddDescriptionToStoredChanges do
  @moduledoc """
  Adds the `description` work field to `stored_changes`: optional plain
  text saying what the change is for. The column is nullable without a
  default, a catalog-only change; existing changes read back NULL.
  """
  use Ecto.Migration

  def change do
    alter table(:stored_changes) do
      add :description, :text
    end
  end
end
