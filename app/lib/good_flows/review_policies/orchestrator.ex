defmodule GoodFlows.ReviewPolicies.Orchestrator do
  @moduledoc """
  Whether a member is a project's orchestrator, and whether the project's
  current review policy lets it make a decision (the policy's
  `orchestrator` section).

  Ask in two steps, so both answers come from one read of the policy:

      project_id |> Orchestrator.for_member(account_user) |> Orchestrator.allow(decision)

  `for_member/2` is nil for every member but the one `orchestrator.user_id`
  names, and `allow/2` allows nil everything: the limits bind only the
  orchestrator. Neither applies `scenarios.approver`, which callers check
  first.

  An owner or admin cannot be the orchestrator. `GoodFlows.ReviewPolicies`
  refuses a policy that names one, and `allow/2` refuses every decision of
  an orchestrator that became one later. The role is read from the database
  each time, so a session loaded before the change cannot keep the old one.
  """
  import Ecto.Query

  alias GoodFlows.Accounts.AccountUser
  alias GoodFlows.Repo
  alias GoodFlows.ReviewPolicies
  alias GoodFlows.ReviewPolicies.Document

  @typedoc "The orchestrator's limits, and whether it is an owner or admin now."
  @type t :: %{limits: map(), admin?: boolean()}

  @typedoc """
  A decision, tagged with the setting that limits it: the size and door of
  the change version being approved, the door of the linked change's
  approved version (nil when there is none), or the risk of the question
  or review item. Scenario set decisions are `{:answer_reviews, :ordinary}`.
  """
  @type decision ::
          {:approve_changes, %{size: String.t() | nil, door: String.t() | nil}}
          | {:merge, String.t() | nil}
          | {:answer_questions | :answer_reviews, :ordinary | :risky}

  @typedoc "Why a decision was refused: the setting and its value, or the role."
  @type reason :: {atom(), String.t()} | :admin

  @doc """
  The limits on `account_user` when the current policy of the project names
  it as the orchestrator, else nil.
  """
  @spec for_member(Ecto.UUID.t(), AccountUser.t()) :: t() | nil
  def for_member(project_id, %AccountUser{} = account_user) do
    limits = Document.effective(ReviewPolicies.current(project_id).document)["orchestrator"]

    if user_id(limits) == account_user.user_id,
      do: %{limits: limits, admin?: admin_now?(account_user)}
  end

  @doc """
  The user id an effective `orchestrator` section names, in lowercase as
  the database holds it, or nil.
  """
  @spec user_id(map()) :: Ecto.UUID.t() | nil
  def user_id(%{"user_id" => user_id}), do: Ecto.UUID.cast!(user_id)
  def user_id(_section), do: nil

  defp admin_now?(%AccountUser{id: id} = account_user) do
    case Repo.one(from au in AccountUser, where: au.id == ^id, select: struct(au, [:role])) do
      nil -> AccountUser.admin?(account_user)
      current -> AccountUser.admin?(current)
    end
  end

  @doc "Whether the limits from `for_member/2` allow `decision`."
  @spec allow(t() | nil, decision()) :: :ok | {:error, {:orchestrator_forbidden, reason()}}
  def allow(nil, _decision), do: :ok
  def allow(%{admin?: true}, _decision), do: {:error, {:orchestrator_forbidden, :admin}}

  def allow(%{limits: limits}, {setting, subject}) do
    value = Map.fetch!(limits, Atom.to_string(setting))

    if allows?(value, subject),
      do: :ok,
      else: {:error, {:orchestrator_forbidden, {setting, value}}}
  end

  defp allows?("any", _subject), do: true
  defp allows?("small_two_way", subject), do: match?(%{size: "small", door: "two_way"}, subject)
  defp allows?("two_way", %{door: door}), do: door == "two_way"
  defp allows?("two_way", door), do: door == "two_way"
  defp allows?("ordinary", risk), do: risk == :ordinary
  defp allows?("none", _subject), do: false

  @doc "The refusal as a sentence that names the policy setting and what to do next."
  @spec refusal(reason()) :: String.t()
  def refusal(:admin) do
    "The review policy's orchestrator.user_id names this member, who is now an owner or " <>
      "admin, and an owner or admin cannot act as the orchestrator; ask another member to " <>
      "decide, or name a plain member in the policy"
  end

  def refusal({setting, value}) do
    "The review policy's orchestrator.#{setting} is #{value}, which does not let the " <>
      "orchestrator make this decision; ask another member to decide, or an owner or admin " <>
      "to change the setting"
  end
end
