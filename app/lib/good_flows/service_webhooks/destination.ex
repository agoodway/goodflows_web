defmodule GoodFlows.ServiceWebhooks.Destination do
  @moduledoc """
  An exact URL an owner or admin approved as a service webhook destination
  for the account. The URL is stored encrypted and redacted from
  `inspect`; pages show only `url_host` and a fingerprint of `url_sha256`.
  """
  use Ecto.Schema

  alias GoodFlows.Accounts.{Account, User}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @type t :: %__MODULE__{}

  schema "service_webhook_destinations" do
    field :url, GoodFlows.Encrypted.Binary, redact: true
    field :url_sha256, :string
    field :url_host, :string
    field :approved_by_email, :string

    belongs_to :account, Account
    belongs_to :approved_by, User, foreign_key: :approved_by_user_id

    timestamps(type: :utc_datetime_usec)
  end
end
