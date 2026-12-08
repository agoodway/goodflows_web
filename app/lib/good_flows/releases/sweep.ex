defmodule GoodFlows.Releases.Sweep do
  @moduledoc """
  One release sweep, run by `GoodFlows.Caches.SweepJob` before the cache
  sweep: deletes `draft` releases whose `expires_at` is past. Deleting
  their file rows queues the objects in `cache_object_deletions`
  (database trigger), which `GoodFlows.Caches.Sweep` deletes from the
  bucket once their last upload URL has expired, and frees the version.
  Sweeps are idempotent.
  """
  import Ecto.Query

  alias GoodFlows.Releases.Release
  alias GoodFlows.Repo

  @batch_size 1_000

  @typedoc "Counts of one sweep."
  @type summary :: %{releases_expired: non_neg_integer()}

  @doc "Runs one sweep. Option: `:batch_size` (default 1,000)."
  @spec run(keyword()) :: summary()
  def run(opts \\ []) do
    %{
      releases_expired:
        delete_expired(DateTime.utc_now(), Keyword.get(opts, :batch_size, @batch_size), 0)
    }
  end

  # The outer WHERE rechecks the state, so a draft that publish made
  # `published` after the subquery's snapshot is kept.
  defp delete_expired(now, batch_size, total) do
    ids =
      from r in Release,
        where: r.status == "draft" and r.expires_at <= ^now,
        select: r.id,
        limit: ^batch_size

    {count, _rows} =
      Repo.delete_all(
        from r in Release,
          where: r.id in subquery(ids) and r.status == "draft" and r.expires_at <= ^now
      )

    if count == batch_size,
      do: delete_expired(now, batch_size, total + count),
      else: total + count
  end
end
