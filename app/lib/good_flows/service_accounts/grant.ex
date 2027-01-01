defmodule GoodFlows.ServiceAccounts.Grant do
  @moduledoc """
  One OAuth connection an owner or admin approved for a service identity:
  the client, the account MCP resource, who approved it, and one entry per
  selected project with the scopes chosen for it. The approver is kept by
  email too, so the record survives their departure.
  """
  use Ecto.Schema

  alias GoodFlows.Accounts.User
  alias GoodFlows.ServiceAccounts.{GrantProject, ServiceAccount}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @type t :: %__MODULE__{}

  schema "service_grants" do
    field :client_id, :string
    field :client_name, :string
    field :resource, :string
    field :approved_by_email, :string
    field :status, Ecto.Enum, values: [:active, :ended], default: :active
    field :ended_at, :utc_datetime_usec
    field :ended_reason, :string

    belongs_to :service_account, ServiceAccount
    belongs_to :approved_by, User, foreign_key: :approved_by_user_id
    has_many :projects, GrantProject

    timestamps(type: :utc_datetime_usec)
  end
end
