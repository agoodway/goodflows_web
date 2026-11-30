defmodule GoodFlows.Repo.Migrations.CreateProjectWebhooks do
  @moduledoc """
  Creates the project event webhooks (`GoodFlows.Webhooks`):

  - `project_webhooks`: one row per project, URL and change request. The
    URL is stored encrypted; `url_sha256` (of the submitted bytes) is what
    registrations match on, with a null change request matching null.
  - `project_webhook_outbox`: one row per event recorded while the project
    had an active webhook, written in the event's transaction and fanned
    out to deliveries after commit.
  - `project_webhook_deliveries`: the deliveries a webhook still owes.

  Everything goes with its project, webhook or event, so webhooks never
  block project deletion.
  """
  use Ecto.Migration

  def change do
    create table(:project_webhooks, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :project_id, references(:projects, type: :binary_id, on_delete: :delete_all),
        null: false

      add :change_request_number, :bigint
      add :types, {:array, :text}, null: false, default: []
      add :url, :binary, null: false
      add :url_sha256, :text, null: false
      add :url_host, :text, null: false
      add :state, :text, null: false, default: "active"
      add :disabled_reason, :text
      add :disabled_at, :utc_datetime_usec
      add :api_key_id, references(:api_keys, type: :binary_id, on_delete: :nilify_all)
      add :deliver_after_event_id, :bigint, null: false, default: 0
      add :paused_until, :utc_datetime_usec
      add :lease_token, :binary_id
      add :lease_until, :utc_datetime_usec
      add :last_delivery_event_id, :bigint
      add :last_delivery_at, :utc_datetime_usec
      add :last_delivery_status, :integer
      add :last_delivery_error, :text

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(
             :project_webhooks,
             [:project_id, :url_sha256, "(COALESCE(change_request_number, 0))"],
             name: :project_webhooks_identity_index
           )

    create index(:project_webhooks, [:api_key_id])
    create index(:project_webhooks, [:state, :disabled_at])

    create table(:project_webhook_outbox, primary_key: false) do
      add :event_id, references(:project_events, type: :bigint, on_delete: :delete_all),
        primary_key: true
    end

    create table(:project_webhook_deliveries) do
      add :webhook_id,
          references(:project_webhooks, type: :binary_id, on_delete: :delete_all),
          null: false

      add :event_id, references(:project_events, type: :bigint, on_delete: :delete_all),
        null: false

      add :attempts, :integer, null: false, default: 0
      add :next_attempt_at, :utc_datetime_usec, null: false
      add :expires_at, :utc_datetime_usec, null: false
      add :inserted_at, :utc_datetime_usec, null: false, default: fragment("now()")
    end

    create unique_index(:project_webhook_deliveries, [:webhook_id, :event_id])
    create index(:project_webhook_deliveries, [:next_attempt_at])
    create index(:project_webhook_deliveries, [:event_id])
  end
end
