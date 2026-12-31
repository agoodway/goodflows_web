defmodule GoodFlows.ChangeRequests.Rules do
  @moduledoc """
  The pure verdict function (design D6).

  `evaluate/1` takes the change request's current head, the Git facts and
  claims stored for it, the assessment of each required workflow on the
  head (`GoodFlows.ChangeRequests.Evidence`), and the compiled effective
  policy, and returns the verdict
  `state`, its `reasons`, the `head`, the `policy_version` and the
  `inputs` digests. It reads nothing else, so the same inputs always give
  the same verdict.

  Each reason has a stable `rule`, the `outcome` it contributes, a
  `subject` (strings, sorted unless the rule defines an order) and a
  `message`. `rule` plus `subject` is unique within a verdict. Reasons are
  ordered by outcome precedence (`pending`, `blocked`, `needs_review`),
  then `rule`, then `subject`, and `state` is the first reason's outcome,
  or `mergeable` when none fired.

  Without a head, only `git_facts_missing` (`subject` `[]`) fires. With a
  head but no Git facts for it and the target branch, `git_facts_missing`
  (`[head]`) and the required-workflow rules fire. With facts but no
  claims, `claims_missing` replaces the claims rules.

  `inputs.approved_type` is the type of the linked change's approved
  version, or nil when it has none. Only `scenario_set_approval` reads it:
  a `chore` has no scenarios to approve, so the rule adds nothing for one.

  Grading (`add-change-request-grading`) reads `inputs.grading`
  (`GoodFlows.ChangeRequests.Grading`). `scenario_set_approval` and
  `scenario_set_missing` read no Git facts and always run; every other
  grading rule runs only once facts exist for the head, and `spec_gap`
  only once claims do too. Scenario reasons have `subject`
  `[source, scenario id]`; `spec_gap` has `[capability, requirement,
  scenario]`. The verdict also carries `scenarios`, `coverage` and the
  `counted_runs`.

  A change request with only a diff set, under `require_approved_intent`,
  follows `scenarios.diff_only`: `needs_review` adds `diff_only_set` on
  every head; `weakening` adds `diff_set_weakened` (`["diff", id]`) for
  each Must of the diff baseline that the graded current version removes
  or demotes, when no change is linked; `ignore` adds neither.

  Merge coordination (`add-change-request-merge`) reads `inputs.parent`
  (the parent's number and state, or nil) and `inputs.merge_result` (the
  held lease's `base` and its merge-result runs, or nil when the check
  does not apply). A `draft` or `open` parent adds `parent_not_merged` and
  a `closed` one `parent_closed` (both `pending`, `subject` `[<parent
  number>]`), whatever the facts. With facts, the merge-result check uses
  the newest merge-result run of each graded set (a run holds one result
  per scenario of its set, so this is the newest result per Must): each
  Must that is not `passed` adds `merge_result_failed` (`blocked`,
  `[source, id]`), a Must without a result counting as `not_run`, and a
  graded set without such a run adds `merge_result_ungraded` (`pending`,
  `[<lease base>]`). With no graded set the check adds nothing, so a
  change request graded without scenario sets is never held for a
  merge-result run it cannot have. Merge-result runs never grade the
  branch.

  Merge conflict resolutions (`add-merge-conflict-resolution-report`)
  read `inputs.resolution` (the applying resolution, or nil). With one,
  each `paths` policy entry whose outcome is not `ignore` and whose glob
  matches a resolved path adds `merge_conflict_resolved` with that
  outcome and subject `[glob, key, matched paths…]`, and each feature of
  the index a resolved path maps to that a counted run drove with
  `passed` adds `merge_conflict_resolved` (`needs_review`,
  `["feature:<id>", key, mapped paths…]`); `key` is the `patch_id`, or
  `commit:<commit>` without one, and these subjects keep that order. Each
  required workflow assessed `missing` on the resolution's commit adds
  `merge_result_workflow_missing` (`pending`), one assessed `failed` adds
  `merge_result_workflow_failed` (`blocked`), both with subject `[name]`,
  and one assessed `unqualified` adds `merge_result_workflow_unqualified`
  (`pending`, `[name, detail]`).

  On the head, the same assessments add `required_workflow_missing`
  (`pending`, `[name]`), `required_workflow_failed` (`blocked`, `[name]`)
  and `required_workflow_unqualified` (`pending`, `[name, detail]`).
  `inputs.required_workflows` keeps each workflow's judged run id, and
  `inputs.workflow_evidence` (and `inputs.resolution_workflow_evidence`
  while a resolution applies) keeps the whole assessments.

  Change dependencies (`add-change-request-dependencies`) read
  `inputs.dependencies`: one entry per change id the change request
  depends on, with the other change requests of the project that link it
  (`number` and `state`, by number). Each id that no `merged` change request
  links adds `dependency_not_merged` (`pending`, `subject` `[<change id>]`),
  whatever the facts. Its message says whether a linking change request is
  still `draft` or `open`, every one is `closed`, or none links it.
  `inputs.dependencies` in the verdict lists the ids.

  Code reviews (`require-code-reviews`) read `inputs.code_reviews`
  (`GoodFlows.CodeReviews.verdict_inputs/1`) under the policy's
  `code_review` section, once facts exist for the head. At most one of
  three rules fires. A deciding review that failed, on whichever commit,
  adds `code_review_failed` (`blocked`) or `code_review_needs_person`
  (`needs_review`), both with subject `[<its review_id>]`, as
  `failed_outcome` says; the second replaces the first from `max_failed`
  failed reviews on. Otherwise `required` adds `code_review_missing`
  (`pending`, `[]`) while no review counts or, with `cover_head`, the
  deciding one does not count at the head by the verify runs' rule
  (`Grading.counts?/4`) under this policy's ignored paths. A change request
  that takes no more reviews gets `code_review_needs_person` in place of
  the other two. That rule's message is built from the reviews alone: an
  approval carries only while the message stays the same.
  `inputs.code_review` in the verdict is the deciding review's id, or nil.
  """

  alias GoodFlows.ChangeRequests.Grading
  alias GoodFlows.FeatureIndex
  alias GoodFlows.ReviewPolicies.Document
  alias GoodFlows.ReviewPolicies.Glob

  @precedence ~w(pending blocked needs_review)
  @gated ~w(needs_review blocked)
  @failed_reviews ~w(fix_first dont_ship)

  @typedoc """
  A compiled policy: its version, effective document, `paths` regexes
  with `Document.builtin_paths/0` added,
  `evidence.ignore_paths` regexes with `Document.builtin_ignore_paths/0`
  added, and `coverage.ignore_paths` regexes.
  """
  @type policy :: %{
          required(:version) => non_neg_integer(),
          required(:effective) => map(),
          required(:globs) => [{String.t(), String.t(), Regex.t()}],
          optional(:ignore) => [Regex.t()],
          optional(:coverage_ignore) => [Regex.t()]
        }

  @typedoc """
  The assessment of a required workflow on one commit
  (`GoodFlows.ChangeRequests.Evidence.select/3`), or nil when none was made.
  """
  @type workflow_result :: GoodFlows.ChangeRequests.Evidence.assessment() | nil

  @typedoc "Everything the verdict depends on."
  @type inputs :: %{
          required(:head) => String.t() | nil,
          required(:git_facts) => %{document: map(), digest: binary()} | nil,
          required(:claims) => %{front_matter: map(), digest: binary()} | nil,
          required(:workflows) => %{String.t() => workflow_result()},
          required(:policy) => policy(),
          optional(:grading) => Grading.t(),
          optional(:approved_type) => String.t() | nil,
          optional(:parent) => %{number: pos_integer(), state: String.t()} | nil,
          optional(:merge_result) => %{base: String.t(), runs: [Grading.run()]} | nil,
          optional(:resolution) => resolution() | nil,
          optional(:dependencies) => [dependency()],
          optional(:code_reviews) => GoodFlows.CodeReviews.verdict_input() | nil
        }

  @typedoc """
  An applying merge conflict resolution: its lease's `base`, the merged
  `commit`, the resolved `paths`, the client's `patch_id` (or nil), the
  newest clean run of each required workflow on `commit`, and whether the
  change request holds a lease (`leased?`, true when absent).
  """
  @type resolution :: %{
          optional(:leased?) => boolean(),
          base: String.t(),
          commit: String.t(),
          paths: [String.t()],
          patch_id: String.t() | nil,
          workflows: %{String.t() => workflow_result()}
        }

  @typedoc "A change id the change request depends on, and the change requests linking it."
  @type dependency :: %{
          change_id: String.t(),
          change_requests: [%{number: pos_integer(), state: String.t()}]
        }

  @typedoc "One reason, as stored and rendered."
  @type reason :: %{String.t() => String.t() | [String.t()]}

  @typedoc "A computed verdict."
  @type verdict :: %{
          state: String.t(),
          head: String.t() | nil,
          policy_version: non_neg_integer(),
          reasons: [reason()],
          inputs: map(),
          scenarios: map(),
          coverage: map(),
          counted_runs: [String.t()]
        }

  @doc "Computes the verdict for `inputs`."
  @spec evaluate(inputs()) :: verdict()
  def evaluate(inputs) do
    inputs = Map.put_new(inputs, :grading, Grading.empty())
    reasons = inputs |> all_reasons() |> Enum.sort_by(&sort_key/1)

    %{
      state: state(reasons),
      head: inputs.head,
      policy_version: inputs.policy.version,
      reasons: reasons,
      inputs: digests(inputs),
      scenarios: scenarios_view(inputs),
      coverage: coverage_view(inputs),
      counted_runs: inputs.grading.runs |> Enum.map(& &1.run_id) |> Enum.sort()
    }
  end

  defp all_reasons(inputs) do
    facts? = inputs.head != nil and inputs.git_facts != nil

    reasons(inputs) ++
      set_presence_reasons(inputs) ++
      parent_reasons(inputs[:parent]) ++
      Enum.flat_map(Map.get(inputs, :dependencies, []), &dependency_reasons/1) ++
      if(facts?,
        do:
          grading_reasons(inputs) ++ merge_result_reasons(inputs) ++ code_review_reasons(inputs),
        else: []
      ) ++
      resolution_reasons(inputs)
  end

  defp code_review_reasons(%{code_reviews: %{} = reviews, policy: policy} = inputs) do
    settings = policy.effective["code_review"]

    case code_review_finding(reviews, settings, inputs) do
      nil -> []
      :needs_person -> [code_review_needs_person(reviews)]
      _agents when reviews.full? -> [code_review_needs_person(reviews)]
      :failed -> [code_review_failed(reviews, settings["max_failed"])]
      :missing -> [code_review_missing(reviews.deciding)]
    end
  end

  defp code_review_reasons(_inputs), do: []

  defp code_review_finding(reviews, settings, inputs) do
    failed_outcome =
      if failed_review?(reviews.deciding), do: settings["failed_outcome"], else: "ignore"

    cond do
      failed_outcome == "needs_review" -> :needs_person
      failed_outcome == "blocked" and reviews.failed >= settings["max_failed"] -> :needs_person
      failed_outcome == "blocked" -> :failed
      not settings["required"] -> nil
      review_counts?(reviews.deciding, settings, inputs) -> nil
      true -> :missing
    end
  end

  defp failed_review?(deciding), do: deciding != nil and deciding.outcome in @failed_reviews

  defp review_counts?(nil, _settings, _inputs), do: false
  defp review_counts?(_deciding, %{"cover_head" => false}, _inputs), do: true

  defp review_counts?(deciding, _settings, inputs) do
    commits = inputs.git_facts.document["commits"]
    Grading.counts?(deciding.commit, inputs.head, commits, Map.get(inputs.policy, :ignore, []))
  end

  defp code_review_missing(nil),
    do:
      reason(
        "code_review_missing",
        "pending",
        [],
        "The policy's code_review.required asks for a code review of committed code, and " <>
          "none is posted. Review the change and post the review"
      )

  defp code_review_missing(deciding),
    do:
      reason(
        "code_review_missing",
        "pending",
        [],
        "The policy's code_review.cover_head asks for a code review of the head, and the " <>
          "newest one, #{deciding.review_id}, does not cover it. Review the head and post " <>
          "the review"
      )

  defp code_review_failed(%{deciding: deciding, failed: failed}, max_failed),
    do:
      reason(
        "code_review_failed",
        "blocked",
        [deciding.review_id],
        "Code review #{deciding.review_id} failed with #{deciding.outcome}. Fix what it " <>
          "found and post a new review; a person decides after #{max_failed} failed in a " <>
          "row, and this is number #{failed}"
      )

  defp code_review_needs_person(%{deciding: deciding} = reviews) do
    {subject, why} =
      if failed_review?(deciding) do
        {deciding.review_id,
         "#{failed_in_a_row(reviews.failed)}, the last one #{deciding.review_id}"}
      else
        {(deciding && deciding.review_id) || reviews.newest,
         "The change request holds #{reviews.stored} code reviews, the most it can take, and " <>
           "none of them meets the policy"}
      end

    reason(
      "code_review_needs_person",
      "needs_review",
      [subject],
      why <> ". A person must approve going on without a passing review, or request a change"
    )
  end

  defp failed_in_a_row(1), do: "1 code review of committed code failed"
  defp failed_in_a_row(count), do: "#{count} code reviews of committed code failed in a row"

  defp resolution_reasons(%{resolution: %{} = resolution} = inputs) do
    key = resolution.patch_id || "commit:" <> resolution.commit

    resolved_glob_reasons(resolution, key, inputs.policy.globs) ++
      resolved_feature_reasons(resolution, key, inputs) ++
      merge_commit_workflow_reasons(resolution, inputs.policy)
  end

  defp resolution_reasons(_inputs), do: []

  defp resolved_glob_reasons(resolution, key, globs) do
    for {glob, outcome, regex} <- globs,
        outcome != "ignore",
        matched = Enum.filter(resolution.paths, &Glob.match?(regex, &1)),
        matched != [],
        do:
          reason(
            "merge_conflict_resolved",
            outcome,
            [glob, key | Enum.sort(matched)],
            "The merge conflict resolution changes #{Enum.join(Enum.sort(matched), ", ")}, " <>
              "which match #{glob}. Review the resolution in commit #{resolution.commit} " <>
              "before merging"
          )
  end

  defp resolved_feature_reasons(_resolution, _key, %{grading: %{index: nil}}), do: []

  defp resolved_feature_reasons(resolution, key, %{grading: grading, policy: policy}) do
    driven = driven_features(grading.runs)
    ignore = Map.get(policy, :ignore, []) ++ Map.get(policy, :coverage_ignore, [])

    resolution.paths
    |> Enum.flat_map(fn path ->
      %{features: ids} =
        FeatureIndex.map_files([%{"path" => path}], grading.index.features, ignore)

      for id <- ids, MapSet.member?(driven, id), do: {id, path}
    end)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.map(fn {id, paths} ->
      paths = Enum.sort(paths)

      reason(
        "merge_conflict_resolved",
        "needs_review",
        ["feature:" <> id, key | paths],
        "The merge conflict resolution changes #{Enum.join(paths, ", ")} in feature #{id}, " <>
          "which a verification run drove. Review the resolution in commit " <>
          "#{resolution.commit} before merging"
      )
    end)
  end

  defp merge_commit_workflow_reasons(resolution, policy) do
    for name <- policy.effective["evidence"]["required_workflows"],
        reason =
          merge_commit_workflow_reason(name, resolution, Map.get(resolution.workflows, name)),
        do: reason
  end

  defp merge_commit_workflow_reason(_name, _resolution, %{"state" => "qualified"}), do: nil

  defp merge_commit_workflow_reason(name, resolution, %{"state" => "failed"}),
    do:
      reason(
        "merge_result_workflow_failed",
        "blocked",
        [name],
        "Required workflow #{name} failed on the resolved merge commit " <>
          "#{resolution.commit}. " <> failed_workflow_next_step(resolution)
      )

  defp merge_commit_workflow_reason(name, resolution, %{
         "state" => "unqualified",
         "detail" => detail
       }),
       do:
         reason(
           "merge_result_workflow_unqualified",
           "pending",
           [name, detail],
           "Required workflow #{name} has no run on the resolved merge commit " <>
             "#{resolution.commit} that can count: " <>
             unqualified_message(detail) <> ". " <> missing_workflow_next_step(resolution)
         )

  defp merge_commit_workflow_reason(name, resolution, _missing),
    do:
      reason(
        "merge_result_workflow_missing",
        "pending",
        [name],
        "Required workflow #{name} has no clean, finished run on the resolved merge commit " <>
          "#{resolution.commit}. " <> missing_workflow_next_step(resolution)
      )

  defp missing_workflow_next_step(%{leased?: false}),
    do:
      "Acquire the merge lease again to merge afresh; " <>
        "the resolution is dropped and must be reported again"

  defp missing_workflow_next_step(_resolution), do: "Run it on that commit"

  defp failed_workflow_next_step(%{leased?: false}),
    do:
      "Acquire the merge lease again, fix the resolution in a new merge commit " <>
        "and report it again"

  defp failed_workflow_next_step(_resolution), do: "Fix the resolution and report it again"

  defp parent_reasons(%{number: number, state: state}) when state in ~w(draft open),
    do: [
      reason(
        "parent_not_merged",
        "pending",
        [Integer.to_string(number)],
        "The parent change request #{number} is not merged"
      )
    ]

  defp parent_reasons(%{number: number, state: "closed"}),
    do: [
      reason(
        "parent_closed",
        "pending",
        [Integer.to_string(number)],
        "The parent change request #{number} is closed"
      )
    ]

  defp parent_reasons(_parent), do: []

  defp dependency_reasons(%{change_id: id, change_requests: change_requests}) do
    states = Enum.map(change_requests, & &1.state)
    active = for %{number: n, state: state} <- change_requests, state in ~w(draft open), do: n
    way_out = "or rebase onto a commit where #{id} is archived"

    message =
      cond do
        "merged" in states ->
          nil

        active != [] ->
          "Change #{id} is not merged: #{linked_by(active)}. Merge it first, #{way_out}"

        change_requests != [] ->
          "Every change request linking change #{id} is closed " <>
            "(#{Enum.map_join(change_requests, ", ", & &1.number)}). " <>
            "Reopen and merge one, #{way_out}"

        true ->
          "No change request links change #{id}. Open and merge one, #{way_out}"
      end

    if message, do: [reason("dependency_not_merged", "pending", [id], message)], else: []
  end

  defp linked_by([number]), do: "change request #{number} links it"
  defp linked_by(numbers), do: "change requests #{Enum.join(numbers, ", ")} link it"

  defp merge_result_reasons(%{merge_result: %{base: base, runs: runs}, grading: grading}) do
    ungraded =
      reason(
        "merge_result_ungraded",
        "pending",
        [base],
        "No counted verification run grades the merge result on the lease's base"
      )

    grading
    |> graded_sets()
    |> Enum.flat_map(&merge_result_set(&1, runs, ungraded))
    |> Enum.uniq()
  end

  defp merge_result_reasons(_inputs), do: []

  defp merge_result_set({source, set}, runs, ungraded) do
    case newest_run(runs, source, set.digest) do
      nil -> [ungraded]
      run -> merge_result_failures(source, set, run)
    end
  end

  defp merge_result_failures(source, set, run) do
    for %{id: id, priority: "must"} <- set.scenarios,
        result = Map.get(run.results, id) || "not_run",
        result != "passed",
        do:
          reason(
            "merge_result_failed",
            "blocked",
            [source, id],
            "Must scenario #{id} of the #{source} set is #{result} on the merge result"
          )
  end

  defp require?(policy), do: policy.effective["scenarios"]["require_approved_intent"]

  defp set_presence_reasons(%{grading: %{linked?: true}, approved_type: "chore"}), do: []

  defp set_presence_reasons(%{grading: grading, policy: policy}) do
    cond do
      not require?(policy) ->
        []

      grading.linked? and (grading.intent == nil or not grading.intent.approved) ->
        subject = if grading.intent, do: [grading.intent.digest], else: []

        [
          reason(
            "scenario_set_approval",
            "pending",
            subject,
            "The intent scenario set has no approved current version"
          )
        ]

      not grading.linked? and grading.diff == nil ->
        [
          reason(
            "scenario_set_missing",
            "pending",
            [],
            "The change request has no linked change and no diff scenario set"
          )
        ]

      true ->
        []
    end
  end

  defp diff_only_reasons(%{diff: diff, intent: nil} = grading, policy) when diff != nil do
    case {require?(policy), policy.effective["scenarios"]["diff_only"]} do
      {true, "needs_review"} ->
        [
          reason(
            "diff_only_set",
            "needs_review",
            [],
            "No approved scenarios came before this change; a person must confirm " <>
              "the scenarios written with it are enough"
          )
        ]

      {true, "weakening"} when diff.graded and not grading.linked? ->
        Enum.map(Map.get(diff, :weakened, []), &weakened_reason(&1, diff))

      _other ->
        []
    end
  end

  defp diff_only_reasons(_grading, _policy), do: []

  defp grading_reasons(%{grading: grading, policy: policy} = inputs) do
    revision =
      if grading.diff != nil and not grading.diff.graded,
        do: [
          reason(
            "diff_set_revision",
            "pending",
            [grading.diff.revision],
            "The diff scenario set does not name the head"
          )
        ],
        else: []

    diff_only_reasons(grading, policy) ++
      revision ++
      Enum.flat_map(graded_sets(grading), &set_reasons(&1, grading.runs, policy)) ++
      spec_gap_reasons(inputs) ++ coverage_reasons(inputs)
  end

  defp weakened_reason(%{id: id, change: change}, diff) do
    reason(
      "diff_set_weakened",
      "needs_review",
      ["diff", id],
      "Diff scenario set version #{diff.version} #{change} Must scenario #{id} of " <>
        "baseline version #{diff.baseline.version}"
    )
  end

  defp graded_sets(grading) do
    for {source, set} <- [{"intent", grading.intent}, {"diff", grading.diff}],
        set != nil and set.graded,
        do: {source, set}
  end

  defp newest_run(runs, source, digest) do
    runs
    |> Enum.filter(&(&1.source == source and &1.digest == digest))
    |> Enum.max_by(&{DateTime.to_unix(&1.finished_at, :microsecond), &1.run_id}, fn -> nil end)
  end

  defp set_reasons({source, set}, runs, policy) do
    case newest_run(runs, source, set.digest) do
      nil ->
        [
          reason(
            "scenario_results_missing",
            "pending",
            [source],
            "No counted verification run grades the #{source} scenario set at the head"
          )
        ]

      run ->
        should = policy.effective["scenarios"]["should_failures"]

        for scenario <- set.scenarios,
            reason = scenario_reason(source, scenario, run.results[scenario.id], should),
            do: reason
    end
  end

  defp scenario_reason(source, %{id: id, priority: "must"}, result, _should)
       when result in ["failed", "not_run"],
       do:
         reason(
           "must_failed",
           "blocked",
           [source, id],
           "Must scenario #{id} of the #{source} set is #{result}"
         )

  defp scenario_reason(source, %{id: id, priority: "should"}, "failed", "needs_review"),
    do:
      reason(
        "should_failed",
        "needs_review",
        [source, id],
        "Should scenario #{id} of the #{source} set failed"
      )

  defp scenario_reason(source, %{id: id, priority: "should"}, "not_run", "needs_review"),
    do:
      reason(
        "should_not_run",
        "needs_review",
        [source, id],
        "Should scenario #{id} of the #{source} set was not run"
      )

  defp scenario_reason(_source, _scenario, _result, _should), do: nil

  defp spec_gap_reasons(%{grading: %{intent: %{graded: true} = intent}, claims: claims} = inputs)
       when claims != nil do
    outcome = inputs.policy.effective["scenarios"]["spec_gaps"]
    minimum = rank(inputs.policy.effective["claims"]["min_proof_level"])
    proven = proven_covers(claims.front_matter, minimum)

    for row <- intent.coverage,
        outcome != "ignore",
        row["status"] == "no_check",
        key = %{
          "capability" => row["capability"],
          "requirement" => row["requirement"],
          "scenario" => row["scenario"]
        },
        not MapSet.member?(proven, key),
        do:
          reason(
            "spec_gap",
            outcome,
            [row["capability"], row["requirement"], row["scenario"]],
            "A spec scenario has no QA check and no proven claim"
          )
  end

  defp spec_gap_reasons(_inputs), do: []

  defp proven_covers(%{"safe_because" => entries}, minimum) do
    for entry <- entries,
        is_map(entry["covers"]),
        rank(entry["proof"]) >= minimum,
        into: MapSet.new(),
        do: entry["covers"]
  end

  defp proven_covers(_claims, _minimum), do: MapSet.new()

  defp coverage_reasons(%{grading: grading, policy: policy, git_facts: %{document: document}}) do
    unmapped_outcome = policy.effective["coverage"]["unmapped_areas"]
    undriven_outcome = policy.effective["coverage"]["undriven_features"]

    cond do
      unmapped_outcome == "ignore" and undriven_outcome == "ignore" ->
        []

      grading.index == nil ->
        [
          reason(
            "feature_index_missing",
            "pending",
            [],
            "The project has no synced feature index"
          )
        ]

      true ->
        mapping = mapping(grading, policy, document)
        driven = driven_features(grading.runs)

        unmapped =
          for path <- mapping.unmapped,
              unmapped_outcome != "ignore",
              do:
                reason(
                  "unmapped_area",
                  unmapped_outcome,
                  [path],
                  "No feature for this changed file"
                )

        undriven =
          for id <- mapping.features,
              undriven_outcome != "ignore",
              not MapSet.member?(driven, id),
              do:
                reason(
                  "undriven_feature",
                  undriven_outcome,
                  [id],
                  "No verification run for this changed feature"
                )

        unmapped ++ undriven
    end
  end

  defp mapping(grading, policy, document) do
    FeatureIndex.map_files(
      document["diff"]["files"],
      grading.index.features,
      Map.get(policy, :ignore, []) ++ Map.get(policy, :coverage_ignore, [])
    )
  end

  defp driven_features(runs) do
    for run <- runs,
        feature <- run.features,
        feature["result"] == "passed",
        into: MapSet.new(),
        do: feature["id"]
  end

  defp scenarios_view(%{grading: grading, policy: policy}) do
    Map.new([{"intent", grading.intent}, {"diff", grading.diff}], fn
      {source, nil} ->
        {source, nil}

      {source, set} ->
        run = if set.graded, do: newest_run(grading.runs, source, set.digest)

        {source,
         %{
           "version" => set.version,
           "digest" => set.digest,
           "graded" => set.graded,
           "scenarios" =>
             Enum.map(set.scenarios, fn scenario ->
               %{
                 "id" => scenario.id,
                 "priority" => scenario.priority,
                 "result" => run && run.results[scenario.id],
                 "run_id" => run && run.run_id
               }
             end)
         }
         |> Map.merge(diff_view(source, set))
         |> Map.merge(if require?(policy), do: %{"approved" => set.approved}, else: %{})}
    end)
  end

  defp diff_view("diff", set),
    do: %{
      "accepted" => Map.get(set, :accepted, false),
      "baseline_version" => set[:baseline][:version]
    }

  defp diff_view(_source, _set), do: %{}

  defp coverage_view(%{grading: %{index: nil}}),
    do: %{"version" => nil, "unmapped_areas" => [], "features" => []}

  defp coverage_view(%{git_facts: nil, grading: grading}),
    do: %{"version" => grading.index.version, "unmapped_areas" => [], "features" => []}

  defp coverage_view(
         %{grading: grading, policy: policy, git_facts: %{document: document}} = inputs
       ) do
    if inputs.head == nil do
      %{"version" => grading.index.version, "unmapped_areas" => [], "features" => []}
    else
      mapping = mapping(grading, policy, document)
      driven = driven_features(grading.runs)

      %{
        "version" => grading.index.version,
        "unmapped_areas" => mapping.unmapped,
        "features" =>
          Enum.map(mapping.features, &%{"id" => &1, "driven" => MapSet.member?(driven, &1)})
      }
    end
  end

  defp state([]), do: "mergeable"
  defp state([%{"outcome" => outcome} | _rest]), do: outcome

  defp sort_key(%{"outcome" => outcome, "rule" => rule, "subject" => subject}),
    do: {Enum.find_index(@precedence, &(&1 == outcome)), rule, subject}

  defp reasons(%{head: nil}),
    do: [reason("git_facts_missing", "pending", [], "No Git facts have been reported")]

  defp reasons(%{git_facts: nil, head: head} = inputs) do
    [
      reason(
        "git_facts_missing",
        "pending",
        [head],
        "No Git facts are reported for the head and target branch"
      )
      | workflow_reasons(inputs)
    ]
  end

  defp reasons(%{claims: nil, head: head} = inputs) do
    [
      reason("claims_missing", "pending", [head], "No claims are uploaded for the head")
      | workflow_reasons(inputs) ++ facts_reasons(inputs)
    ]
  end

  defp reasons(inputs),
    do: workflow_reasons(inputs) ++ facts_reasons(inputs) ++ claims_reasons(inputs)

  defp workflow_reasons(%{workflows: workflows, policy: policy}) do
    for name <- policy.effective["evidence"]["required_workflows"],
        reason = workflow_reason(name, Map.get(workflows, name)),
        do: reason
  end

  defp workflow_reason(_name, %{"state" => "qualified"}), do: nil

  defp workflow_reason(name, %{"state" => "failed"}),
    do:
      reason(
        "required_workflow_failed",
        "blocked",
        [name],
        "Required workflow #{name} failed on the head"
      )

  defp workflow_reason(name, %{"state" => "unqualified", "detail" => detail}),
    do:
      reason(
        "required_workflow_unqualified",
        "pending",
        [name, detail],
        "Required workflow #{name} has no run on the head that can count: " <>
          unqualified_message(detail)
      )

  defp workflow_reason(name, _missing),
    do:
      reason(
        "required_workflow_missing",
        "pending",
        [name],
        "Required workflow #{name} has no clean, finished run on the head"
      )

  @unqualified_messages %{
    "untrusted_producer" => "this server cannot verify who produced its runs",
    "legacy_record" => "the newest run did not report its scope or requirements",
    "cancelled" => "the newest run was cancelled",
    "dirty_checkout" => "the newest run tested a dirty checkout",
    "unknown_cleanliness" => "the newest run did not report whether its checkout was clean",
    "config_mode_not_approved" =>
      "the newest run did not use base_only or reject_overrides configuration",
    "enforcement_missing" => "the newest run did not enforce its required jobs",
    "enforcement_incomplete" => "the newest run did not account for every required job",
    "floor_not_covered" => "the newest run did not require every job the policy requires",
    "policy_job_not_passed" => "a job the policy requires did not pass in the newest run",
    "ambiguous_order" => "runs that started in the same second disagree and nothing orders them",
    "child_proof_incomplete" =>
      "a required call's child run is not stored or does not prove a passing job"
  }

  @doc "The plain-language reason for an `unqualified` assessment's `detail`."
  @spec unqualified_message(String.t()) :: String.t()
  def unqualified_message(detail), do: Map.fetch!(@unqualified_messages, detail)

  defp facts_reasons(%{git_facts: %{document: document}, policy: policy}) do
    files = document["diff"]["files"]
    path_reasons(files, policy.globs) ++ size_reasons(files, policy.effective["size"])
  end

  defp path_reasons(files, globs) do
    for {glob, outcome, regex} <- globs,
        outcome != "ignore",
        matched = matched_paths(files, regex),
        matched != [],
        do:
          reason(
            "path_match",
            outcome,
            [glob | matched],
            "The diff touches paths matching #{glob}"
          )
  end

  defp matched_paths(files, regex) do
    files
    |> Enum.flat_map(&[&1["path"], &1["old_path"]])
    |> Enum.filter(&(is_binary(&1) and Glob.match?(regex, &1)))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp size_reasons(files, size) do
    count = length(files)
    lines = Enum.reduce(files, 0, &(&1["additions"] + &1["deletions"] + &2))
    max_files = size["max_changed_files"]
    max_lines = size["max_changed_lines"]

    files_reason =
      if count > max_files,
        do: [
          reason(
            "max_changed_files",
            "needs_review",
            [],
            "The diff changes #{count} files, more than #{max_files}"
          )
        ],
        else: []

    lines_reason =
      if lines > max_lines,
        do: [
          reason(
            "max_changed_lines",
            "needs_review",
            [],
            "The diff changes #{lines} lines, more than #{max_lines}"
          )
        ],
        else: []

    files_reason ++ lines_reason
  end

  defp claims_reasons(%{claims: %{front_matter: claims}, policy: policy}) do
    settings = policy.effective["claims"]

    door_reason(claims, settings["one_way_door"]) ++
      proof_reason(claims, settings["min_proof_level"]) ++
      open_items_reason(claims, settings["open_items"])
  end

  defp door_reason(%{"door" => "one_way"}, outcome) when outcome in @gated,
    do: [reason("one_way_door", outcome, [], "The claims call this change a one-way door")]

  defp door_reason(_claims, _outcome), do: []

  defp proof_reason(%{"safe_because" => entries}, minimum) do
    floor = rank(minimum)

    case entries |> Enum.filter(&(rank(&1["proof"]) < floor)) |> Enum.map(& &1["fact"]) do
      [] ->
        []

      facts ->
        [
          reason(
            "proof_below_minimum",
            "needs_review",
            Enum.sort(facts),
            proof_message(length(facts), minimum)
          )
        ]
    end
  end

  defp proof_message(1, minimum),
    do:
      "1 claim about why the change is safe has less proof than the policy's minimum, #{minimum}"

  defp proof_message(count, minimum),
    do:
      "#{count} claims about why the change is safe have less proof than the policy's minimum, #{minimum}"

  defp rank(level), do: Enum.find_index(Document.proof_levels(), &(&1 == level))

  defp open_items_reason(%{"left_open" => left_open, "questions" => questions}, outcome)
       when outcome in @gated and (left_open != [] or questions != []) do
    subject = Enum.sort(Enum.map(left_open, & &1["risk"]) ++ Enum.map(questions, & &1["id"]))
    [reason("open_items", outcome, subject, "The claims leave risks or questions open")]
  end

  defp open_items_reason(_claims, _outcome), do: []

  defp reason(rule, outcome, subject, message),
    do: %{"rule" => rule, "outcome" => outcome, "subject" => subject, "message" => message}

  defp digests(%{grading: grading} = inputs) do
    %{
      "git_facts" => hex(inputs[:git_facts]),
      "claims" => hex(inputs[:claims]),
      "required_workflows" =>
        Map.new(inputs.workflows, fn {name, result} -> {name, result && result["run_id"]} end),
      "workflow_evidence" => inputs.workflows,
      "resolution_workflow_evidence" =>
        case inputs[:resolution] do
          %{workflows: workflows} -> workflows
          _none -> nil
        end,
      "approved_intent_digest" =>
        if(grading.intent && grading.intent.approved, do: grading.intent.digest),
      "diff_baseline_digest" => grading.diff && grading.diff[:baseline][:digest],
      "counted_runs" => grading.runs |> Enum.map(& &1.run_id) |> Enum.sort(),
      "feature_index_version" => grading.index && grading.index.version,
      "dependencies" => inputs |> Map.get(:dependencies, []) |> Enum.map(& &1.change_id),
      "code_review" => deciding_review_id(inputs[:code_reviews])
    }
  end

  defp deciding_review_id(%{deciding: %{review_id: id}}), do: id
  defp deciding_review_id(_none), do: nil

  defp hex(%{digest: digest}), do: Base.encode16(digest, case: :lower)
  defp hex(nil), do: nil
end
