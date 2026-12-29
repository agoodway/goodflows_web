defmodule GoodFlows.Repo.Migrations.CreateMergeQueueEntries do
  @moduledoc """
  Creates `merge_queue_entries`: the place of a change request in the line
  for its project's target branch, bound to the `head` it joined at. An
  entry is `waiting`, `ready` (its turn, until `claim_by`), `claimed` (its
  change request acquired the lease) or `removed` (with `removal_reason`).
  `merge_queue_entries_current_index` allows one `waiting` or `ready`
  entry per change request, and `merge_queue_entries_slot_index` reads a
  line in arrival order.

  It also creates `merge_queue_advances`: a row for a project and target
  branch whose line must advance, written in the transaction that ended a
  lease or removed an entry and deleted, with every other row of that
  slot, by the advance that handled it. A slot can have several rows: the
  table has no unique key, so writing a row never waits on another
  transaction's row. Rows go with their project and change request.
  """
  use Ecto.Migration

  def change do
    create table(:merge_queue_entries, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :change_request_id,
          references(:change_requests, type: :binary_id, on_delete: :delete_all),
          null: false

      add :target_branch, :text, null: false
      add :head, :text, null: false
      add :state, :text, null: false
      add :removal_reason, :text
      add :joined_at, :utc_datetime_usec, null: false
      add :promoted_at, :utc_datetime_usec
      add :claim_by, :utc_datetime_usec
      add :ended_at, :utc_datetime_usec
    end

    create constraint(:merge_queue_entries, :merge_queue_entries_state_check,
             check:
               "state IN ('waiting', 'ready', 'claimed', 'removed') AND " <>
                 "(state = 'removed') = (removal_reason IS NOT NULL) AND " <>
                 "(removal_reason IS NULL OR removal_reason IN ('left', 'closed', 'merged', " <>
                 "'head_changed', 'retargeted', 'ineligible', 'claim_expired'))"
           )

    create unique_index(:merge_queue_entries, [:change_request_id],
             where: "state IN ('waiting', 'ready')",
             name: :merge_queue_entries_current_index
           )

    create index(:merge_queue_entries, [:project_id, :target_branch, :joined_at, :id],
             where: "state IN ('waiting', 'ready')",
             name: :merge_queue_entries_slot_index
           )

    create table(:merge_queue_advances, primary_key: false) do
      add :project_id,
          references(:projects, type: :binary_id, on_delete: :delete_all),
          null: false

      add :target_branch, :text, null: false
      add :inserted_at, :utc_datetime_usec, null: false
    end

    create index(:merge_queue_advances, [:project_id, :target_branch])
  end
end
