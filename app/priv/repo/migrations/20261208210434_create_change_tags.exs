defmodule GoodFlows.Repo.Migrations.CreateChangeTags do
  @moduledoc """
  Creates `project_tags`, the tags of a project, each with a `name` unique
  per project ignoring case and a `color`, and `stored_change_tags`, the
  links between stored changes and tags. Deleting a project deletes its
  tags, and deleting a tag or a change deletes its links, so no change is
  ever linked to a tag that no longer exists.
  """
  use Ecto.Migration

  def change do
    create table(:project_tags, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :name, :text, null: false
      add :color, :text, null: false, default: "gray"

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:project_tags, ["project_id", "lower(name)"],
             name: :project_tags_project_id_lower_name_index
           )

    create table(:stored_change_tags, primary_key: false) do
      add :stored_change_id,
          references(:stored_changes, type: :binary_id, on_delete: :delete_all),
          null: false,
          primary_key: true

      add :tag_id, references(:project_tags, type: :binary_id, on_delete: :delete_all),
        null: false,
        primary_key: true
    end

    create index(:stored_change_tags, [:tag_id, :stored_change_id])
  end
end
