defmodule GoodFlows.ServiceAccounts.Activity do
  @moduledoc """
  What happened to a service identity and who did it. The actor's label is
  kept with the row, so the history outlives the actor's membership.
  """
  use Ecto.Schema

  alias GoodFlows.Accounts.User
  alias GoodFlows.ServiceAccounts.ServiceAccount

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @type t :: %__MODULE__{}

  schema "service_account_activities" do
    field :actor_label, :string
    field :action, :string
    field :detail, :string

    belongs_to :service_account, ServiceAccount
    belongs_to :actor_user, User

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
