defmodule GoodFlows.ServiceAccounts.GrantProject do
  @moduledoc """
  A grant's entry for one project: the scopes that still count
  (`scopes`) and the ones approved (`original_scopes`). A removed entry
  stays for the record and never counts again.
  """
  use Ecto.Schema

  alias GoodFlows.Projects.Project
  alias GoodFlows.ServiceAccounts.Grant

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @type t :: %__MODULE__{}

  schema "service_grant_projects" do
    field :scopes, {:array, :string}, default: []
    field :original_scopes, {:array, :string}, default: []
    field :status, Ecto.Enum, values: [:active, :removed], default: :active
    field :removed_at, :utc_datetime_usec
    field :removed_reason, :string

    belongs_to :grant, Grant
    belongs_to :project, Project

    timestamps(type: :utc_datetime_usec)
  end
end
