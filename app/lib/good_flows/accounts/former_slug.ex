defmodule GoodFlows.Accounts.FormerSlug do
  @moduledoc """
  A slug an account used before a rename. It still leads to the account and no
  other account can take it.
  """
  use Ecto.Schema

  alias GoodFlows.Accounts.Account

  @type t :: %__MODULE__{}

  @primary_key {:slug, :string, autogenerate: false}
  @foreign_key_type :binary_id

  schema "account_former_slugs" do
    belongs_to :account, Account

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
