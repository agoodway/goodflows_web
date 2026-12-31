defmodule GoodFlows.StoredChanges.Follow do
  @moduledoc """
  Sets a stored change's state from the change requests that link it
  (`change_id` equal to its id): `done` when any is `merged`; otherwise
  `in_progress` when any `draft` or `open` one needs an agent; otherwise
  `in_review` when any is `open`; otherwise, all `closed`,
  `ready_for_agent` with `approved_version` kept. Only a change in
  `ready_for_agent`, `in_progress` or `in_review` follows, and only while
  one of its change requests is `draft` or `open`, or is the one that
  just merged or closed. A change request that lists the change only in
  `dependencies` does not count.

  A change request needs an agent when it is `draft`, has no verdict, has
  a `pending` verdict, has a `request_change` or `reject` answer counted
  in its verdict's review, or has a reason whose rule is an agent's
  (`agent_rules/0`) and whose review item, if it has one, has no current
  `approve` or `choose` answer at the head. A `mergeable` verdict never
  needs an agent. Every rule the verdict can produce has a class; an
  unclassed rule raises rather than getting one at runtime.

  The change request transactions call it: `lock/2` right after they lock
  change request rows and before any event, so the lock order is the
  change id lock, the change request rows, then the change rows (in
  change id order), then events; `touched/2` after each create, state
  change, merge report and verdict recompute. Outside `batch/1` a touch
  sets the state at once; inside it, the change of each touched change
  request is set once when the outermost batch ends, so a transaction
  that recomputes several change requests records at most one move per
  change. A move it makes is recorded with cause `change_request`, the
  number of the change request whose action ran it (the lowest-numbered
  recomputed one when only recomputes touched the change), that change
  request's verdict state (its verdict at merge for a merged one, nil
  without a verdict), no version, note, membership or key.
  """
  import Ecto.Query

  alias GoodFlows.ChangeRequests.{ChangeRequest, Verdict}
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.Review.Items
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.Change

  @agent_rules ~w(git_facts_missing claims_missing scenario_results_missing should_not_run
                  required_workflow_missing feature_index_missing unmapped_area
                  scenario_set_missing merge_result_workflow_missing must_failed should_failed
                  required_workflow_failed merge_result_workflow_failed
                  required_workflow_unqualified merge_result_workflow_unqualified
                  code_review_missing code_review_failed)

  @person_rules ~w(scenario_set_approval diff_set_weakened diff_set_revision one_way_door
                   undriven_feature parent_not_merged parent_closed dependency_not_merged
                   merge_result_ungraded merge_result_failed proof_below_minimum open_items
                   path_match max_changed_files max_changed_lines spec_gap diff_only_set
                   merge_conflict_resolved code_review_needs_person)

  @classes Map.merge(Map.new(@agent_rules, &{&1, :agent}), Map.new(@person_rules, &{&1, :person}))

  @following ~w(ready_for_agent in_progress in_review)
  @active ~w(draft open)
  @clearing ~w(approve choose)
  @batch {__MODULE__, :batch}

  @typedoc "A linked change request as `implied_state/1` reads it."
  @type linked :: %{
          required(:state) => String.t(),
          required(:verdict) => nil | %{state: String.t(), reasons: [map()], review: map() | nil},
          required(:answers) => %{String.t() => String.t()},
          optional(atom()) => term()
        }

  @doc "The verdict rules whose reasons are an agent's work."
  @spec agent_rules() :: [String.t()]
  def agent_rules, do: @agent_rules

  @doc "The verdict rules whose reasons wait on a person."
  @spec person_rules() :: [String.t()]
  def person_rules, do: @person_rules

  @doc """
  The state the linked change requests imply. Raises `KeyError` for a
  reason whose rule has no class.
  """
  @spec implied_state([linked()]) :: String.t()
  def implied_state(linked) do
    cond do
      Enum.any?(linked, &(&1.state == "merged")) -> "done"
      Enum.any?(linked, &(&1.state in @active and needs_agent?(&1))) -> "in_progress"
      Enum.any?(linked, &(&1.state == "open")) -> "in_review"
      true -> "ready_for_agent"
    end
  end

  defp needs_agent?(%{state: "draft"}), do: true
  defp needs_agent?(%{verdict: nil}), do: true
  defp needs_agent?(%{verdict: %{state: "pending"}}), do: true
  defp needs_agent?(%{verdict: %{state: "mergeable"}}), do: false

  defp needs_agent?(%{verdict: verdict, answers: answers}) do
    requested = (verdict.review || %{})["requested_changes"] || 0
    requested > 0 or Enum.any?(verdict.reasons, &open_agent_reason?(&1, answers))
  end

  defp open_agent_reason?(%{"rule" => rule} = reason, answers) do
    Map.fetch!(@classes, rule) == :agent and
      Enum.all?(Items.build([reason], nil, nil), &(Map.get(answers, &1.id) not in @clearing))
  end

  @doc """
  Locks the stored change rows of the given change ids (or change
  requests' `change_id`s) of a project `FOR UPDATE`, in change id order.
  Runs no query when none has a change id.
  """
  @spec lock(Ecto.UUID.t(), [ChangeRequest.t() | String.t() | nil]) :: :ok
  def lock(project_id, change_ids) do
    ids =
      change_ids
      |> Enum.map(fn
        %ChangeRequest{change_id: id} -> id
        id -> id
      end)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> Enum.sort()

    if ids != [] do
      Repo.all(
        from c in Change,
          where: c.project_id == ^project_id and c.change_id in ^ids,
          order_by: c.change_id,
          lock: "FOR UPDATE",
          select: c.id
      )
    end

    :ok
  end

  @doc """
  `Repo.transaction/1` of `fun` in a `batch/1`.
  """
  @spec transaction((-> result)) :: {:ok, result} | {:error, term()} when result: term()
  def transaction(fun), do: Repo.transaction(fn -> batch(fun) end)

  @doc """
  Runs `fun` and sets the state of every change a change request touched
  inside it once, when the outermost batch ends. Returns `fun`'s result.
  """
  @spec batch((-> result)) :: result when result: term()
  def batch(fun) do
    if Process.get(@batch) do
      fun.()
    else
      Process.put(@batch, %{})

      try do
        result = fun.()
        touched = Process.get(@batch)
        Process.delete(@batch)

        Enum.each(touched, fn {{project_id, change_id}, {_rank, number}} ->
          follow(project_id, change_id, number)
        end)

        result
      after
        Process.delete(@batch)
      end
    end
  end

  @doc """
  Notes that `change_request` was created, changed state or merged
  (`:action`) or had its verdict recomputed (`:recompute`). An action's
  change request is the move's cause over any recomputed one.
  """
  @spec touched(ChangeRequest.t(), :action | :recompute) :: :ok
  def touched(%ChangeRequest{change_id: nil}, _kind), do: :ok

  def touched(%ChangeRequest{} = change_request, kind) do
    %{project_id: project_id, change_id: change_id, number: number} = change_request

    case Process.get(@batch) do
      nil ->
        follow(project_id, change_id, number)

      touched ->
        rank = {if(kind == :action, do: 0, else: 1), number}
        Process.put(@batch, Map.update(touched, {project_id, change_id}, rank, &min(&1, rank)))
    end

    :ok
  end

  defp follow(project_id, change_id, cause_number) do
    change =
      Repo.one(
        from c in Change,
          where: c.project_id == ^project_id and c.change_id == ^change_id,
          lock: "FOR UPDATE"
      )

    with %Change{state: state} when state in @following <- change,
         linked = linked(project_id, change_id),
         cause = Enum.find(linked, &(&1.number == cause_number)),
         true <- cause != nil and following?(linked, cause),
         to when to != state <- implied_state(linked) do
      StoredChanges.follow_move(change, to, cause_number, cause_verdict_state(cause))
    end

    :ok
  end

  defp following?(linked, cause),
    do: cause.state in ~w(merged closed) or Enum.any?(linked, &(&1.state in @active))

  defp cause_verdict_state(%{state: "merged", merged_verdict_state: state}), do: state
  defp cause_verdict_state(%{verdict: nil}), do: nil
  defp cause_verdict_state(%{verdict: %{state: state}}), do: state

  # The change requests linking `change_id` with their verdicts, and the
  # current answers of each active one whose verdict has an agent reason
  # with a review item.
  defp linked(project_id, change_id) do
    Repo.all(
      from c in ChangeRequest,
        left_join: v in Verdict,
        on: v.change_request_id == c.id,
        where: c.project_id == ^project_id and c.change_id == ^change_id,
        order_by: c.number,
        select: %{
          id: c.id,
          number: c.number,
          state: c.state,
          head: c.head,
          merged_verdict_state: c.merged_verdict_state,
          verdict: v
        }
    )
    |> Enum.map(fn row ->
      verdict = row.verdict && Map.take(row.verdict, [:state, :reasons, :review])
      answers = if answers_needed?(row.state, verdict), do: answers(row), else: %{}
      %{row | verdict: verdict} |> Map.put(:answers, answers)
    end)
  end

  defp answers_needed?(state, %{state: verdict_state, reasons: reasons})
       when state in @active and verdict_state in ~w(needs_review blocked) do
    Enum.any?(reasons, fn reason ->
      Map.get(@classes, reason["rule"]) == :agent and Items.build([reason], nil, nil) != []
    end)
  end

  defp answers_needed?(_state, _verdict), do: false

  defp answers(row), do: Review.current_answers(%ChangeRequest{id: row.id, head: row.head})
end
