defmodule GoodFlows.SpecsSnapshots.Snapshot do
  @moduledoc """
  One uploaded specs snapshot of a project: `files` (path to spec text)
  and `archived` (change ids) as sent, the `commit` they were read at, the
  digest of all three, and the membership and key that uploaded it.
  `current` is true for the project's one current snapshot; any other has
  `superseded_at`, when it stopped being current. `inserted_at` is the
  upload time.
  """
  use Ecto.Schema

  alias GoodFlows.Accounts.{AccountUser, ApiKey}
  alias GoodFlows.Projects.Project

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "specs_snapshots" do
    field :commit, :string
    field :files, :map
    field :archived, {:array, :string}
    field :file_count, :integer
    field :digest, :binary
    field :current, :boolean
    field :superseded_at, :utc_datetime_usec

    belongs_to :project, Project
    belongs_to :account_user, AccountUser
    belongs_to :api_key, ApiKey

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
