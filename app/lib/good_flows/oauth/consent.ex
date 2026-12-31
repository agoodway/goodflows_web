defmodule GoodFlows.Oauth.Consent do
  @moduledoc """
  What a user last allowed a client per exact account resource. The consent
  screen starts from it; it never stands in for asking.
  """

  use Ecto.Schema

  import Ecto.Changeset
  import Ecto.Query

  alias GoodFlows.Accounts.{Account, User}
  alias GoodFlows.Oauth
  alias GoodFlows.Repo

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "oauth_consents" do
    field :client_id, :string
    field :resource, :string
    field :scopes, {:array, :string}, default: []
    field :identity_basis, :string, default: "preregistered"

    belongs_to :user, User

    timestamps(type: :utc_datetime)
  end

  @type t :: %__MODULE__{}

  @doc """
  The scopes `user` granted `client_id` the last time they allowed it for
  `account`, or `[]`. An account renamed since has a grant per URL the client
  used, so the newest of them counts.
  """
  @spec last_granted(User.t(), String.t(), Account.t()) :: [String.t()]
  def last_granted(%User{id: user_id}, client_id, %Account{id: account_id})
      when is_binary(client_id) do
    Repo.all(
      from c in __MODULE__,
        where: c.user_id == ^user_id and c.client_id == ^client_id,
        order_by: [desc: c.updated_at]
    )
    |> Enum.find_value([], fn consent ->
      case Oauth.fetch_account_resource(consent.resource) do
        {:ok, %Account{id: ^account_id}} -> consent.scopes
        _other_account -> nil
      end
    end)
  end

  @doc """
  Upserts a stored grant for `user` + `client_id` + `resource` with the given scopes.
  """
  @spec grant!(User.t(), String.t(), [String.t()], String.t(), atom() | String.t()) :: t()
  def grant!(%User{id: user_id}, client_id, scopes, resource, basis \\ "preregistered")
      when is_binary(client_id) and is_list(scopes) and is_binary(resource) do
    scopes =
      scopes
      |> Enum.filter(&(&1 in Oauth.scopes()))
      |> Enum.uniq()

    %__MODULE__{user_id: user_id}
    |> changeset(%{
      client_id: client_id,
      resource: resource,
      scopes: scopes,
      identity_basis: to_string(basis)
    })
    |> Repo.insert!(
      on_conflict: {:replace, [:scopes, :identity_basis, :updated_at]},
      conflict_target: [:user_id, :client_id, :resource]
    )
  end

  @doc "Deletes remembered grants for a stored client identifier."
  @spec revoke_for_client(String.t()) :: non_neg_integer()
  def revoke_for_client(client_id) when is_binary(client_id) do
    {count, _} = Repo.delete_all(from c in __MODULE__, where: c.client_id == ^client_id)
    count
  end

  defp changeset(consent, attrs) do
    consent
    |> cast(attrs, [:client_id, :resource, :scopes, :identity_basis])
    |> validate_required([:user_id, :client_id, :resource, :scopes])
    |> unique_constraint([:user_id, :client_id, :resource])
  end
end
