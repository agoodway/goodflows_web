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

    belongs_to :project, Project
    belongs_to :api_key, ApiKey

    timestamps(type: :utc_datetime_usec)
  end
end
