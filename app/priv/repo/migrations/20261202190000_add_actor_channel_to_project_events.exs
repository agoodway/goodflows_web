defmodule GoodFlows.Repo.Migrations.AddActorChannelToProjectEvents do
  @moduledoc """
  Adds `actor_channel` to `project_events`: the channel (`cli`,
  `dashboard`, `mcp` or `carried`) of the action that recorded the event,
  and NULL for server-made events.

  The column is nullable without a default, a catalog-only change, so the
  events table is not rewritten and the lock is brief. Events recorded
  before this migration, or by old code still serving during the deploy,
  read back NULL; there is no backfill, since `actor_key_id` cannot tell
  the dashboard from MCP.

  The rollback is for development only. In production the column stays
  when the code is rolled back: old code ignores it, and dropping it would
  lose the channels recorded since.
  """
  use Ecto.Migration

  def change do
    alter table(:project_events) do
      add :actor_channel, :string
    end
  end
end
