defmodule GoodFlows.OrchestratorDecisions.MergeApproval do
  @moduledoc """
  The orchestrator's yes to merging a change request, with an optional
  `note`, and the membership and key that gave it. A change request has at
  most one.
  """
  use Ecto.Schema

  alias GoodFlows.Accounts.{AccountUser, ApiKey}
  alias GoodFlows.ChangeRequests.ChangeRequest

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "merge_approvals" do
    field :note, :string
    field :approved_at, :utc_datetime_usec

    belongs_to :change_request, ChangeRequest
    belongs_to :account_user, AccountUser
    belongs_to :api_key, ApiKey
  end
end
