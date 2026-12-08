defmodule GoodFlows.Releases.Release do
  @moduledoc """
  A versioned release of a project. `status` is `draft` until publish
  checks every file's object, then `published`. A draft has `expires_at`
  24 hours after it was created; a published release has none. `digest`
  is the canonical JSON digest of its `commit`, `notes` and files, which
  decides whether a create of the same version is a retry.
  """
  use Ecto.Schema

  alias GoodFlows.Accounts.{AccountUser, ApiKey}
  alias GoodFlows.Projects.Project
  alias GoodFlows.Releases.ReleaseFile

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "releases" do
    field :version, :string
    field :commit, :string
    field :notes, :string, default: ""
    field :status, :string
    field :digest, :binary
    field :file_count, :integer
    field :expires_at, :utc_datetime_usec
    field :published_at, :utc_datetime_usec

    belongs_to :project, Project
    belongs_to :account_user, AccountUser
    belongs_to :api_key, ApiKey
    has_many :files, ReleaseFile

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
