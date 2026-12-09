defmodule GoodFlows.Repo.Migrations.AddStatesToStoredChanges do
  @moduledoc """
  Gives stored changes a server-owned `state`, a `title` and an
  `approved_version`, marks the version an archive push stored as
  `archived`, and records each change's moves in `stored_change_transitions`.

  The `status` columns read from `change.md` stay, nullable and unused,
  with their values kept, so the previous release can still read the rows
  this migration converted; a later migration drops them. Rows the new
  release writes are not readable by the previous release: they have a
  null `status`, and a change created without a version has no
  `latest_version` or `last_pushed_at`.

  Existing changes map by their latest status: `proposed` to `backlog`,
  `approved` to `ready_for_human`, and `archived` to `done` with that
  latest version marked archived. Each gets its id as title, no approved
  version and no recorded moves; no file bytes change. A change may now
  exist without a version, so `latest_version` and `last_pushed_at` turn
  nullable and `listed_at` (latest push time, or creation time) orders
  the lists. Pending pushes not yet committed are ended: their bodies
  hold a `goodflows-change/1` change.md and no `base_version`.
  """
  use Ecto.Migration

  @states ~w(backlog ready_for_human ready_for_agent in_progress in_review done abandoned)

  def up do
    alter table(:stored_changes) do
      add :state, :text
      add :title, :text
      add :approved_version, :bigint
      add :listed_at, :utc_datetime_usec
      modify :latest_version, :bigint, null: true
      modify :last_pushed_at, :utc_datetime_usec, null: true
    end

    alter table(:stored_change_versions) do
      add :archived, :boolean, null: false, default: false
    end

    flush()

    execute """
    UPDATE stored_changes SET
      state = CASE status WHEN 'proposed' THEN 'backlog'
                          WHEN 'approved' THEN 'ready_for_human'
                          ELSE 'done' END,
      title = change_id,
      listed_at = last_pushed_at
    """

    execute """
    UPDATE stored_change_versions v SET archived = true
    FROM stored_changes c
    WHERE v.stored_change_id = c.id AND v.version = c.latest_version AND c.status = 'archived'
    """

    execute "DELETE FROM stored_change_pushes WHERE status = 'pending'"

    alter table(:stored_changes) do
      modify :state, :text, null: false
      modify :title, :text, null: false
      modify :listed_at, :utc_datetime_usec, null: false
      modify :status, :text, null: true
    end

    alter table(:stored_change_versions) do
      modify :status, :text, null: true
    end

    create constraint(:stored_changes, :stored_changes_state_check,
             check: "state IN (#{Enum.map_join(@states, ", ", &"'#{&1}'")})"
           )

    drop index(:stored_changes, [:project_id, "last_pushed_at DESC", :change_id],
           name: :stored_changes_project_id_last_pushed_at_index
         )

    create index(:stored_changes, [:project_id, "listed_at DESC", :change_id],
             name: :stored_changes_project_id_listed_at_index
           )

    create index(:stored_changes, [:project_id, :state, "listed_at DESC", :change_id],
             name: :stored_changes_project_id_state_listed_at_index
           )

    create table(:stored_change_transitions) do
      add :stored_change_id,
          references(:stored_changes, type: :binary_id, on_delete: :delete_all),
          null: false

      add :from_state, :text
      add :to_state, :text, null: false
      add :cause, :text, null: false
      add :version, :bigint
      add :note, :text
      add :account_user_id, references(:account_users, type: :binary_id, on_delete: :nilify_all)
      add :api_key_id, references(:api_keys, type: :binary_id, on_delete: :nilify_all)

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create index(:stored_change_transitions, [:stored_change_id, "id DESC"])
    create index(:stored_change_transitions, [:account_user_id])
    create index(:stored_change_transitions, [:api_key_id])
  end

  def down do
    drop table(:stored_change_transitions)

    drop index(:stored_changes, [:project_id, :state, "listed_at DESC", :change_id],
           name: :stored_changes_project_id_state_listed_at_index
         )

    drop index(:stored_changes, [:project_id, "listed_at DESC", :change_id],
           name: :stored_changes_project_id_listed_at_index
         )

    drop constraint(:stored_changes, :stored_changes_state_check)

    execute "DELETE FROM stored_changes WHERE latest_version IS NULL"

    execute """
    UPDATE stored_changes SET status = CASE
      WHEN state IN ('done') OR EXISTS (SELECT 1 FROM stored_change_versions v
        WHERE v.stored_change_id = stored_changes.id AND v.archived) THEN 'archived'
      WHEN state IN ('backlog', 'abandoned') THEN 'proposed'
      ELSE 'approved' END
    """

    execute """
    UPDATE stored_change_versions v SET status = c.status
    FROM stored_changes c WHERE v.stored_change_id = c.id AND v.status IS NULL
    """

    alter table(:stored_changes) do
      modify :status, :text, null: false
      modify :latest_version, :bigint, null: false
      modify :last_pushed_at, :utc_datetime_usec, null: false
      remove :state
      remove :title
      remove :approved_version
      remove :listed_at
    end

    alter table(:stored_change_versions) do
      modify :status, :text, null: false
      remove :archived
    end

    create index(:stored_changes, [:project_id, "last_pushed_at DESC", :change_id],
             name: :stored_changes_project_id_last_pushed_at_index
           )
  end
end
