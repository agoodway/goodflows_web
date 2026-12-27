defmodule GoodFlows.ChangeRequests.Evidence do
  @moduledoc """
  Selects the run that decides each required workflow on one commit (a
  change request's head or a merge resolution's commit) and judges it
  (contract v1, "Web decides whether a run counts"). Verdicts, the review
  packet, the dashboard and the API all read the result from the verdict,
  so a badge and a count never disagree with the gate.

  Each required workflow gets an assessment: `state` is `qualified`,
  `failed`, `unqualified` (with a `detail` from `details/0`) or `missing`;
  `run_id` is the run judged, nil for `missing` and when no run could be
  ordered; `strict` tells which rule applied.

  **Legacy rule** (the workflow has no `evidence.required_jobs` entry): the
  candidates are the workflow's runs on the commit whose source is not
  dirty (unknown counts as clean), leaving out known `selected`, `retry`
  and `diagnostic` runs, which are informational. The newest by
  `started_at` decides: `passed` qualifies, `failed` fails, `cancelled` is
  missing.

  **Strict rule** (the workflow has a job floor): children, known partial
  scopes and runs whose producer `GoodFlows.WorkflowRuns.Producer` does not
  verify are left out before ranking. Within one verified CI lineage the
  higher attempt is newer; otherwise the later distinct `started_at` is.
  The newest is then judged, so a newer full failure, cancellation or
  missing proof is never filtered away to recover an older pass: a failure
  fails; a legacy record, cancellation, dirty or unknown checkout, an
  unapproved config mode, missing or incomplete enforcement, a floor the
  run's requirements do not cover, or incomplete child proof is
  `unqualified`. A required call qualifies only when its child run is
  stored in the same project, pairs with the call (parent, caller job,
  workflow, commit, root and scope), passed, met its own floor and has a
  passing leaf with a command executed, found within #{8} levels.

  In both rules, newest candidates that start in the same second and judge
  differently are `ambiguous_order` with no run: arrival order and UUIDs
  never decide freshness. Without a producer binding that offers strict
  authorization (`Producer.strict_available?/0`), every strict candidate is
  untrusted, so a strict workflow never qualifies.

  `eligibility/1` judges one run without a policy, for the run pages.
  """

  import Ecto.Query

  alias GoodFlows.Repo
  alias GoodFlows.WorkflowRuns.{Producer, Run}

  @partial_scopes ~w(selected retry diagnostic)
  @approved_modes ~w(base_only reject_overrides)
  @max_child_depth 8
  @max_children 64
  @max_candidates 500

  @details ~w(untrusted_producer legacy_record cancelled dirty_checkout unknown_cleanliness
              config_mode_not_approved enforcement_missing enforcement_incomplete
              floor_not_covered policy_job_not_passed ambiguous_order child_proof_incomplete)

  @fields [
    :run_id,
    :workflow,
    :outcome,
    :started_at,
    :source_commit,
    :source_dirty,
    :ci,
    :parent_run_id,
    :caller_job,
    :execution_scope,
    :root_run_id,
    :config_mode,
    :requirements,
    :api_key_id,
    :account_id,
    :project_id
  ]

  @typedoc "Anything with the account and project to look in, such as a change request."
  @type owner :: %{
          required(:account_id) => Ecto.UUID.t(),
          required(:project_id) => Ecto.UUID.t(),
          optional(atom()) => term()
        }

  @typedoc "How a required workflow stands on one commit."
  @type assessment :: %{String.t() => String.t() | boolean() | nil}

  @doc "The `detail` values of an `unqualified` assessment."
  @spec details() :: [String.t()]
  def details, do: @details

  @doc "The config modes strict evidence accepts."
  @spec approved_modes() :: [String.t()]
  def approved_modes, do: @approved_modes

  @doc """
  The assessment of every required workflow of `policy` on `commit` in
  the account and project of `owner` (a change request or project with
  `account_id` and `project_id`), keyed by workflow name.
  """
  @spec select(owner(), String.t() | nil, map()) :: %{String.t() => assessment()}
  def select(_owner, nil, _policy), do: %{}

  def select(owner, commit, policy) do
    evidence = policy.effective["evidence"]
    names = evidence["required_workflows"]
    floors = evidence["required_jobs"] || %{}
    runs = if names == [], do: [], else: candidates(owner, commit, names)
    by_workflow = Enum.group_by(runs, & &1.workflow)

    Map.new(names, fn name ->
      runs = Map.get(by_workflow, name, [])

      assessment =
        case Map.fetch(floors, name) do
          {:ok, floor} -> strict(runs, floor, commit)
          :error -> legacy(runs)
        end

      {name, assessment}
    end)
  end

  defp candidates(owner, commit, names) do
    Repo.all(
      from r in Run,
        where:
          r.account_id == ^owner.account_id and r.project_id == ^owner.project_id and
            r.source_commit == ^commit and r.workflow in ^names,
        order_by: [desc: r.started_at, desc: r.run_id],
        limit: @max_candidates,
        select: struct(r, ^@fields)
    )
  end

  defp legacy(runs) do
    case Enum.reject(runs, &(&1.source_dirty == true or &1.execution_scope in @partial_scopes)) do
      [] -> assess("missing", nil, nil, false)
      candidates -> newest(candidates, &legacy_judge/1)
    end
  end

  defp legacy_judge(%Run{outcome: "passed"} = run), do: assess("qualified", run, nil, false)
  defp legacy_judge(%Run{outcome: "failed"} = run), do: assess("failed", run, nil, false)
  defp legacy_judge(%Run{}), do: assess("missing", nil, nil, false)

  defp strict(runs, floor, commit) do
    roots = Enum.reject(runs, &(&1.parent_run_id != nil or &1.execution_scope in @partial_scopes))
    trusted = if Producer.strict_available?(), do: Enum.flat_map(roots, &verified/1), else: []

    cond do
      trusted != [] -> trusted |> latest_attempts() |> newest(&strict_judge(&1, floor, commit))
      roots != [] -> assess("unqualified", nil, "untrusted_producer", true)
      true -> assess("missing", nil, nil, true)
    end
  end

  defp verified(run) do
    case Producer.verify(run) do
      {:verified, producer} -> [{run, producer}]
      :unknown -> []
    end
  end

  # Within one verified lineage only its highest attempt can be newest.
  # A lineage without attempt numbers keeps every run, ordered by time.
  defp latest_attempts(trusted) do
    {lineages, loose} = Enum.split_with(trusted, fn {_run, p} -> p.lineage && p.attempt end)

    kept =
      lineages
      |> Enum.group_by(fn {_run, p} -> p.lineage end)
      |> Enum.flat_map(fn {_lineage, runs} ->
        top = runs |> Enum.map(fn {_run, p} -> p.attempt end) |> Enum.max()
        Enum.filter(runs, fn {_run, p} -> p.attempt == top end)
      end)

    Enum.map(kept ++ loose, &elem(&1, 0))
  end

  # The newest `started_at` decides. Runs that share it must judge alike;
  # otherwise nothing orders them and the check cannot pass. The run shown
  # among equal judgements is the greatest run_id, for display only.
  defp newest(runs, judge) do
    latest = runs |> Enum.map(& &1.started_at) |> Enum.max(DateTime)

    runs
    |> Enum.filter(&(DateTime.compare(&1.started_at, latest) == :eq))
    |> Enum.sort_by(& &1.run_id, :desc)
    |> Enum.map(judge)
    |> case do
      [only] ->
        only

      [first | _rest] = judged ->
        if judged |> Enum.map(&Map.delete(&1, "run_id")) |> Enum.uniq() |> length() == 1,
          do: first,
          else: assess("unqualified", nil, "ambiguous_order", first["strict"])
    end
  end

  defp strict_judge(%Run{outcome: "failed"} = run, _floor, _commit),
    do: assess("failed", run, nil, true)

  defp strict_judge(run, floor, commit) do
    case unqualified(run, floor, commit) do
      nil -> assess("qualified", run, nil, true)
      detail -> assess("unqualified", run, detail, true)
    end
  end

  defp unqualified(run, floor, commit) do
    run_detail(run) || floor_detail(run.requirements, floor) || child_detail(run, floor, commit)
  end

  # The judgement of a strict root that no policy floor affects, in the
  # contract's order. nil means it could qualify.
  defp run_detail(%Run{execution_scope: nil}), do: "legacy_record"
  defp run_detail(%Run{outcome: "cancelled"}), do: "cancelled"
  defp run_detail(%Run{source_dirty: true}), do: "dirty_checkout"
  defp run_detail(%Run{source_dirty: nil}), do: "unknown_cleanliness"

  defp run_detail(%Run{config_mode: mode}) when mode not in @approved_modes,
    do: "config_mode_not_approved"

  defp run_detail(%Run{requirements: %{"enforced" => true, "complete" => true}}), do: nil
  defp run_detail(%Run{requirements: %{"enforced" => true}}), do: "enforcement_incomplete"
  defp run_detail(%Run{}), do: "enforcement_missing"

  defp floor_detail(requirements, floor) do
    cond do
      not Enum.all?(floor, &(&1 in requirements["required"])) -> "floor_not_covered"
      not Enum.all?(floor, &(&1 in requirements["passed"])) -> "policy_job_not_passed"
      true -> nil
    end
  end

  defp child_detail(run, floor, commit) do
    calls =
      for %{"name" => name, "workflow" => _} = result <- payload_results(run),
          name in floor,
          do: result

    if Enum.all?(calls, &child_proven?(run, &1, commit)), do: nil, else: "child_proof_incomplete"
  end

  defp payload_results(%Run{} = run) do
    Repo.one(
      from r in Run,
        where:
          r.account_id == ^run.account_id and r.project_id == ^run.project_id and
            r.run_id == ^run.run_id,
        select: fragment("?->'results'", r.payload)
    ) || []
  end

  defp child_proven?(root, call, commit) do
    case prove(root, call, commit, root.run_id, 1, MapSet.new([root.run_id])) do
      {:ok, _seen} -> true
      :error -> false
    end
  end

  # A call is proven by a stored child that pairs with it and holds a
  # passing leaf that ran a command, directly or through its own calls.
  defp prove(_parent, _call, _commit, _root_id, depth, _seen) when depth > @max_child_depth,
    do: :error

  defp prove(parent, %{"child_run_id" => child_id} = call, commit, root_id, depth, seen) do
    with false <- MapSet.member?(seen, child_id),
         true <- MapSet.size(seen) <= @max_children,
         %Run{} = child <- child_run(parent, child_id),
         true <- pairs?(child, parent, call, commit, root_id) do
      leaf(child, payload_results(child), commit, root_id, depth, MapSet.put(seen, child_id))
    else
      _other -> :error
    end
  end

  defp prove(_parent, _call, _commit, _root_id, _depth, _seen), do: :error

  defp child_run(parent, child_id) do
    Repo.one(
      from r in Run,
        where:
          r.account_id == ^parent.account_id and r.project_id == ^parent.project_id and
            r.run_id == ^child_id,
        select: struct(r, ^@fields)
    )
  end

  defp pairs?(child, parent, call, commit, root_id) do
    child.parent_run_id == parent.run_id and child.caller_job == call["name"] and
      child.workflow == call["workflow"] and child.source_commit == commit and
      child.root_run_id == root_id and child.execution_scope == parent.execution_scope and
      child.outcome == "passed" and own_floor_met?(child.requirements)
  end

  defp own_floor_met?(nil), do: true
  defp own_floor_met?(%{"enforced" => true, "met" => true}), do: true
  defp own_floor_met?(_requirements), do: false

  defp leaf(child, results, commit, root_id, depth, seen) do
    if Enum.any?(results, &passing_leaf?/1) do
      {:ok, seen}
    else
      results
      |> Enum.filter(&(&1["status"] == "passed" and Map.has_key?(&1, "workflow")))
      |> Enum.find_value(:error, &proven(prove(child, &1, commit, root_id, depth + 1, seen)))
    end
  end

  defp proven({:ok, _seen} = ok), do: ok
  defp proven(:error), do: nil

  defp passing_leaf?(result),
    do:
      result["status"] == "passed" and result["executed"] == true and
        not Map.has_key?(result, "workflow")

  defp assess(state, run, detail, strict?) do
    %{
      "state" => state,
      "run_id" => run && run.run_id,
      "detail" => detail,
      "strict" => strict?
    }
  end

  @doc """
  How one stored run stands as merge evidence, before any policy floor:

    * `{:informational, "child" | scope}`: a called run, or a known
      `selected`, `retry` or `diagnostic` run, which never decides a check
    * `{:ineligible, detail}`: a root the strict rule would not count, with
      the `details/0` value (`untrusted_producer` first)
    * `{:failed, nil}`: a failed root, which blocks wherever it is newest
    * `{:eligible, nil}`: a root that qualifies wherever its requirements
      cover the policy's floor and its required calls are proven
  """
  @spec eligibility(Run.t()) ::
          {:eligible | :failed, nil} | {:informational | :ineligible, String.t()}
  def eligibility(%Run{parent_run_id: parent}) when parent != nil, do: {:informational, "child"}

  def eligibility(%Run{execution_scope: scope}) when scope in @partial_scopes,
    do: {:informational, scope}

  def eligibility(%Run{} = run) do
    trusted? = Producer.strict_available?() and match?({:verified, _}, Producer.verify(run))

    cond do
      run.outcome == "failed" -> {:failed, nil}
      not trusted? -> {:ineligible, "untrusted_producer"}
      detail = run_detail(run) -> {:ineligible, detail}
      true -> {:eligible, nil}
    end
  end
end
