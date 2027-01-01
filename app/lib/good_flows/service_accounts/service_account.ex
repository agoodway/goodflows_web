defmodule GoodFlows.ServiceAccounts.ServiceAccount do
  @moduledoc """
  A service identity of an account: a user row with no email, password or
  login, holding one plain membership that is never promoted. It can act
  only through OAuth grants an owner or admin approves, on the projects
  assigned to it.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias GoodFlows.Accounts.{Account, User}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @type t :: %__MODULE__{}

  @statuses [:active, :suspended, :revoked]

  schema "service_accounts" do
    field :name, :string
    field :purpose, :string
    field :status, Ecto.Enum, values: @statuses, default: :active
    field :revoked_at, :utc_datetime

    belongs_to :account, Account
    belongs_to :user, User
    belongs_to :created_by, User, foreign_key: :created_by_user_id

    has_many :assignments, GoodFlows.ServiceAccounts.Assignment
    has_many :grants, GoodFlows.ServiceAccounts.Grant

    timestamps(type: :utc_datetime)
  end

  @max_name 40
  @max_purpose 120

  @doc "The name and purpose an owner or admin gives a new service identity."
  def create_changeset(service, attrs) do
    service
    |> cast(attrs, [:name, :purpose])
    |> update_change(:name, &trim/1)
    |> update_change(:purpose, &trim/1)
    |> validate_required([:name], message: "Enter a name.")
    |> validate_length(:name, max: @max_name, message: "Use at most #{@max_name} characters.")
    |> validate_length(:purpose,
      max: @max_purpose,
      message: "Use at most #{@max_purpose} characters."
    )
    |> unique_constraint(:name,
      name: :service_accounts_account_id_name_index,
      message: "That name is already in use in this account. Choose another name."
    )
  end

  defp trim(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp trim(value), do: value
end
