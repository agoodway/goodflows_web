defmodule GoodFlows.MergeLeases.Resolution do
  @moduledoc """
  The merge conflict resolution a lease holder reported for a change
  request: at most one per change request, replaced by the next report.

  It stores the lease it was reported under, that lease's `head` and
  `base`, the merged `commit` that holds the resolution, the resolved
  `paths` (sorted) and the client's `patch_id` (`git patch-id --stable` of
  the diff from the automatic merge to `commit`, limited to `paths`, or
  nil), which the server treats as opaque, and `reported_at`. It applies
  while its change request is `draft` or `open` at `head`; an acquire, a
  retarget, a close or a new head deletes it.
  """
  use Ecto.Schema

  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.MergeLeases.Lease
  alias GoodFlows.Projects.Project

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "merge_resolutions" do
    field :head, :string
    field :base, :string
    field :commit, :string
    field :paths, {:array, :string}
    field :patch_id, :string
    field :reported_at, :utc_datetime_usec

    belongs_to :project, Project
    belongs_to :change_request, ChangeRequest
    belongs_to :lease, Lease
  end
end
