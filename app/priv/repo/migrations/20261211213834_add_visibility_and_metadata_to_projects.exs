defmodule GoodFlows.Repo.Migrations.AddVisibilityAndMetadataToProjects do
  use Ecto.Migration

  def change do
    alter table(:projects) do
      add :visibility, :text, null: false, default: "private"
      add :name, :text
      add :description, :text
      add :homepage_url, :text
      add :repository_url, :text
      add :install_command, :text
    end

    create constraint(:projects, :projects_visibility_check,
             check: "visibility IN ('private', 'public')"
           )
  end
end
