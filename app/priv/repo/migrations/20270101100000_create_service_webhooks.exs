defmodule GoodFlows.Repo.Migrations.CreateServiceWebhooks do
  @moduledoc """
  Webhooks a service identity's OAuth grant registers over MCP
  (`GoodFlows.ServiceWebhooks`), kept in `project_webhooks` so they share
  delivery, signing and cleanup with REST webhooks:

  - `service_grant_id` marks a service subscription and names the grant
    that owns it; it goes with the grant. REST webhooks keep it null, and
    every REST route reads only those. `service_user_id` is the service
    user whose own events the subscription skips. `destination_id` is the
    approved destination it was registered to (null for the built-in
    Grok pattern).
  - The `setup_*` columns hold the current setup link, as the SHA-256 of
    its token only, with its expiry and use; `setup_generation` grows with
    every registration, so an older link or ping result never applies.
  - The `probe_*` and `ping_*` columns hold the verification ping.

  REST and service subscriptions each have their own identity index, so
  neither can match the other's row.

  `service_webhook_destinations` holds the exact URLs an owner or admin
  approved for an account, encrypted, with their host and SHA-256.
  """
  use Ecto.Migration

  def change do
    create table(:service_webhook_destinations, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :account_id, references(:accounts, type: :binary_id, on_delete: :delete_all),
        null: false

      add :url, :binary, null: false
      add :url_sha256, :text, null: false
      add :url_host, :text, null: false
      add :approved_by_user_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :approved_by_email, :text

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:service_webhook_destinations, [:account_id, :url_sha256])

    alter table(:project_webhooks) do
      add :service_grant_id,
          references(:service_grants, type: :binary_id, on_delete: :delete_all)

      add :service_user_id, references(:users, type: :binary_id, on_delete: :delete_all)

      add :destination_id,
          references(:service_webhook_destinations, type: :binary_id, on_delete: :nilify_all)

      add :setup_token_sha256, :text
      add :setup_expires_at, :utc_datetime_usec
      add :setup_used_at, :utc_datetime_usec
      add :setup_generation, :integer, null: false, default: 0
      add :probe_attempts, :integer, null: false, default: 0
      add :probe_next_at, :utc_datetime_usec
      add :probe_deadline_at, :utc_datetime_usec
      add :ping_status, :integer
      add :ping_at, :utc_datetime_usec
      add :ping_error, :text
    end

    drop index(
           :project_webhooks,
           [:project_id, :url_sha256, "(COALESCE(change_request_number, 0))"],
           name: :project_webhooks_identity_index
         )

    create unique_index(
             :project_webhooks,
             [:project_id, :url_sha256, "(COALESCE(change_request_number, 0))"],
             name: :project_webhooks_identity_index,
             where: "service_grant_id IS NULL"
           )

    create unique_index(
             :project_webhooks,
             [:project_id, :url_sha256, "(COALESCE(change_request_number, 0))"],
             name: :project_webhooks_service_identity_index,
             where: "service_grant_id IS NOT NULL"
           )

    create unique_index(:project_webhooks, [:setup_token_sha256])
    create index(:project_webhooks, [:service_grant_id])
    create index(:project_webhooks, [:destination_id])
    create index(:project_webhooks, [:state, :probe_next_at])
  end
end
