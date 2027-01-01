defmodule GoodFlows.Webhooks.Webhook do
  @moduledoc """
  One webhook of a project: where events of one change request (or of
  every change request, when `change_request_number` is nil) of the given
  `types` (every type when empty) are delivered.

  `url` is stored encrypted and redacted from `inspect`; `url_sha256` is
  the hex SHA-256 of the submitted URL bytes, which registrations match
  on, and `url_host` is the only part of the URL ever shown. `api_key_id`
  is the key that last registered it. `deliver_after_event_id` is the
  highest event id of the project when it was registered (or registered
  again while disabled): only later events are delivered. `paused_until`
  holds deliveries after a `429`, and `lease_token` and `lease_until`
  mark the node delivering to it, so one delivery is in flight at a time.
  The `last_delivery_*` fields describe the latest attempt.

  A service subscription (`GoodFlows.ServiceWebhooks`) has
  `service_grant_id`, the OAuth grant that owns it, and no `api_key_id`.
  Its `state` is `awaiting_key`, `verifying`, `active` or `disabled`; the
  `setup_*` fields hold its current setup link (the token's SHA-256 only),
  `setup_generation` counts its registrations, and the `probe_*` and
  `ping_*` fields its verification ping. REST reads only webhooks without
  a grant.
  """
  use Ecto.Schema

  alias GoodFlows.Accounts.ApiKey
  alias GoodFlows.Projects.Project

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "project_webhooks" do
    field :change_request_number, :integer
    field :types, {:array, :string}, default: []
    field :url, GoodFlows.Encrypted.Binary, redact: true
    field :url_sha256, :string
    field :url_host, :string
    field :auth_token, GoodFlows.Encrypted.Binary, redact: true
    field :signing_secret, GoodFlows.Encrypted.Binary, redact: true
    field :previous_signing_secret, GoodFlows.Encrypted.Binary, redact: true
    field :signing_secret_rotated_at, :utc_datetime_usec
    field :state, :string, default: "active"
    field :disabled_reason, :string
    field :disabled_at, :utc_datetime_usec
    field :deliver_after_event_id, :integer, default: 0
    field :paused_until, :utc_datetime_usec
    field :lease_token, :binary_id
    field :lease_until, :utc_datetime_usec
    field :last_delivery_event_id, :integer
    field :last_delivery_at, :utc_datetime_usec
    field :last_delivery_status, :integer
    field :last_delivery_error, :string
    field :setup_token_sha256, :string, redact: true
    field :setup_expires_at, :utc_datetime_usec
    field :setup_used_at, :utc_datetime_usec
    field :setup_generation, :integer, default: 0
    field :probe_attempts, :integer, default: 0
    field :probe_next_at, :utc_datetime_usec
    field :probe_deadline_at, :utc_datetime_usec
    field :ping_status, :integer
    field :ping_at, :utc_datetime_usec
    field :ping_error, :string

    belongs_to :project, Project
    belongs_to :api_key, ApiKey
    belongs_to :service_grant, GoodFlows.ServiceAccounts.Grant
    belongs_to :service_user, GoodFlows.Accounts.User
    belongs_to :destination, GoodFlows.ServiceWebhooks.Destination

    timestamps(type: :utc_datetime_usec)
  end
end
