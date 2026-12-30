defmodule GoodFlows.StoredChanges.Change do
  @moduledoc """
  A goodflows change stored for a project, keyed by its `change_id`. It
  holds the server-owned `state` (see `states/0`), the `title`, the
  `approved_version` an approving move set (nil when no approval
  stands), and the latest version's number, listing fields and push
  time (all nil for a change with no version yet), so the change list
  reads one row per change. `valid` is the latest version's `validation`
  `valid` (nil when not validated), and `approval_snapshot_id` the specs
  snapshot the standing approval's approving move validated against.
  `type` is the latest version's, or the one the change was created with
  while it has no version; read it with `type/1`. A database trigger copies
  it from each new version, so a version the previous release stores during
  a deploy clears it, and another refuses an archived version whose type is
  not the approved version's.

  The work fields: the `description` (plain text saying what the change is
  for, nil when none), the `assignee` (a membership of the account, nil when
  unassigned), the `priority` (see `priorities/0`), the `tags` linked
  through `stored_change_tags`, the `rank` that places the change in the
  project's one board order (never shown to a client), and `updated_at`,
  the time of the last field edit, push or move, which orders the lists.
  `listed_at`, the latest push time or the creation time, is still
  written for the previous release. `done_at`, the time the change entered
  `done` (nil in any other state), is stamped by a database trigger and
  orders the board's Done column.
  """
  use Ecto.Schema

  alias GoodFlows.Accounts.AccountUser
  alias GoodFlows.ChangeTags.Tag
  alias GoodFlows.Projects.Project
  alias GoodFlows.StoredChanges.Version

  @type t :: %__MODULE__{}

  @states ~w(backlog ready_for_human ready_for_agent in_progress in_review done abandoned)

  @doc "Every change state, in board order."
  @spec states() :: [String.t()]
  def states, do: @states

  @priorities [none: 0, low: 1, medium: 2, high: 3, urgent: 4]

  @doc "Every priority, lowest first; sorting by priority puts `urgent` first."
  @spec priorities() :: [String.t()]
  def priorities, do: Enum.map(@priorities, fn {name, _order} -> Atom.to_string(name) end)

  @types ~w(feature fix chore)

  @doc "Every change type; a change that names none is a `feature`."
  @spec types() :: [String.t()]
  def types, do: @types

  @doc """
  The type of a stored change or of one of its versions. A stored nil,
  left by a server that did not read types, is `feature`.
  """
  @spec type(t() | Version.t()) :: String.t()
  def type(%{type: type}), do: type || "feature"

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "stored_changes" do
    field :change_id, :string
    field :state, :string
    field :title, :string
    field :type, :string
    field :description, :string
    field :approved_version, :integer
    field :latest_version, :integer
    field :size, :string
    field :door, :string
    field :capabilities, {:array, :string}
    field :depends_on, {:array, :string}
    field :last_pushed_at, :utc_datetime_usec
    field :listed_at, :utc_datetime_usec
    field :valid, :boolean
    field :priority, Ecto.Enum, values: @priorities, default: :none
    field :rank, :integer
    field :updated_at, :utc_datetime_usec
    field :done_at, :utc_datetime_usec

    belongs_to :approval_snapshot, GoodFlows.SpecsSnapshots.Snapshot

    belongs_to :project, Project
    belongs_to :assignee, AccountUser

    many_to_many :tags, Tag,
      join_through: "stored_change_tags",
      join_keys: [stored_change_id: :id, tag_id: :id]

    has_many :versions, Version, foreign_key: :stored_change_id

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
