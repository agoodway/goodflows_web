defmodule GoodFlows.Repo.Migrations.AddWorkFieldsToStoredChanges do
  @moduledoc """
  Gives stored changes their work fields: an `assignee_id` (a membership
  of the account), a `priority` (0 `none` to 4 `urgent`), a `rank` in the
  project's one board order, and `updated_at`, the time of the last field
  edit, push or move.

  Existing changes get no assignee, priority `none`, ranks in creation
  order with room between them, and an `updated_at` equal to the latest of
  their creation time, latest push time and newest recorded move. `rank`
  is unique per project; the constraint is deferrable, so a renumbering
  `UPDATE` is checked once at its end, not row by row. `listed_at` stays
  and is still written, so the previous release can read the rows, but
  the lists order by `updated_at` now, so its indexes are replaced.

  The previous release creates changes without `rank` or `updated_at`
  while this migration's release deploys and after a rollback, so a
  `BEFORE INSERT` trigger places a change inserted without a `rank` last
  in its project, under the project's rank lock, and sets a missing
  `updated_at` to the creation time. Its pushes and moves leave
  `updated_at` alone, so on an update that does not change `updated_at`,
  the trigger sets it to the new `listed_at` when a push changed that,
  and to the current time when a move changed `state`.

  `stored_change_rank_renumbers` records each renumbering of a run of
  ranks (the window it rewrote, and the run's ranks before and after), so
  a `sort=rank` list cursor read before it still continues from the same
  place.

  Deleting a membership outside `GoodFlows.Accounts.remove_user_from_account/2`
  (a user delete cascading to it) still unassigns its changes
  (`ON DELETE SET NULL`), since `ON DELETE RESTRICT` would refuse deleting
  an account whose changes are assigned.
  """
  use Ecto.Migration

  # Match `GoodFlows.StoredChanges`' rank gap and rank lock key.
  @gap 4_294_967_296

  def up do
    alter table(:stored_changes) do
      add :assignee_id, references(:account_users, type: :binary_id, on_delete: :nilify_all)
      add :priority, :smallint, null: false, default: 0
      add :rank, :bigint
      add :updated_at, :utc_datetime_usec
    end

    flush()

    execute """
    UPDATE stored_changes c SET updated_at = GREATEST(
      c.inserted_at,
      c.last_pushed_at,
      (SELECT max(t.inserted_at) FROM stored_change_transitions t WHERE t.stored_change_id = c.id))
    """

    execute """
    UPDATE stored_changes c SET rank = r.n * #{@gap}
    FROM (SELECT id, row_number() OVER (PARTITION BY project_id ORDER BY inserted_at, change_id) AS n
          FROM stored_changes) r
    WHERE c.id = r.id
    """

    alter table(:stored_changes) do
      modify :rank, :bigint, null: false
      modify :updated_at, :utc_datetime_usec, null: false
    end

    execute """
    CREATE FUNCTION stored_changes_default_work_fields() RETURNS trigger
    LANGUAGE plpgsql AS $$
    BEGIN
      IF TG_OP = 'UPDATE' THEN
        IF NEW.updated_at IS NOT DISTINCT FROM OLD.updated_at THEN
          IF NEW.listed_at IS DISTINCT FROM OLD.listed_at THEN
            NEW.updated_at := NEW.listed_at;
          ELSIF NEW.state IS DISTINCT FROM OLD.state THEN
            NEW.updated_at := timezone('UTC', clock_timestamp());
          END IF;
        END IF;
        RETURN NEW;
      END IF;
      IF NEW.rank IS NULL THEN
        PERFORM pg_advisory_xact_lock(
          hashtextextended('stored_change_ranks:' || NEW.project_id::text, 0));
        SELECT coalesce(max(rank), 0) + #{@gap} INTO NEW.rank
          FROM stored_changes WHERE project_id = NEW.project_id;
      END IF;
      IF NEW.updated_at IS NULL THEN
        NEW.updated_at := NEW.inserted_at;
      END IF;
      RETURN NEW;
    END
    $$
    """

    execute """
    CREATE TRIGGER stored_changes_default_work_fields
    BEFORE INSERT OR UPDATE OF listed_at, state ON stored_changes
    FOR EACH ROW EXECUTE FUNCTION stored_changes_default_work_fields()
    """

    create table(:stored_change_rank_renumbers) do
      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :lo, :bigint, null: false
      add :hi, :bigint, null: false
      add :old_ranks, {:array, :bigint}, null: false
      add :new_ranks, {:array, :bigint}, null: false

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create index(:stored_change_rank_renumbers, [:project_id, :id])

    create constraint(:stored_changes, :stored_changes_priority_check,
             check: "priority BETWEEN 0 AND 4"
           )

    execute """
    ALTER TABLE stored_changes ADD CONSTRAINT stored_changes_project_id_rank_key
    UNIQUE (project_id, rank) DEFERRABLE INITIALLY IMMEDIATE
    """

    drop index(:stored_changes, [:project_id, :state, "listed_at DESC", :change_id],
           name: :stored_changes_project_id_state_listed_at_index
         )

    drop index(:stored_changes, [:project_id, "listed_at DESC", :change_id],
           name: :stored_changes_project_id_listed_at_index
         )

    create index(:stored_changes, [:project_id, "updated_at DESC", :change_id],
             name: :stored_changes_project_id_updated_at_index
           )

    create index(:stored_changes, [:project_id, :state, "updated_at DESC", :change_id],
             name: :stored_changes_project_id_state_updated_at_index
           )

    # Leads with assignee_id so unassigning a removed member finds its
    # changes across the account's projects.
    create index(:stored_changes, [:assignee_id, :project_id, "updated_at DESC", :change_id],
             name: :stored_changes_assignee_id_updated_at_index
           )

    create index(:stored_changes, [:project_id, "priority DESC", "updated_at DESC", :change_id],
             name: :stored_changes_project_id_priority_updated_at_index
           )
  end

  def down do
    drop index(:stored_changes, [:project_id, "priority DESC", "updated_at DESC", :change_id],
           name: :stored_changes_project_id_priority_updated_at_index
         )

    drop index(:stored_changes, [:assignee_id, :project_id, "updated_at DESC", :change_id],
           name: :stored_changes_assignee_id_updated_at_index
         )

    drop index(:stored_changes, [:project_id, :state, "updated_at DESC", :change_id],
           name: :stored_changes_project_id_state_updated_at_index
         )

    drop index(:stored_changes, [:project_id, "updated_at DESC", :change_id],
           name: :stored_changes_project_id_updated_at_index
         )

    create index(:stored_changes, [:project_id, "listed_at DESC", :change_id],
             name: :stored_changes_project_id_listed_at_index
           )

    create index(:stored_changes, [:project_id, :state, "listed_at DESC", :change_id],
             name: :stored_changes_project_id_state_listed_at_index
           )

    execute "ALTER TABLE stored_changes DROP CONSTRAINT stored_changes_project_id_rank_key"
    drop constraint(:stored_changes, :stored_changes_priority_check)
    drop table(:stored_change_rank_renumbers)
    execute "DROP TRIGGER stored_changes_default_work_fields ON stored_changes"
    execute "DROP FUNCTION stored_changes_default_work_fields()"

    alter table(:stored_changes) do
      remove :assignee_id
      remove :priority
      remove :rank
      remove :updated_at
    end
  end
end
