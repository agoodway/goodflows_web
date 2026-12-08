defmodule GoodFlows.Repo.Migrations.CreateReleases do
  @moduledoc """
  Creates `releases` (one row per version of a project, `draft` until
  published) and `release_files` (one row per declared file, deleted with
  its release). A release blocks its project's deletion.

  Deleting a file row queues its object in `cache_object_deletions`
  (trigger), with `delete_after` the expiry of its last upload URL, so
  `GoodFlows.Caches.Sweep` removes it from the bucket like a cache object.
  """
  use Ecto.Migration

  def up do
    create table(:releases, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :project_id, references(:projects, type: :binary_id), null: false
      add :version, :text, null: false
      add :commit, :text, null: false
      add :notes, :text, null: false, default: ""
      add :status, :text, null: false
      add :digest, :binary, null: false
      add :file_count, :integer, null: false
      add :expires_at, :utc_datetime_usec
      add :published_at, :utc_datetime_usec
      add :account_user_id, references(:account_users, type: :binary_id, on_delete: :nilify_all)
      add :api_key_id, references(:api_keys, type: :binary_id, on_delete: :nilify_all)

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create unique_index(:releases, [:project_id, :version])

    create index(:releases, [:project_id, "inserted_at DESC", "id DESC"],
             name: :releases_project_id_inserted_at_index
           )

    create index(:releases, [:expires_at], where: "status = 'draft'")
    create index(:releases, [:account_user_id])
    create index(:releases, [:api_key_id])

    create table(:release_files, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :release_id, references(:releases, type: :binary_id, on_delete: :delete_all),
        null: false

      add :name, :text, null: false
      add :object_key, :text, null: false
      add :size, :bigint, null: false
      add :sha256, :text, null: false
      add :content_type, :text, null: false
      add :upload_expires_at, :utc_datetime_usec
    end

    create unique_index(:release_files, [:release_id, :name])
    create unique_index(:release_files, [:object_key])

    execute """
    CREATE FUNCTION release_files_queue_object_deletion() RETURNS trigger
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
    CREATE TRIGGER release_files_queue_object_deletion
    AFTER DELETE ON release_files
    FOR EACH ROW EXECUTE FUNCTION release_files_queue_object_deletion()
    """
  end

  def down do
    drop table(:release_files)
    drop table(:releases)
    execute "DROP FUNCTION release_files_queue_object_deletion()"
  end
end
