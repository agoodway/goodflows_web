defmodule GoodFlows.CodeReviews.CodeReview do
  @moduledoc """
  A stored `code-review/1` document of a change request. It is written once
  and never changed.

  `review_id` is the client's id, unique in the change request, and
  `digest` the canonical JSON digest of the document as sent, which tells a
  retry from a conflict. `position` numbers the change request's reviews
  from 1 in the order they were stored. `reviewer_model` is nil when the
  document named none. `covers_head` is not stored:
  `GoodFlows.CodeReviews` sets it on every review it returns. `findings`
  and `report` are nil in a review from a list, which does not read them.

  `findings` and `report` can describe security holes, so `inspect/1`
  leaves them out, and with it every log line and crash report that prints
  the struct.
  """
  use Ecto.Schema

  alias GoodFlows.Accounts.{AccountUser, ApiKey}
  alias GoodFlows.ChangeRequests.ChangeRequest

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "code_reviews" do
    field :position, :integer
    field :review_id, Ecto.UUID
    field :digest, :binary
    field :commit, :string
    field :dirty, :boolean
    field :reviewer_name, :string
    field :reviewer_model, :string
    field :outcome, :string
    field :blocker_count, :integer
    field :should_fix_count, :integer
    field :note_count, :integer
    field :findings, GoodFlows.JsonValue, redact: true
    field :report, :string, redact: true
    field :inserted_at, :utc_datetime_usec
    field :covers_head, :boolean, virtual: true

    belongs_to :change_request, ChangeRequest
    belongs_to :account_user, AccountUser
    belongs_to :api_key, ApiKey
  end
end
