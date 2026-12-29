defmodule GoodFlows.Repo.Migrations.AddAddedScenariosToScenarioSetDecisions do
  @moduledoc """
  Adds `added_scenarios` to `scenario_set_decisions`: the ids of the
  scenarios a change approval was credited with beyond the approved file.
  The column is nullable without a default, a catalog-only change. Rows
  stored before it read NULL, which the server reads as no scenarios
  added, and a server rolled back to before this change ignores it.
  """
  use Ecto.Migration

  def change do
    alter table(:scenario_set_decisions) do
      add :added_scenarios, {:array, :text}
    end
  end
end
