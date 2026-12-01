defmodule GoodFlows.Caches.SweepJob do
  @moduledoc """
  PgFlow job that runs one `GoodFlows.VerifyRuns.Sweep` and one
  `GoodFlows.StoredChanges.Sweep` (whose deleted artifacts and objects
  queue objects), the 90-day project event retention sweep
  (`GoodFlows.ProjectEvents.sweep/1`), the webhook cleanup
  (`GoodFlows.Webhooks.cleanup/1`: finished and disabled webhooks are
  deleted 7 days on, so within minutes of their deadline) and then one
  `GoodFlows.Caches.Sweep`. Enqueued
  every 5 minutes by `GoodFlows.Caches.SweepScheduler`.

  The cache sweep runs even when an earlier sweep raises; the job then
  re-raises that error, so the failure is still reported.
  """
  use PgFlow.Job

  alias GoodFlows.Caches.Sweep
  alias GoodFlows.ProjectEvents
  alias GoodFlows.StoredChanges.Sweep, as: StoredChangeSweep
  alias GoodFlows.VerifyRuns.Sweep, as: VerifyRunSweep
  alias GoodFlows.Webhooks

  @job queue: :cache_sweep, max_attempts: 1, timeout: 300

  perform :sweep do
    fn _input, _ctx ->
      verify_runs = attempt(&VerifyRunSweep.run/0)
      stored_changes = attempt(&StoredChangeSweep.run/0)
      events = attempt(fn -> %{project_events_deleted: ProjectEvents.sweep()} end)
      webhooks = attempt(&Webhooks.cleanup/0)
      caches = Sweep.run()

      case [verify_runs, stored_changes, events, webhooks] do
        [{:ok, runs}, {:ok, changes}, {:ok, deleted}, {:ok, cleaned}] ->
          runs
          |> Map.merge(changes)
          |> Map.merge(deleted)
          |> Map.merge(cleaned)
          |> Map.merge(caches)
          |> Map.new(fn {key, value} -> {Atom.to_string(key), value} end)

        results ->
          {:error, error, stacktrace} = Enum.find(results, &match?({:error, _, _}, &1))
          reraise error, stacktrace
      end
    end
  end

  defp attempt(fun) do
    {:ok, fun.()}
  rescue
    error -> {:error, error, __STACKTRACE__}
  end
end
