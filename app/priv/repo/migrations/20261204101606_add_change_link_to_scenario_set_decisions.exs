defmodule GoodFlows.Repo.Migrations.AddChangeLinkToScenarioSetDecisions do
  @moduledoc """
  Adds `change_id` and `change_version` to `scenario_set_decisions`: the
  stored change version a change approval (channel `change`) follows,
  and NULL for every other decision, including all existing rows.

  They are plain columns, not a foreign key, so a change approval keeps
  its channel and its link when the stored change is deleted. Both are
  nullable without a default, a catalog-only change, so the table is not
  rewritten.
  """
  use Ecto.Migration

  def change do
    alter table(:scenario_set_decisions) do
      add :change_id, :text
      add :change_version, :integer
    end
  end
end
