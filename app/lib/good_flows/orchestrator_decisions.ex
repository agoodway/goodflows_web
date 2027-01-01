defmodule GoodFlows.OrchestratorDecisions do
  @moduledoc """
  Builders' questions on a change request, their answers, and the
  orchestrator's merge approval (the `orchestrator-decisions` capability).

  `ask/3`, `answer/4` and `approve_merge/3` each run in one transaction
  that locks the change request's row first, so writes to one change
  request happen one at a time: a question is stored once, the count of
  questions is exact, and the first of two answers stands. Each checks
  again under the lock that the change request is `draft` or `open`
  (`{:decisions_closed, state}`), and returns `:created` for a new record
  or `:existing` for the stored one a repeated request names.

  Whether the member is the orchestrator, and whether its limits allow the
  decision, comes from `GoodFlows.ReviewPolicies.Orchestrator`, read inside
  the transaction. The limits are applied to new decisions only: a stored
  one is returned whatever they say now.

  Each new record writes its `question_asked`, `question_answered` or
  `merge_approved` event (`GoodFlows.ProjectEvents`) in the same
  transaction, with ids and labels only, because public keys read the feed.

  None of this changes the verdict, and no lease or merge report reads it.
  """
  import Ecto.Query

  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.Account
  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.DocumentErrors
  alias GoodFlows.OrchestratorDecisions.{MergeApproval, Question}
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.ReviewPolicies.Orchestrator
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.Follow
  alias GoodFlows.TestReports.Shape

  @max_questions 200
  @max_text_bytes 10_000

  @text {:string, min: 1, max: @max_text_bytes, non_blank: true}
  @optional_text {:optional, {:nullable, @text}}

  @question_fields %{
    "question" => @text,
    "recommendation" => @optional_text,
    "risk" => {:optional, {:nullable, {:enum, Question.risks()}}}
  }
  @answer_fields %{"answer" => @text, "note" => @optional_text}
  @approval_fields %{"note" => @optional_text}

  @typedoc "Why any write is refused before its own rules are applied."
  @type refusal ::
          {:decisions_closed, String.t()} | {:invalid_body, DocumentErrors.errors()}

  @doc "The most questions a change request holds."
  @spec max_questions() :: pos_integer()
  def max_questions, do: @max_questions

  @doc "The most UTF-8 bytes a question, recommendation, answer or note holds."
  @spec max_text_bytes() :: pos_integer()
  def max_text_bytes, do: @max_text_bytes

  @doc """
  `:ok` while the change request takes questions, answers and merge
  approvals (`draft` or `open`), else `{:error, {:decisions_closed, state}}`.
  """
  @spec require_active(ChangeRequest.t()) :: :ok | {:error, {:decisions_closed, String.t()}}
  def require_active(%ChangeRequest{} = change_request) do
    with {:error, :not_active} <- ChangeRequests.require_active(change_request),
         do: {:error, {:decisions_closed, change_request.state}}
  end

  @doc "The change request's questions, oldest first, with who asked and answered each."
  @spec questions(ChangeRequest.t()) :: [Question.t()]
  def questions(%ChangeRequest{id: id}) do
    Question
    |> where(change_request_id: ^id)
    |> order_by(:position)
    |> preload([:asked_by_account_user, :answered_by_account_user])
    |> Repo.all()
  end

  @doc "The change request's merge approval with who gave it, or nil."
  @spec merge_approval(ChangeRequest.t()) :: MergeApproval.t() | nil
  def merge_approval(%ChangeRequest{id: id}),
    do: MergeApproval |> Repo.get_by(change_request_id: id) |> Repo.preload(:account_user)

  @doc """
  Whether a stored merge approval still counts under the project's current
  policy: `:counts` while its author is the orchestrator and
  `orchestrator.merge` allows the door of the linked change's approved
  version, else `{:lapsed, reason}`. A handoff never moves the approval to
  the new orchestrator; it only stops counting, and a person approves the
  merge instead.
  """
  @spec merge_approval_standing(ChangeRequest.t(), MergeApproval.t()) ::
          :counts | {:lapsed, :not_orchestrator | Orchestrator.reason()}
  def merge_approval_standing(%ChangeRequest{} = change_request, %MergeApproval{} = approval) do
    approval = Repo.preload(approval, :account_user)

    orchestrator =
      approval.account_user &&
        Orchestrator.for_member(change_request.project_id, approval.account_user)

    if orchestrator do
      door = StoredChanges.approved_door(change_request.project_id, change_request.change_id)

      case Orchestrator.allow(orchestrator, {:merge, door}) do
        :ok -> :counts
        {:error, {:orchestrator_forbidden, reason}} -> {:lapsed, reason}
      end
    else
      {:lapsed, :not_orchestrator}
    end
  end

  @doc """
  Stores a question from a normalized body of `question` and optional
  `recommendation` and `risk` (`risky` when absent). A question with the
  same text, open or answered, is returned unchanged as `:existing`, also
  when the change request holds #{@max_questions} questions, which refuse
  another one (`:too_many_questions`).
  """
  @spec ask(ChangeRequest.t(), Review.actor(), term()) ::
          {:ok, :created | :existing, Question.t()} | {:error, refusal() | :too_many_questions}
  def ask(%ChangeRequest{} = change_request, actor, body) do
    with {:ok, attrs} <- check_body(body, @question_fields),
         do: write(change_request, &ask_locked(&1, actor, attrs))
  end

  defp ask_locked(change_request, actor, attrs) do
    asked = from q in Question, where: q.change_request_id == ^change_request.id

    case Repo.one(where(asked, question: ^attrs["question"])) do
      %Question{} = question ->
        {:existing, question}

      nil ->
        count = Repo.aggregate(asked, :count)
        if count >= @max_questions, do: Repo.rollback(:too_many_questions)
        question = store_question(change_request, actor, attrs, count + 1)
        data = %{"question_id" => question.id, "risk" => question.risk}
        record_event(change_request, "question_asked", data, actor)
        {:created, question}
    end
  end

  defp store_question(change_request, actor, attrs, position) do
    Repo.insert!(%Question{
      change_request_id: change_request.id,
      position: position,
      question: attrs["question"],
      recommendation: attrs["recommendation"],
      risk: attrs["risk"] || "risky",
      asked_by_account_user_id: actor.account_user.id,
      asked_by_api_key_id: key_id(actor),
      inserted_at: DateTime.utc_now()
    })
  end

  @doc """
  Answers question `question_id` from a normalized body of `answer` and
  optional `note`. An answered question returns its stored answer
  (`:existing`) to the member who gave it sending the same answer and note,
  and refuses every other answer (`:already_answered`), before any limit
  is read. An open one needs `orchestrator.answer_questions` to allow its
  risk when the actor is the project's orchestrator.
  """
  @spec answer(ChangeRequest.t(), Review.actor(), String.t(), term()) ::
          {:ok, :created | :existing, Question.t()}
          | {:error,
             refusal()
             | :not_found
             | :already_answered
             | {:orchestrator_forbidden, Orchestrator.reason()}}
  def answer(%ChangeRequest{} = change_request, actor, question_id, body) do
    with {:ok, attrs} <- check_body(body, @answer_fields),
         do: write(change_request, &answer_locked(&1, actor, question_id, attrs))
  end

  defp answer_locked(change_request, actor, question_id, attrs) do
    case get_question(change_request, question_id) || Repo.rollback(:not_found) do
      %Question{answered_at: nil} = question ->
        orchestrator = Orchestrator.for_member(change_request.project_id, actor.account_user)
        allow!(orchestrator, {:answer_questions, risk(question)})
        answered = store_answer(question, actor, attrs, orchestrator != nil)
        data = %{"question_id" => answered.id, "by_orchestrator" => answered.by_orchestrator}
        record_event(change_request, "question_answered", data, actor)
        {:created, answered}

      question ->
        if same_answer?(question, actor, attrs),
          do: {:existing, question},
          else: Repo.rollback(:already_answered)
    end
  end

  defp get_question(change_request, question_id) do
    case Ecto.UUID.cast(question_id) do
      {:ok, id} -> Repo.get_by(Question, id: id, change_request_id: change_request.id)
      :error -> nil
    end
  end

  defp risk(%Question{risk: "ordinary"}), do: :ordinary
  defp risk(%Question{risk: "risky"}), do: :risky

  defp same_answer?(question, actor, attrs) do
    question.answered_by_account_user_id == actor.account_user.id and
      question.answer == attrs["answer"] and question.note == attrs["note"]
  end

  defp store_answer(question, actor, attrs, by_orchestrator?) do
    question
    |> Ecto.Changeset.change(
      answer: attrs["answer"],
      note: attrs["note"],
      by_orchestrator: by_orchestrator?,
      answered_by_account_user_id: actor.account_user.id,
      answered_by_api_key_id: key_id(actor),
      answered_at: DateTime.utc_now()
    )
    |> Repo.update!()
  end

  @doc """
  Records the orchestrator's yes to merging the change request, from a
  normalized body of an optional `note`. Any member but the project's
  orchestrator is refused (`:not_orchestrator`). A stored approval is
  returned unchanged (`:existing`), except that another member's approval
  that no longer counts (`merge_approval_standing/2`) is refused with its
  author's label (`{:merge_approval_lapsed, author}`): a person's merge
  approval is needed. A new one needs `orchestrator.merge` to allow the
  door of the linked change's approved version.
  """
  @spec approve_merge(ChangeRequest.t(), Review.actor(), term()) ::
          {:ok, :created | :existing, MergeApproval.t()}
          | {:error,
             refusal()
             | :not_orchestrator
             | {:orchestrator_forbidden, Orchestrator.reason()}
             | {:merge_approval_lapsed, String.t()}}
  def approve_merge(%ChangeRequest{} = change_request, actor, body) do
    with {:ok, attrs} <- check_body(body, @approval_fields),
         do: write(change_request, &approve_merge_locked(&1, actor, attrs))
  end

  defp approve_merge_locked(change_request, actor, attrs) do
    orchestrator =
      Orchestrator.for_member(change_request.project_id, actor.account_user) ||
        Repo.rollback(:not_orchestrator)

    actor_id = actor.account_user.id

    case Repo.get_by(MergeApproval, change_request_id: change_request.id) do
      %MergeApproval{account_user_id: ^actor_id} = approval ->
        {:existing, approval}

      # Another member's approval that no longer counts stays theirs: the
      # successor is told to get a person's merge approval instead.
      %MergeApproval{} = approval ->
        with {:lapsed, _reason} <- merge_approval_standing(change_request, approval),
             do: Repo.rollback({:merge_approval_lapsed, author_label(change_request, approval)})

        {:existing, approval}

      nil ->
        # Held until commit, so the approved version cannot change meanwhile.
        Follow.lock(change_request.project_id, [change_request])
        door = StoredChanges.approved_door(change_request.project_id, change_request.change_id)
        allow!(orchestrator, {:merge, door})
        approval = store_approval(change_request, actor, attrs)
        data = %{"change_id" => change_request.change_id}
        record_event(change_request, "merge_approved", data, actor)
        {:created, approval}
    end
  end

  defp author_label(change_request, approval) do
    %Project{account_id: account_id} = Repo.get!(Project, change_request.project_id)

    %Account{id: account_id}
    |> Accounts.member_emails()
    |> Map.get(approval.account_user_id, "a former member")
  end

  defp store_approval(change_request, actor, attrs) do
    Repo.insert!(%MergeApproval{
      change_request_id: change_request.id,
      note: attrs["note"],
      account_user_id: actor.account_user.id,
      api_key_id: key_id(actor),
      approved_at: DateTime.utc_now()
    })
  end

  defp record_event(change_request, type, data, actor) do
    ProjectEvents.record(change_request.project_id, change_request.number, type, data, actor)
  end

  # Runs `fun` on the change request, fresh and locked, in a transaction.
  defp write(%ChangeRequest{id: id}, fun) do
    Repo.transaction(fn ->
      change_request = Repo.one!(from c in ChangeRequest, where: c.id == ^id, lock: "FOR UPDATE")
      with {:error, reason} <- require_active(change_request), do: Repo.rollback(reason)
      fun.(change_request)
    end)
    |> case do
      {:ok, {status, record}} -> {:ok, status, preload_members(record)}
      {:error, reason} -> {:error, reason}
    end
  end

  defp preload_members(%Question{} = question),
    do: Repo.preload(question, [:asked_by_account_user, :answered_by_account_user])

  defp preload_members(%MergeApproval{} = approval), do: Repo.preload(approval, :account_user)

  defp allow!(orchestrator, decision) do
    with {:error, reason} <- Orchestrator.allow(orchestrator, decision),
         do: Repo.rollback(reason)
  end

  defp key_id(%{api_key: api_key}), do: api_key && api_key.id

  defp check_body(body, fields) do
    case Shape.check(body, {:object, fields}, []) do
      [] ->
        {:ok, body}

      errors ->
        errors =
          Enum.map(errors, fn {path, message} -> {path, explain(path, message, fields)} end)

        {:error, {:invalid_body, DocumentErrors.render(errors)}}
    end
  end

  # The checker's messages, with the limit and what to send instead.
  defp explain([], "has an unknown field", fields),
    do: "has an unknown field; send only #{fields |> Map.keys() |> Enum.join(", ")}"

  defp explain([], _message, _fields), do: "must be a JSON object"

  defp explain(["risk"], _message, _fields),
    do: "must be #{Enum.join(Question.risks(), " or ")}; leave it out for risky"

  defp explain([_text], _message, _fields),
    do: "must be text of 1 to #{@max_text_bytes} UTF-8 bytes that is not blank"
end
