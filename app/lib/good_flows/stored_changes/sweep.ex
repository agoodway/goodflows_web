defmodule GoodFlows.StoredChanges.Sweep do
  @moduledoc """
  One stored change sweep, run by `GoodFlows.Caches.SweepJob` before the
  cache sweep:

  1. deletes pending pushes (committed or not) whose `expires_at` is past,
  2. deletes, per project and under its object lock
     (`GoodFlows.StoredChanges.lock_objects/1`), every artifact object row
     that no stored version and no unexpired pending push uses. Deleting a
     row queues its object in `cache_object_deletions` (database trigger),
     which `GoodFlows.Caches.Sweep` deletes from the bucket once its last
     upload URL has expired, so an object uploaded after its push expired
     is deleted too.

  Objects are never deleted by age. Sweeps are idempotent.
  """
  import Ecto.Query

  alias GoodFlows.Repo
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.{Object, PendingPush}

  @typedoc "Counts of one sweep."
  @type summary :: %{
          stored_change_pushes_expired: non_neg_integer(),
          stored_change_objects_deleted: non_neg_integer()
        }

  @doc "Runs one sweep."
  @spec run() :: summary()
  def run do
    now = DateTime.utc_now()
    {expired, _rows} = Repo.delete_all(from p in PendingPush, where: p.expires_at <= ^now)

    deleted =
      from(o in Object, distinct: true, select: o.project_id)
      |> unused(now)
      |> Repo.all()
      |> Enum.map(&delete_unused(&1, now))
      |> Enum.sum()

    %{stored_change_pushes_expired: expired, stored_change_objects_deleted: deleted}
  end

  defp delete_unused(project_id, now) do
    {:ok, count} =
      Repo.transaction(fn ->
        StoredChanges.lock_objects(project_id)

        {count, _rows} =
          from(o in Object, where: o.project_id == ^project_id)
          |> unused(now)
          |> Repo.delete_all()

        count
      end)

    count
  end

  defp unused(query, now) do
    where(
      query,
      [o],
      fragment(
        "NOT EXISTS (SELECT 1 FROM stored_change_version_artifacts va WHERE va.object_id = ?) AND NOT EXISTS (SELECT 1 FROM stored_change_push_artifacts pa JOIN stored_change_pushes p ON p.id = pa.push_id WHERE pa.object_id = ? AND p.expires_at > ?)",
        o.id,
        o.id,
        ^now
      )
    )
  end
end
