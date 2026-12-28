defmodule GoodFlows.Deployments.Deployment do
  @moduledoc """
  A deployment of a published release of a project to a named
  `environment`. `status` starts `in_progress` with `started_at` and is
  set once to `succeeded` or `failed` with `finished_at`. `external_id` is
  the caller's own id for it, unique in the project's environment, or nil.
  """
  use Ecto.Schema

  alias GoodFlows.Accounts.{AccountUser, ApiKey}
  alias GoodFlows.Projects.Project
  alias GoodFlows.Releases.Release

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "deployments" do
    field :environment, :string
    field :url, :string
    field :external_id, :string
    field :status, :string
    field :started_at, :utc_datetime_usec
    field :finished_at, :utc_datetime_usec

    belongs_to :project, Project
    belongs_to :release, Release
    belongs_to :account_user, AccountUser
    belongs_to :api_key, ApiKey
  end
end
