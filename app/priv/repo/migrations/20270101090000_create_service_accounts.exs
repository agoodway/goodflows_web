defmodule GoodFlows.Repo.Migrations.CreateServiceAccounts do
  use Ecto.Migration

  def change do
    # A service identity is a user row with no email, password or login. Every
    # existing user stays a person with an email.
    alter table(:users) do
      add :service, :boolean, null: false, default: false
      modify :email, :citext, null: true, from: {:citext, null: false}
    end

    create constraint(:users, :users_person_has_email,
             check: "service OR email IS NOT NULL",
             comment: "a person signs in with an email"
           )

    create constraint(:users, :users_service_has_no_login,
             check: "NOT service OR (email IS NULL AND hashed_password IS NULL)"
           )

    create table(:service_accounts, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :account_id, references(:accounts, type: :binary_id, on_delete: :delete_all),
        null: false

      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :purpose, :string
      add :status, :string, null: false, default: "active"
      add :created_by_user_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :revoked_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index(:service_accounts, [:user_id])

    create unique_index(:service_accounts, ["account_id", "lower(name)"],
             name: :service_accounts_account_id_name_index
           )

    create table(:service_assignments, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :service_account_id,
          references(:service_accounts, type: :binary_id, on_delete: :delete_all),
          null: false

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :role, :string, null: false, default: "reader"

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:service_assignments, [:service_account_id, :project_id])
    create index(:service_assignments, [:project_id])

    create table(:service_grants, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :service_account_id,
          references(:service_accounts, type: :binary_id, on_delete: :delete_all),
          null: false

      add :client_id, :string, null: false
      add :client_name, :string
      add :resource, :text, null: false
      add :approved_by_user_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :approved_by_email, :string, null: false
      add :status, :string, null: false, default: "active"
      add :ended_at, :utc_datetime_usec
      add :ended_reason, :string

      timestamps(type: :utc_datetime_usec)
    end

    create index(:service_grants, [:service_account_id])

    create table(:service_grant_projects, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :grant_id, references(:service_grants, type: :binary_id, on_delete: :delete_all),
        null: false

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :scopes, {:array, :string}, null: false, default: []
      add :original_scopes, {:array, :string}, null: false, default: []
      add :status, :string, null: false, default: "active"
      add :removed_at, :utc_datetime_usec
      add :removed_reason, :string

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:service_grant_projects, [:grant_id, :project_id])
    create index(:service_grant_projects, [:project_id])

    create table(:service_account_activities, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :service_account_id,
          references(:service_accounts, type: :binary_id, on_delete: :delete_all),
          null: false

      add :actor_user_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :actor_label, :string
      add :action, :string, null: false
      add :detail, :text

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create index(:service_account_activities, [:service_account_id, :inserted_at])

    # The grant a service token belongs to. A token of a person has none.
    alter table(:oauth_tokens) do
      add :service_grant_id,
          references(:service_grants, type: :binary_id, on_delete: :delete_all)
    end

    create index(:oauth_tokens, [:service_grant_id])
  end
end
