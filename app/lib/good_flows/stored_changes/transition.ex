defmodule GoodFlows.StoredChanges.Transition do
  @moduledoc """
  One recorded move of a stored change: `from_state` (nil for the
  creation) to `to_state`, its `cause` (`person` for a move made through
  the state route or a creation, `push` for the move a push makes in
  `ready_for_agent`), the `version` it named (nil when none), an optional
  `note`, and the membership and key that made it. Moves are deleted with
  their change.
  """
  use Ecto.Schema

  alias GoodFlows.Accounts.{AccountUser, ApiKey}
  alias GoodFlows.StoredChanges.Change

  @type t :: %__MODULE__{}

  @foreign_key_type :binary_id

  schema "stored_change_transitions" do
    field :from_state, :string
    field :to_state, :string
    field :cause, :string
    field :version, :integer
    field :note, :string

    belongs_to :stored_change, Change
    belongs_to :account_user, AccountUser
    belongs_to :api_key, ApiKey

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
