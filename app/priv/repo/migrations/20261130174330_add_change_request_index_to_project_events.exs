defmodule GoodFlows.Repo.Migrations.AddChangeRequestIndexToProjectEvents do
  @moduledoc """
  Indexes the event feed filtered by change request (`project_id`,
  `change_request_number`, `id`). Without it, a read of a quiet change
  request's events walks every event of the project after the cursor.

  The index is built concurrently, so event writers continue while it
  builds. `CREATE INDEX CONCURRENTLY` cannot run inside a transaction,
  hence `@disable_ddl_transaction` and `@disable_migration_lock`.
  """
  use Ecto.Migration

  @disable_ddl_transaction true
  @disable_migration_lock true

  def change do
    create index(:project_events, [:project_id, :change_request_number, :id],
             name: :project_events_change_request_index,
             concurrently: true
           )
  end
end
