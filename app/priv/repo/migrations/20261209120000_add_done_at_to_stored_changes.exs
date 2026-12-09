defmodule GoodFlows.Repo.Migrations.AddDoneAtToStoredChanges do
  @moduledoc """
  Adds `stored_changes.done_at`, the time a change entered `done`, which
  orders the board's Done column newest first. A change already in `done`
  gets the time of its newest recorded move into `done`, or, when it has
  none (migrated to Done by add-change-states), its latest version's push
  time, or its creation time when it has no version. From then on a
  trigger stamps `done_at` whenever a change enters `done`, and clears it
  when one leaves.

  An index serves the Done column by `done_at`; the other columns read
  the board order through the `(project_id, rank)` key.
  """
  use Ecto.Migration

  def up do
    alter table(:stored_changes) do
      add :done_at, :utc_datetime_usec
    end

    execute """
    UPDATE stored_changes c
    SET done_at = coalesce(
      (SELECT max(t.inserted_at) FROM stored_change_transitions t
       WHERE t.stored_change_id = c.id AND t.to_state = 'done'),
      c.last_pushed_at,
      c.inserted_at)
    WHERE c.state = 'done'
    """

    # Every write that puts a change into done, whichever release makes
    # it, stamps the time it entered done.
    execute """
    CREATE FUNCTION stored_changes_stamp_done_at() RETURNS trigger AS $$
    BEGIN
      IF NEW.state = 'done' AND (TG_OP = 'INSERT' OR OLD.state IS DISTINCT FROM 'done') THEN
        NEW.done_at := clock_timestamp();
      ELSIF NEW.state <> 'done' THEN
        NEW.done_at := NULL;
      END IF;
      RETURN NEW;
    END;
    $$ LANGUAGE plpgsql
    """

    execute """
    CREATE TRIGGER stored_changes_stamp_done_at
    BEFORE INSERT OR UPDATE OF state ON stored_changes
    FOR EACH ROW EXECUTE FUNCTION stored_changes_stamp_done_at()
    """

    create index(:stored_changes, [:project_id, "done_at DESC", :change_id],
             name: :stored_changes_project_id_done_at_index,
             where: "state = 'done'"
           )
  end

  def down do
    execute "DROP TRIGGER stored_changes_stamp_done_at ON stored_changes"
    execute "DROP FUNCTION stored_changes_stamp_done_at()"

    drop index(:stored_changes, [:project_id, "done_at DESC", :change_id],
           name: :stored_changes_project_id_done_at_index
         )

    alter table(:stored_changes) do
      remove :done_at
    end
  end
end
