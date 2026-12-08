defmodule GoodFlows.StoredChanges.Change do
  @moduledoc """
  A goodflows change stored for a project, keyed by its `change_id`. It
  holds the server-owned `state` (see `states/0`), the `title`, the
  `approved_version` an approving move set (nil when no approval
  stands), and the latest version's number, listing fields and push
  time (all nil for a change with no version yet), so the change list
  reads one row per change. `listed_at` orders the lists: the latest push
  time, or the creation time for a change with no version. `valid` is the
  latest version's `validation` `valid` (nil when not validated), and
  `approval_snapshot_id` the specs snapshot the standing approval's
  approving move validated against.
  """
  use Ecto.Schema

  alias GoodFlows.Projects.Project
  alias GoodFlows.StoredChanges.Version

  @type t :: %__MODULE__{}

  @states ~w(backlog ready_for_human ready_for_agent in_progress in_review done abandoned)

  @doc "Every change state, in board order."
  @spec states() :: [String.t()]
  def states, do: @states

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "stored_changes" do
    field :change_id, :string
    field :state, :string
    field :title, :string
    field :approved_version, :integer
    field :latest_version, :integer
    field :size, :string
    field :door, :string
    field :capabilities, {:array, :string}
    field :depends_on, {:array, :string}
    field :last_pushed_at, :utc_datetime_usec
    field :listed_at, :utc_datetime_usec
    field :valid, :boolean

    belongs_to :approval_snapshot, GoodFlows.SpecsSnapshots.Snapshot

    belongs_to :project, Project
    has_many :versions, Version, foreign_key: :stored_change_id

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
