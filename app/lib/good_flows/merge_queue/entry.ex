defmodule GoodFlows.MergeQueue.Entry do
  @moduledoc """
  A change request's place in the merge line of its project's
  `target_branch`, bound to the `head` it joined at. Its `id` is the
  public `entry_id`.

  `state` is `waiting`, `ready` (its turn: only it may acquire the slot,
  until `claim_by`), `claimed` (it acquired the lease) or `removed`, with
  `removal_reason` `left`, `closed`, `merged`, `head_changed`,
  `retargeted`, `ineligible` or `claim_expired`. A change request has at
  most one `waiting` or `ready` entry; a `ready` entry at or past
  `claim_by` holds no turn even before it is removed.
  """
  use Ecto.Schema

  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.Projects.Project

  @type t :: %__MODULE__{}

  @removal_reasons ~w(left closed merged head_changed retargeted ineligible claim_expired)

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "merge_queue_entries" do
    field :target_branch, :string
    field :head, :string
    field :state, :string, default: "waiting"
    field :removal_reason, :string
    field :joined_at, :utc_datetime_usec
    field :promoted_at, :utc_datetime_usec
    field :claim_by, :utc_datetime_usec
    field :ended_at, :utc_datetime_usec

    belongs_to :project, Project
    belongs_to :change_request, ChangeRequest
  end

  @doc "The removal reasons."
  @spec removal_reasons() :: [String.t()]
  def removal_reasons, do: @removal_reasons
end
