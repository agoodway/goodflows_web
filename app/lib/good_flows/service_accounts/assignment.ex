defmodule GoodFlows.ServiceAccounts.Assignment do
  @moduledoc """
  The most a service identity may do on one project: `:reader`
  (`mcp:read`) or `:orchestrator`, which also permits `mcp:write`,
  `mcp:decide` and `mcp:webhooks` within the project's review policy. An
  assignment is the ceiling of consent, never access by itself.
  """
  use Ecto.Schema

  alias GoodFlows.Projects.Project
  alias GoodFlows.ServiceAccounts.ServiceAccount

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  @type t :: %__MODULE__{}
  @type role :: :reader | :orchestrator

  schema "service_assignments" do
    field :role, Ecto.Enum, values: [:reader, :orchestrator], default: :reader

    belongs_to :service_account, ServiceAccount
    belongs_to :project, Project

    timestamps(type: :utc_datetime_usec)
  end

  @reader_scopes ["mcp:read"]
  @orchestrator_scopes ["mcp:read", "mcp:write", "mcp:decide", "mcp:webhooks"]

  @doc """
  The scopes a role permits on its project. `mcp:policy` is never among
  them: a service identity cannot write a review policy.
  """
  @spec role_scopes(role()) :: [String.t()]
  def role_scopes(:reader), do: @reader_scopes
  def role_scopes(:orchestrator), do: @orchestrator_scopes
end
