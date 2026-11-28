defmodule GoodFlows.Repo.Migrations.CreateStoredChangeArtifacts do
  @moduledoc """
  Creates the artifact tables of stored changes:

    * `stored_change_objects`, one row per project and SHA-256 with the
      size and content type the first declaration fixed and the
      server-named object key. Deleting a row queues its object in
      `cache_object_deletions` (trigger), with `delete_after` the expiry of
      its last upload URL, so `GoodFlows.Caches.Sweep` removes it from the
      bucket even when an upload lands after its push expired.
    * `stored_change_version_artifacts`, the artifacts of each version
      (deleted with it), each naming its object.
    * `stored_change_pushes`, pending pushes with the body they will store
      and, once committed, the version and status the commit answered.
    * `stored_change_push_artifacts`, the artifacts each pending push
      declares, so cleanup keeps the objects of unexpired pushes.

  An object row is deleted only by `GoodFlows.StoredChanges.Sweep`, once
  no version and no unexpired push uses it.
  """
  use Ecto.Migration

  def up do
    create table(:stored_change_objects, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :sha256, :text, null: false
      add :size, :bigint, null: false
      add :content_type, :text, null: false
      add :object_key, :text, null: false
      add :verified, :boolean, null: false, default: false
      add :upload_expires_at, :utc_datetime_usec

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create unique_index(:stored_change_objects, [:project_id, :sha256])
    create unique_index(:stored_change_objects, [:object_key])

    create table(:stored_change_version_artifacts, primary_key: false) do
      add :version_id,
          references(:stored_change_versions, type: :binary_id, on_delete: :delete_all),
          primary_key: true

      add :path, :text, primary_key: true
      add :object_id, references(:stored_change_objects, type: :binary_id), null: false
    end

    create index(:stored_change_version_artifacts, [:object_id])

    create table(:stored_change_pushes, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :change_id, :text, null: false

      add :api_key_id, references(:api_keys, type: :binary_id, on_delete: :delete_all),
        null: false

      add :body_sha256, :binary, null: false
      add :body, :map, null: false
      add :status, :text, null: false
      add :expires_at, :utc_datetime_usec, null: false

      add :result_version_id,
          references(:stored_change_versions, type: :binary_id, on_delete: :delete_all)

      add :result_status, :text
      add :result_replaced, :bigint

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create index(:stored_change_pushes, [:project_id, :api_key_id, :body_sha256])
    create index(:stored_change_pushes, [:project_id, :change_id])
    create index(:stored_change_pushes, [:expires_at])
    create index(:stored_change_pushes, [:api_key_id])
    create index(:stored_change_pushes, [:result_version_id])

    create table(:stored_change_push_artifacts, primary_key: false) do
      add :push_id, references(:stored_change_pushes, type: :binary_id, on_delete: :delete_all),
        primary_key: true

      add :path, :text, primary_key: true
      add :object_id, references(:stored_change_objects, type: :binary_id), null: false
    end

    create index(:stored_change_push_artifacts, [:object_id])

    execute """
    CREATE FUNCTION stored_change_objects_queue_object_deletion() RETURNS trigger
    LANGUAGE plpgsql AS $$
    BEGIN
      INSERT INTO cache_object_deletions (object_key, inserted_at, delete_after)
      VALUES (OLD.object_key, timezone('UTC', now()),
              GREATEST(timezone('UTC', now()), COALESCE(OLD.upload_expires_at, timezone('UTC', now()))))
      ON CONFLICT DO NOTHING;
      RETURN OLD;
    END
    $$
    """

    execute """
    CREATE TRIGGER stored_change_objects_queue_object_deletion
    AFTER DELETE ON stored_change_objects
    FOR EACH ROW EXECUTE FUNCTION stored_change_objects_queue_object_deletion()
    """
  end

  def down do
    drop table(:stored_change_push_artifacts)
    drop table(:stored_change_pushes)
    drop table(:stored_change_version_artifacts)
    drop table(:stored_change_objects)
    execute "DROP FUNCTION stored_change_objects_queue_object_deletion()"
  end
end
