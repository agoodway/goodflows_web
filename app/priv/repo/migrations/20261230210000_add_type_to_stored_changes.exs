defmodule GoodFlows.Repo.Migrations.AddTypeToStoredChanges do
  @moduledoc """
  Adds `type` (`feature`, `fix` or `chore`) to `stored_change_versions`,
  as read from the version's `change.md`, and to `stored_changes`, the
  latest version's or, before the first push, the one the change was
  created with. Both columns are nullable without a default, a
  catalog-only change. NULL marks a row stored by a server that did not
  read types; it reads as `feature`, and nothing is backfilled, so a gate
  can tell such a version from one whose type was read.

  A trigger copies each new version's `type` to its change. The previous
  release, which still runs while this one is deployed, stores versions
  without a type; the trigger keeps the change from showing the type of
  an older version then.

  A second trigger refuses an archived version whose type differs from the
  approved version's, NULL reading as `feature` on both sides. This release
  answers that with a `422` first; the previous one, which checks only the
  scenarios, would archive an approved fix or chore as a feature.

  `up` locks `stored_changes` before `stored_change_versions`, the order a
  push takes them in, and gives up after 5 seconds of waiting for a lock
  instead of holding up traffic; run it again then.

  The rollback is for development only. In production the columns stay
  when the code is rolled back: dropping them would lose the types.
  """
  use Ecto.Migration

  def up do
    execute "SET LOCAL lock_timeout = '5s'"

    alter table(:stored_changes) do
      add :type, :string
    end

    alter table(:stored_change_versions) do
      add :type, :string
    end

    execute """
    CREATE FUNCTION stored_change_versions_copy_type() RETURNS trigger AS $$
    BEGIN
      UPDATE stored_changes SET type = NEW.type
      WHERE id = NEW.stored_change_id AND type IS DISTINCT FROM NEW.type;
      RETURN NULL;
    END;
    $$ LANGUAGE plpgsql
    """

    execute """
    CREATE TRIGGER stored_change_versions_copy_type
    AFTER INSERT ON stored_change_versions
    FOR EACH ROW EXECUTE FUNCTION stored_change_versions_copy_type()
    """

    execute """
    CREATE FUNCTION stored_change_versions_keep_approved_type() RETURNS trigger AS $$
    DECLARE
      approved_type text;
    BEGIN
      SELECT COALESCE(v.type, 'feature') INTO approved_type
      FROM stored_changes c
      JOIN stored_change_versions v
        ON v.stored_change_id = c.id AND v.version = c.approved_version
      WHERE c.id = NEW.stored_change_id;

      IF approved_type <> COALESCE(NEW.type, 'feature') THEN
        RAISE EXCEPTION 'an archived version must keep the approved version''s type, %', approved_type
          USING ERRCODE = 'check_violation',
                HINT = 'set type in change.md to the approved version''s type and push again to a server that reads types';
      END IF;

      RETURN NEW;
    END;
    $$ LANGUAGE plpgsql
    """

    execute """
    CREATE TRIGGER stored_change_versions_keep_approved_type
    BEFORE INSERT ON stored_change_versions
    FOR EACH ROW WHEN (NEW.archived)
    EXECUTE FUNCTION stored_change_versions_keep_approved_type()
    """
  end

  def down do
    execute "DROP TRIGGER stored_change_versions_keep_approved_type ON stored_change_versions"
    execute "DROP FUNCTION stored_change_versions_keep_approved_type()"
    execute "DROP TRIGGER stored_change_versions_copy_type ON stored_change_versions"
    execute "DROP FUNCTION stored_change_versions_copy_type()"

    alter table(:stored_changes) do
      remove :type
    end

    alter table(:stored_change_versions) do
      remove :type
    end
  end
end
