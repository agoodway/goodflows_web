defmodule GoodFlows.Release do
  @moduledoc """
  Used for executing DB release tasks when run in production without Mix
  installed.
  """
  @app :good_flows

  alias GoodFlows.ChangeRequests
  alias GoodFlows.Oauth.Provisioning
  alias GoodFlows.TestReports
  alias GoodFlows.WorkflowRuns.Backfill

  @doc """
  Runs every pending migration for each repo (rel/overlays/bin/migrate),
  then provisions OAuth, so a deploy needs only that one command.
  """
  @spec migrate() :: :ok
  def migrate do
    load_app()

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end

    provision_oauth()
  end

  @doc """
  Inserts the configured introspection client, and the shared loopback
  client when `provision_local_client` is on. Safe to run again.
  """
  @spec provision_oauth() :: :ok
  def provision_oauth do
    load_app()

    {:ok, result, _} =
      Ecto.Migrator.with_repo(GoodFlows.Repo, fn _repo -> Provisioning.provision() end)

    case result do
      :ok -> :ok
      {:error, reason} -> raise "OAuth provisioning failed: #{reason}"
    end
  end

  @doc "Rolls `repo` back down to migration `version`."
  @spec rollback(module(), integer()) :: :ok
  def rollback(repo, version) do
    load_app()
    {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
    :ok
  end

  @doc """
  Runs `GoodFlows.WorkflowRuns.Backfill` for each repo
  (rel/overlays/bin/backfill_workflow_runs).

  Run it once after the code that fills `failed_jobs` and `parent_run_id`
  on ingest is serving: the old code keeps storing rows with empty columns
  while the migrations run, and the backfill migration's batches skip rows
  stored behind its cursor. It is idempotent and runs in batches outside a
  migration, so it is safe to run while uploads continue.
  """
  @spec backfill_workflow_runs() :: :ok
  def backfill_workflow_runs do
    load_app()

    for repo <- repos() do
      {:ok, :ok, _} = Ecto.Migrator.with_repo(repo, &Backfill.run/1)
    end

    :ok
  end

  @doc """
  Stores the summary of every test report that has none
  (`GoodFlows.TestReports.Summary.backfill/0`) for each repo
  (rel/overlays/bin/backfill_report_summaries).

  Run it once after the code that stores summaries is serving: reports
  stored before it, by the old code while the migrations run, or after a
  rollback have none, and CI health is slow on them. Uploads continue
  meanwhile, and it is safe to stop and to run again. A report that cannot
  be summarized is logged and skipped, and the run goes on; at the end it
  raises naming each such report, so the command exits non-zero.
  """
  @spec backfill_report_summaries() :: :ok
  def backfill_report_summaries do
    load_app()

    failed =
      Enum.flat_map(repos(), fn repo ->
        {:ok, failed, _} =
          Ecto.Migrator.with_repo(repo, fn _repo -> TestReports.Summary.backfill() end)

        failed
      end)

    if failed != [] do
      raise "Could not summarize #{length(failed)} test report(s): " <>
              Enum.join(failed, ", ") <>
              ". Every other test report has a summary. The error for each is logged above. " <>
              "Repair only the damaged ones, then run bin/backfill_report_summaries again: " <>
              "one that ran out of time needs no repair, only that run. " <>
              "A CI health read that needs a damaged one fails."
    end

    :ok
  end

  @doc """
  Recomputes the verdict of every `draft` and `open` change request
  (`GoodFlows.ChangeRequests.recompute_active/0`) for each repo
  (rel/overlays/bin/recompute_verdicts).

  Run it once after the code that blocks a `needs_review` verdict on a
  current `request_change` or `reject` answer is serving, so a change
  request that already holds such an answer reads `blocked` without
  waiting for another event. Each change request is recomputed in its own
  transaction under its row lock, so answers and uploads continue. It is
  safe to run again. A change request whose recompute fails is logged and
  skipped, and the run goes on; at the end it raises naming each failed
  change request, so the command exits non-zero and the operator fixes
  them and runs it again.
  """
  @spec recompute_active_verdicts() :: :ok
  def recompute_active_verdicts do
    load_app()

    failed =
      Enum.flat_map(repos(), fn repo ->
        {:ok, {_count, failed}, _} =
          Ecto.Migrator.with_repo(repo, fn _repo -> ChangeRequests.recompute_active() end)

        failed
      end)

    if failed != [] do
      raise "Could not recompute the verdict of #{length(failed)} change request(s): " <>
              Enum.join(failed, ", ") <>
              ". Every other active change request was recomputed. The error for each is " <>
              "logged above; fix them and run bin/recompute_verdicts again."
    end

    :ok
  end

  defp repos do
    Application.fetch_env!(@app, :ecto_repos)
  end

  defp load_app do
    # Many platforms require SSL when connecting to the database
    Application.ensure_all_started(:ssl)
    Application.ensure_loaded(@app)
  end
end
