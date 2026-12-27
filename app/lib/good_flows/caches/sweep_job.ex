defmodule GoodFlows.Caches.SweepJob do
  @moduledoc """
  PgFlow job that runs one `GoodFlows.VerifyRuns.Sweep`, one
  `GoodFlows.StoredChanges.Sweep` and one `GoodFlows.Releases.Sweep`
  (whose deleted artifacts, objects and expired draft releases queue
  objects), the 90-day specs snapshot retention sweep
  (`GoodFlows.SpecsSnapshots.sweep/0`), the 90-day project event retention sweep
  (`GoodFlows.ProjectEvents.sweep/1`), the webhook cleanup
  (`GoodFlows.Webhooks.cleanup/1`: finished and disabled webhooks are
  deleted 7 days on, so within minutes of their deadline), the deletion of
  signups left unconfirmed for 7 days
  (`GoodFlows.Accounts.delete_unconfirmed_signups/1`) and then one
  `GoodFlows.Caches.Sweep`. Enqueued
  every 5 minutes by `GoodFlows.Caches.SweepScheduler`.

  The cache sweep runs even when an earlier sweep raises; the job then
  re-raises that error, so the failure is still reported.
  """
  use PgFlow.Job

  alias GoodFlows.Accounts
  alias GoodFlows.Caches.Sweep
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Releases.Sweep, as: ReleaseSweep
  alias GoodFlows.SpecsSnapshots
  alias GoodFlows.StoredChanges.Sweep, as: StoredChangeSweep
  alias GoodFlows.VerifyRuns.Sweep, as: VerifyRunSweep
  alias GoodFlows.Webhooks

  @job queue: :cache_sweep, max_attempts: 1, timeout: 300

  perform :sweep do
    fn _input, _ctx ->
      verify_runs = attempt(&VerifyRunSweep.run/0)
      stored_changes = attempt(&StoredChangeSweep.run/0)
      releases = attempt(fn -> ReleaseSweep.run() end)
      snapshots = attempt(&SpecsSnapshots.sweep/0)
      events = attempt(fn -> %{project_events_deleted: ProjectEvents.sweep()} end)
      webhooks = attempt(&Webhooks.cleanup/0)
      signups = attempt(&Accounts.delete_unconfirmed_signups/0)
      caches = Sweep.run()

      case [verify_runs, stored_changes, releases, snapshots, events, webhooks, signups] do
        [
          {:ok, runs},
          {:ok, changes},
          {:ok, expired},
          {:ok, swept},
          {:ok, deleted},
          {:ok, cleaned},
          {:ok, unconfirmed}
        ] ->
          runs
          |> Map.merge(changes)
          |> Map.merge(expired)
          |> Map.merge(swept)
          |> Map.merge(deleted)
          |> Map.merge(cleaned)
          |> Map.merge(unconfirmed)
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
