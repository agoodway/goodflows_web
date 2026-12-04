defmodule GoodFlows.Repo.Migrations.AddMergedResolutionToChangeRequests do
  @moduledoc """
  Adds `change_requests.merged_conflict_resolved` and
  `change_requests.merged_resolution`: whether a reported merge conflict
  resolution applied at merge, and its `commit`, `base`, `paths` and
  `patch_id`. Both stay null on merges recorded before this migration,
  since the server does not know whether those merges had a resolution.
  """
  use Ecto.Migration

  def change do
    alter table(:change_requests) do
      add :merged_conflict_resolved, :boolean
      add :merged_resolution, :map
    end
  end
end
