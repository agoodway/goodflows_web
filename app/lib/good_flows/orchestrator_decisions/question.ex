defmodule GoodFlows.OrchestratorDecisions.Question do
  @moduledoc """
  A question a builder posted on a change request: its text, the builder's
  `recommendation`, its `risk` (`ordinary` or `risky`), who asked it, and
  its one answer. `answer`, `by_orchestrator` and `answered_at` are nil
  while the question is open. `by_orchestrator` is whether the answerer was
  the project's orchestrator when it answered. `position` numbers the
  change request's questions from 1 in the order they were asked.
  """
  use Ecto.Schema

  alias GoodFlows.Accounts.{AccountUser, ApiKey}
  alias GoodFlows.ChangeRequests.ChangeRequest

  @type t :: %__MODULE__{}

  @risks ~w(ordinary risky)

  @doc "The risks a question can have."
  @spec risks() :: [String.t()]
  def risks, do: @risks

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "change_request_questions" do
    field :position, :integer
    field :question, :string
    field :recommendation, :string
    field :risk, :string
    field :inserted_at, :utc_datetime_usec

    field :answer, :string
    field :note, :string
    field :by_orchestrator, :boolean
    field :answered_at, :utc_datetime_usec

    belongs_to :change_request, ChangeRequest
    belongs_to :asked_by_account_user, AccountUser
    belongs_to :asked_by_api_key, ApiKey
    belongs_to :answered_by_account_user, AccountUser
    belongs_to :answered_by_api_key, ApiKey
  end
end
