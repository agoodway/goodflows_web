defmodule GoodFlows.Repo.Migrations.AddChangeRequestCauseToStoredChangeTransitions do
  @moduledoc """
  Adds `change_request_number` and `verdict_state` to the recorded moves
  of stored changes: the change request whose create, state change, merge
  report or verdict recompute moved the change (cause `change_request`),
  and that change request's verdict state after it. Both are null on
  every other move, including every move recorded before this migration.
  """
  use Ecto.Migration

  def change do
    alter table(:stored_change_transitions) do
      add :change_request_number, :bigint
      add :verdict_state, :text
    end
  end
end
