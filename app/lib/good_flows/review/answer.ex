defmodule GoodFlows.Review.Answer do
  @moduledoc """
  One answer to a review packet item of a change request: the item `id`,
  `kind` and `rule`, the `head` it was given at (nil before any
  `git-facts` report), `answer` (`approve`, `reject`, `request_change` or
  `choose`), `option` (for `choose`), `note`, the membership, key and
  `channel` (`cli`, `dashboard`, `mcp` or `carried`), and `superseded_at`, set
  when a later answer to the same item at the same head replaced it.

  `content_digest` is the SHA-256 of the item's content when the answer
  was given (`GoodFlows.Review.Packet.content_digests/3`; null for kinds
  that never carry and for answers stored before it existed).
  `carried_from` is null except on a `carried` answer, where it holds
  `answer_id` and `head` of the answer it copied, `answered_at` (when a
  person gave the original answer) and `push_key_id` (the key that
  reported the head's Git facts).
  `reapplied_from` is null except on an answer a person re-applied from an
  earlier head (`GoodFlows.Review.reapply/3`), where it holds `answer_id`
  and `head` of the answer it copied, and `answered_by` (`user_id`,
  `key_id`) and `answered_at` of the original decision, followed back
  through `carried_from`. It is a snapshot, so it stays readable after the
  copied answer is replaced or withdrawn.
  """
  use Ecto.Schema

  alias GoodFlows.Accounts.{AccountUser, ApiKey}
  alias GoodFlows.ChangeRequests.ChangeRequest

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "review_answers" do
    field :item_id, :string
    field :kind, :string
    field :rule, :string
    field :head, :string
    field :answer, :string
    field :option, :string
    field :note, :string
    field :channel, :string
    field :superseded_at, :utc_datetime_usec
    field :content_digest, :binary
    field :carried_from, :map
    field :reapplied_from, :map

    belongs_to :change_request, ChangeRequest
    belongs_to :account_user, AccountUser
    belongs_to :api_key, ApiKey

    timestamps(type: :utc_datetime_usec)
  end
end
