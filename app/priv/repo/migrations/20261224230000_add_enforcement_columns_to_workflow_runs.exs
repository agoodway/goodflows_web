defmodule GoodFlows.Repo.Migrations.AddEnforcementColumnsToWorkflowRuns do
  @moduledoc """
  Copies the enforcement fields of contract v1 out of `payload` so the run
  list, the verdict selector and the dashboard never read it:

    * `execution_scope`: `execution.scope` (`full`, `selected`, `retry` or
      `diagnostic`)
    * `root_run_id`: `execution.root_run_id`
    * `config_mode`: `execution.config_mode`
    * `requirements`: the `requirements` object as sent
    * `caller_job`: the calling job of a called run

  Every column is nullable without a default, so adding them rewrites no
  row. Rows stored before this migration could not carry these fields (the
  validator rejected them), so null means unreported and nothing is
  backfilled.

  The rollback is for development only. In production the columns stay
  when the code is rolled back.
  """
  use Ecto.Migration

  def change do
    alter table(:workflow_runs) do
      add :execution_scope, :text
      add :root_run_id, :uuid
      add :config_mode, :text
      add :requirements, :map
      add :caller_job, :text
    end
  end
end
