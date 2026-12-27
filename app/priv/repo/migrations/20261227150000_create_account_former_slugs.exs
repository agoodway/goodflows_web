defmodule GoodFlows.Repo.Migrations.CreateAccountFormerSlugs do
  @moduledoc """
  Slugs an account used before a rename. Each one still leads to the account
  and cannot be taken by another.
  """
  use Ecto.Migration

  def change do
    create table(:account_former_slugs, primary_key: false) do
      add :slug, :string, primary_key: true

      add :account_id, references(:accounts, type: :binary_id, on_delete: :delete_all),
        null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:account_former_slugs, [:account_id])
  end
end
