defmodule GoodFlows.Repo.Migrations.CreateMergeResolutions do
  @moduledoc """
  Creates `merge_resolutions`: the merge conflict resolution a lease
  holder reported for a change request, at most one per change request
  (`merge_resolutions_change_request_id_index`). A row holds the lease it
  was reported under, the lease's `head` and `base`, the merged `commit`,
  the resolved `paths` (sorted), the client's `patch_id` (or null) and
  `reported_at`. `merge_resolutions_project_id_commit_index` finds the
  change requests a workflow run on a merged commit recomputes. Rows go
  with their change request and lease.

  It also allows `release_reason` `needs_review` on `merge_leases`, for a
  lease a heartbeat released because its verdict needs review. Rolling
  back turns those reasons into `released`.
  """
  use Ecto.Migration

  def up do
    create table(:merge_resolutions, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :change_request_id,
          references(:change_requests, type: :binary_id, on_delete: :delete_all),
          null: false

      add :lease_id, references(:merge_leases, type: :binary_id, on_delete: :delete_all),
        null: false

      add :head, :text, null: false
      add :base, :text, null: false
      add :commit, :text, null: false
      add :paths, {:array, :text}, null: false
      add :patch_id, :text
      add :reported_at, :utc_datetime_usec, null: false
    end

    create unique_index(:merge_resolutions, [:change_request_id])
    create index(:merge_resolutions, [:project_id, :commit])
    create index(:merge_resolutions, [:lease_id])

    drop constraint(:merge_leases, :merge_leases_release_reason_check)

    create constraint(:merge_leases, :merge_leases_release_reason_check,
             check:
               "(state = 'released') = (release_reason IS NOT NULL) AND " <>
                 "(release_reason IS NULL OR " <>
                 "release_reason IN ('released', 'merged', 'closed', 'needs_review'))"
           )
  end

  def down do
    drop table(:merge_resolutions)

    execute "UPDATE merge_leases SET release_reason = 'released' WHERE release_reason = 'needs_review'"

    drop constraint(:merge_leases, :merge_leases_release_reason_check)

    create constraint(:merge_leases, :merge_leases_release_reason_check,
             check:
               "(state = 'released') = (release_reason IS NOT NULL) AND " <>
                 "(release_reason IS NULL OR release_reason IN ('released', 'merged', 'closed'))"
           )
  end
end
