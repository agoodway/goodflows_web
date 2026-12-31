defmodule GoodFlows.Repo.Migrations.CreateTestReportSummaries do
  @moduledoc """
  Creates `test_report_summaries`: at most one row per test report, with what
  `GoodFlows.CiHealth` needs of its tests in parallel arrays, one entry per
  test. A row goes with its report. The arrays have no index: a key can be
  longer than an index entry may be.

  Reports that are already stored get no row here, nor do those the previous
  release stores while this one is deployed. Run
  `bin/backfill_report_summaries` once this release serves; until then CI
  health reads those reports themselves.

  The foreign key locks `test_reports` against writes for an instant. The
  migration gives up after 5 seconds of waiting for that lock instead of
  holding up uploads; run it again then.
  """
  use Ecto.Migration

  def up do
    execute "SET LOCAL lock_timeout = '5s'"

    create table(:test_report_summaries, primary_key: false) do
      add :report_id, references(:test_reports, type: :binary_id, on_delete: :delete_all),
        primary_key: true

      add :keys, {:array, :text}, null: false
      add :outcomes, {:array, :text}, null: false
      add :ever_failed, {:array, :boolean}, null: false
      add :durations_us, {:array, :bigint}, null: false
      add :files, {:array, :text}, null: false
      add :lines, {:array, :bigint}, null: false
    end
  end

  def down do
    execute "SET LOCAL lock_timeout = '5s'"
    drop table(:test_report_summaries)
  end
end
