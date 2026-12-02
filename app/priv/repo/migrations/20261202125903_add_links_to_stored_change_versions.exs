defmodule GoodFlows.Repo.Migrations.AddLinksToStoredChangeVersions do
  @moduledoc """
  Adds `links` to `stored_change_versions`: the `links` object of the
  version's `change.md` front matter (`tickets` and `threads`, as given)
  when it passes the workflow-run `links` rules, and NULL otherwise.

  The column is nullable without a default, a catalog-only change, so
  existing rows are not rewritten. Versions stored before this migration
  read back NULL whatever their stored `change.md` holds; there is no
  backfill.

  The rollback is for development only. In production the column stays
  when the code is rolled back: dropping it would lose the links of
  versions stored since, and the stored `change.md` is not re-read.
  """
  use Ecto.Migration

  def change do
    alter table(:stored_change_versions) do
      add :links, :map
    end
  end
end
