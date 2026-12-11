defmodule GoodFlows.Repo.Migrations.IndexPublishedReleases do
  @moduledoc "Indexes the public release order, including the tie-breaker."
  use Ecto.Migration

  def change do
    create index(:releases, [:project_id, "published_at DESC", "id DESC"],
             name: :releases_project_id_published_at_index,
             where: "status = 'published'"
           )
  end
end
