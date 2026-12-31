defmodule GoodFlowsWeb.ChangeRequestLive.ReasonText do
  @moduledoc """
  The plain words the change request page uses for verdict reasons: a
  short phrase per kind of reason for the summary lines, and one sentence
  per reason for the list below them. The wording comes from each reason's
  rule and subject, never its stored message, except for a rule this
  module does not know. The stored messages, which the API and the CLI
  return, stay as they are.

  The context `ctx` holds `merged?` (past tense, "the merged commit"),
  `head`, `target` (the target branch), `names` (scenario names by set
  source and id), `claims` (the claims front matter or nil), `item_ids`
  (review item ids on the page), `evidence?` (whether the QA scenarios
  and Workflow runs panels are on the page), `parent_path`,
  `resolution_commit` (the merged commit of the conflict resolution that
  applies, or applied at merge, or nil) and `leased?` (whether the change
  request holds a merge lease).
  """

  alias GoodFlows.Review.Items

  @count_nouns %{
    "scenario_set_approval" => {"set approval", "set approvals"},
    "diff_only_set" => {"scenario set check", "scenario set checks"},
    "diff_set_weakened" => {"weakened diff scenario", "weakened diff scenarios"},
    "failed_scenario" => {"failed scenario", "failed scenarios"},
    "not_run" => {"scenario not run", "scenarios not run"},
    "spec_gap" => {"spec gap", "spec gaps"},
    "one_way_door" => {"one-way door", "one-way doors"},
    "unproven_claim" => {"claim check", "claim checks"},
    "open_item" => {"open risk", "open risks"},
    "question" => {"question", "questions"},
    "sensitive_path" => {"sensitive path", "sensitive paths"},
    "size" => {"size limit", "size limits"},
    "unmapped_area" => {"changed file without a feature", "changed files without a feature"},
    "undriven_feature" =>
      {"changed feature without a verification run",
       "changed features without a verification run"},
    "merge_conflict_resolved" => {"resolved merge conflict", "resolved merge conflicts"},
    "code_review" => {"code review decision", "code review decisions"}
  }

  # Rules that are review items when their outcome is needs_review. When a
  # policy makes them blocked or pending, the summary counts them with the
  # same nouns as the review items.
  @item_rules ~w(diff_only_set diff_set_weakened spec_gap one_way_door unmapped_area
                 undriven_feature should_failed should_not_run proof_below_minimum path_match
                 max_changed_files max_changed_lines open_items merge_conflict_resolved
                 code_review_needs_person)

  @type phrase :: %{text: String.t(), href: String.t() | nil}
  @type sentence :: %{text: String.t(), link: %{label: String.t(), href: String.t()} | nil}

  @doc "`count` items of `kind`, such as `8 changed files without a feature`."
  @spec count_label(String.t(), non_neg_integer()) :: String.t()
  def count_label(kind, count) do
    {one, many} = Map.get(@count_nouns, kind, {kind, kind})
    "#{count} #{if count == 1, do: one, else: many}"
  end

  @doc """
  The summary phrases for `reasons` (all of one outcome), in reason order:
  a list of `%{text: String.t(), href: String.t() | nil}`. Reasons that
  are review items when needs review become counts by item kind.
  """
  @spec phrases([map()], map()) :: [phrase()]
  def phrases(reasons, ctx) do
    {items, others} = Enum.split_with(reasons, &(&1["rule"] in @item_rules))

    others
    |> chunk_by_rule()
    |> Enum.flat_map(fn {rule, group} -> rule_phrases(rule, group, ctx) end)
    |> Kernel.++(count_phrases(items, ctx))
  end

  defp chunk_by_rule(reasons) do
    reasons
    |> Enum.group_by(& &1["rule"])
    |> Enum.sort_by(fn {_rule, [first | _]} -> Enum.find_index(reasons, &(&1 == first)) end)
  end

  defp count_phrases([], _ctx), do: []

  defp count_phrases(reasons, ctx) do
    as_items = Enum.map(reasons, &Map.put(&1, "outcome", "needs_review"))
    items = Items.build(as_items, ctx.claims)
    counted = MapSet.new(items, & &1.rule)

    counts =
      items
      |> Enum.map(& &1.kind)
      |> Enum.frequencies_by(& &1)
      |> Enum.sort_by(fn {kind, _n} -> Enum.find_index(items, &(&1.kind == kind)) end)
      |> Enum.map(fn {kind, n} -> phrase(count_label(kind, n)) end)

    # open_items without claims at hand gives no item; say it in words.
    uncounted =
      for reason <- reasons, not MapSet.member?(counted, reason["rule"]), uniq: true do
        phrase(String.trim_trailing(sentence(reason, ctx).text, "."))
      end

    counts ++ uncounted
  end

  defp rule_phrases("required_workflow_missing", reasons, ctx),
    do:
      for(
        [name] <- subjects(reasons),
        do:
          phrase("The #{name} workflow #{t(ctx, "has", "had")} not finished", workflow(name, ctx))
      )

  defp rule_phrases("required_workflow_failed", reasons, ctx),
    do:
      for(
        [name] <- subjects(reasons),
        do: phrase("The #{name} workflow failed", workflow(name, ctx))
      )

  defp rule_phrases("merge_result_workflow_missing", reasons, ctx),
    do:
      for(
        [name] <- subjects(reasons),
        do:
          phrase(
            "The #{name} workflow #{t(ctx, "has", "had")} not finished on the resolved merge commit"
          )
      )

  defp rule_phrases("merge_result_workflow_failed", reasons, _ctx),
    do:
      for(
        [name] <- subjects(reasons),
        do: phrase("The #{name} workflow failed on the resolved merge commit")
      )

  defp rule_phrases("scenario_results_missing", reasons, ctx),
    do:
      for(
        [source] <- subjects(reasons),
        do:
          phrase(
            "Nobody #{t(ctx, "has", "had")} run the #{short_set(source)}",
            set_link(source, ctx)
          )
      )

  defp rule_phrases("must_failed", [reason], ctx) do
    [source, id] = reason["subject"]

    phrase("Required scenario #{id} #{result(reason)}", scenario_link(source, id, ctx))
    |> List.wrap()
  end

  defp rule_phrases("must_failed", reasons, ctx) do
    verb =
      case reasons |> Enum.map(&result/1) |> Enum.uniq() do
        ["failed"] -> "failed"
        ["was skipped"] -> "were skipped"
        _mixed -> "failed or were skipped"
      end

    [phrase("#{length(reasons)} required scenarios #{verb}", sets_link(reasons, ctx))]
  end

  defp rule_phrases("merge_result_failed", [reason], ctx) do
    [source, id] = reason["subject"]
    fails = t(ctx, "fails", "failed")

    [
      phrase(
        "Required scenario #{id} #{fails} after merging into #{ctx.target}",
        scenario_link(source, id, ctx)
      )
    ]
  end

  defp rule_phrases("merge_result_failed", reasons, ctx),
    do: [
      phrase(
        "#{length(reasons)} required scenarios #{t(ctx, "fail", "failed")} after merging into #{ctx.target}",
        sets_link(reasons, ctx)
      )
    ]

  defp rule_phrases("merge_result_ungraded", _reasons, ctx),
    do: [
      phrase(
        "Nobody #{t(ctx, "has", "had")} tested the merge into #{ctx.target}",
        ctx.evidence? && "#verify-runs-section"
      )
    ]

  defp rule_phrases("scenario_set_approval", [reason | _], ctx),
    do: [
      phrase(
        "The planned QA scenarios #{t(ctx, "need", "needed")} approval",
        approval_link(reason, ctx)
      )
    ]

  defp rule_phrases("scenario_set_missing", _reasons, ctx),
    do: [phrase("There #{t(ctx, "are", "were")} no QA scenarios")]

  defp rule_phrases("diff_set_revision", _reasons, ctx),
    do: [
      phrase(
        "The new QA scenarios #{t(ctx, "are", "were")} for an older commit",
        set_link("diff", ctx)
      )
    ]

  defp rule_phrases("git_facts_missing", _reasons, ctx),
    do: [phrase("The commit details #{t(ctx, "are", "were")} missing")]

  defp rule_phrases("claims_missing", _reasons, ctx),
    do: [phrase("The change description #{t(ctx, "is", "was")} missing")]

  defp rule_phrases("feature_index_missing", _reasons, ctx),
    do: [phrase("The feature list #{t(ctx, "is", "was")} missing")]

  defp rule_phrases("code_review_missing", _reasons, ctx),
    do: [phrase("A code review #{t(ctx, "is", "was")} missing", "#code-reviews-panel")]

  defp rule_phrases("code_review_failed", reasons, _ctx),
    do:
      for(
        [id] <- subjects(reasons),
        do: phrase("The newest review of committed code failed", "#code-review-#{id}")
      )

  defp rule_phrases("parent_not_merged", reasons, ctx),
    do:
      for(
        [number] <- subjects(reasons),
        do:
          phrase(
            if(ctx.merged?, do: "##{number} had not merged", else: "##{number} must merge first"),
            ctx.parent_path.(number)
          )
      )

  defp rule_phrases("parent_closed", reasons, ctx),
    do:
      for(
        [number] <- subjects(reasons),
        do: phrase("##{number} was closed", ctx.parent_path.(number))
      )

  defp rule_phrases("dependency_not_merged", reasons, ctx),
    do:
      for(
        [id] <- subjects(reasons),
        do: phrase(if(ctx.merged?, do: "#{id} had not merged", else: "#{id} must merge first"))
      )

  defp rule_phrases(_rule, reasons, _ctx),
    do: reasons |> Enum.map(&phrase(&1["message"])) |> Enum.uniq()

  @doc """
  One plain sentence about `reason`: `%{text: String.t(), link: nil |
  %{label: String.t(), href: String.t()}}`.
  """
  @spec sentence(map(), map()) :: sentence()
  def sentence(%{"rule" => rule, "subject" => subject} = reason, ctx),
    do: text(rule, subject || [], reason, ctx)

  defp text("required_workflow_missing", [name], _reason, ctx),
    do:
      line(
        "The #{name} workflow #{t(ctx, "has", "had")} not finished a run on #{commit(ctx)}.",
        "Workflow runs",
        workflow(name, ctx)
      )

  defp text("required_workflow_failed", [name], _reason, ctx),
    do:
      line(
        "The #{name} workflow failed on #{commit(ctx)}.",
        "Workflow runs",
        workflow(name, ctx)
      )

  defp text("merge_result_workflow_missing", [name], _reason, ctx),
    do:
      line(
        "The #{name} workflow #{t(ctx, "has", "had")} not finished a run on #{resolved_commit(ctx)}." <>
          missing_workflow_next_step(name, ctx)
      )

  defp text("merge_result_workflow_failed", [name], _reason, ctx),
    do:
      line(
        "The #{name} workflow failed on #{resolved_commit(ctx)}." <>
          failed_workflow_next_step(name, ctx)
      )

  defp text("merge_conflict_resolved", [scope, _key | paths], reason, ctx) do
    where =
      case scope do
        "feature:" <> id -> "in the feature #{id}, which a counted verification run drove"
        glob -> "matching #{glob}"
      end

    next =
      cond do
        ctx.merged? ->
          ""

        reason["outcome"] == "blocked" ->
          " The policy blocks a resolution there: merge #{ctx.target} into the branch " <>
            "and push, so the conflict is resolved at a new head."

        true ->
          " A person must approve the resolution before it merges."
      end

    line(
      "Resolving the merge conflict #{t(ctx, "changes", "changed")} files #{where}: " <>
        "#{Enum.join(paths, ", ")}." <> next
    )
  end

  defp text("scenario_results_missing", [source], _reason, ctx),
    do:
      line(
        "Nobody #{t(ctx, "has", "had")} run the #{long_set(source)} against #{commit(ctx)}.",
        "QA scenarios",
        set_link(source, ctx)
      )

  defp text("must_failed", [source, id], reason, ctx),
    do:
      line(
        "#{scenario("Required", source, id, ctx)} #{result(reason)}.",
        "QA scenarios",
        scenario_link(source, id, ctx)
      )

  defp text("merge_result_failed", [source, id], _reason, ctx),
    do:
      line(
        "#{scenario("Required", source, id, ctx)} #{t(ctx, "fails", "failed")} " <>
          "when this change #{t(ctx, "is", "was")} merged into #{ctx.target}.",
        "QA scenarios",
        scenario_link(source, id, ctx)
      )

  defp text("merge_result_ungraded", _subject, _reason, ctx),
    do:
      line(
        "Nobody #{t(ctx, "has", "had")} run the QA scenarios on this change merged into #{ctx.target}.",
        "Verify runs",
        ctx.evidence? && "#verify-runs-section"
      )

  defp text("scenario_set_approval", _subject, reason, ctx),
    do:
      line(
        "Nobody #{t(ctx, "has", "had")} approved the latest version of the planned QA scenarios.",
        if(ctx.merged?, do: "QA scenarios", else: "Approve them"),
        approval_link(reason, ctx)
      )

  defp text("scenario_set_missing", _subject, _reason, ctx),
    do:
      line(
        "This change request #{t(ctx, "has", "had")} no QA scenarios, " <>
          "neither planned ones nor ones written with the change."
      )

  defp text("diff_set_revision", [revision], _reason, ctx),
    do:
      line(
        "The QA scenarios written with this change #{t(ctx, "are", "were")} for commit " <>
          "#{short(revision)}, not #{commit(ctx)}.",
        "QA scenarios",
        set_link("diff", ctx)
      )

  defp text("git_facts_missing", [], _reason, ctx),
    do: line("Nobody #{t(ctx, "has", "had")} uploaded the details of any commit yet.")

  defp text("git_facts_missing", _subject, _reason, ctx),
    do:
      line(
        "Nobody #{t(ctx, "has", "had")} uploaded the details of #{commit(ctx)} and of #{ctx.target}."
      )

  defp text("claims_missing", _subject, _reason, ctx),
    do: line("Nobody #{t(ctx, "has", "had")} uploaded the change description for #{commit(ctx)}.")

  defp text("feature_index_missing", _subject, _reason, ctx),
    do:
      line(
        "This project #{t(ctx, "has", "had")} not synced its feature list, so nobody " <>
          "#{t(ctx, "can", "could")} tell which features the change #{t(ctx, "touches", "touched")}."
      )

  defp text("code_review_missing", _subject, _reason, ctx),
    do:
      line(
        "The policy #{t(ctx, "asks", "asked")} for a code review, and nobody " <>
          "#{t(ctx, "has", "had")} posted one that meets it." <>
          t(ctx, " Review the newest commit and post the review.", ""),
        "Code reviews",
        "#code-reviews-panel"
      )

  defp text("code_review_failed", [id], _reason, ctx),
    do:
      line(
        "The newest review of committed code said not to merge this change as it " <>
          "#{t(ctx, "is", "was")}." <>
          t(ctx, " Fix what it found and post a new review.", ""),
        "Code review",
        "#code-review-#{id}"
      )

  defp text("code_review_needs_person", _subject, _reason, ctx),
    do:
      line(
        "A person #{t(ctx, "must", "had to")} decide whether this change " <>
          "#{t(ctx, "goes", "went")} on without a passing code review.",
        "Code reviews",
        "#code-reviews-panel"
      )

  defp text("parent_not_merged", [number], _reason, ctx),
    do:
      line(
        if(ctx.merged?,
          do: "This change request built on ##{number}, which was not merged yet.",
          else:
            "This change request builds on ##{number}, which is not merged yet. Merge ##{number} first."
        ),
        "##{number}",
        ctx.parent_path.(number)
      )

  defp text("parent_closed", [number], _reason, ctx),
    do:
      line(
        if(ctx.merged?,
          do: "This change request built on ##{number}, which was closed.",
          else:
            "This change request builds on ##{number}, which was closed. " <>
              "Reopen and merge ##{number}, or move this change off it."
        ),
        "##{number}",
        ctx.parent_path.(number)
      )

  defp text("dependency_not_merged", [id], _reason, ctx),
    do:
      line(
        if(ctx.merged?,
          do: "This change needed #{id}, which was not merged yet.",
          else:
            "This change needs #{id}, which is not merged yet. Merge the change request for #{id} first."
        )
      )

  defp text("unmapped_area", [path], _reason, ctx),
    do: line("#{path} #{t(ctx, "is", "was")} not part of any feature.")

  defp text("undriven_feature", [id], _reason, _ctx),
    do: line("No QA run tested the changed feature #{id}.")

  defp text("path_match", [glob | paths], _reason, _ctx),
    do: line("Files matching #{glob} changed: #{Enum.join(paths, ", ")}.")

  defp text("spec_gap", parts, _reason, ctx),
    do:
      line(
        "No QA scenario #{t(ctx, "checks", "checked")} the spec scenario #{Enum.join(parts, " › ")}, " <>
          "and the change description #{t(ctx, "does", "did")} not prove it."
      )

  defp text("one_way_door", _subject, _reason, ctx),
    do: line("The change description says this change #{t(ctx, "is", "was")} hard to undo.")

  defp text("open_items", subject, _reason, ctx),
    do:
      line(
        "The change description #{t(ctx, "leaves", "left")} " <>
          "#{plural(length(subject), "risk or question", "risks or questions")} open."
      )

  defp text("should_failed", [source, id], _reason, ctx),
    do:
      line(
        "#{scenario("Optional", source, id, ctx)} failed.",
        "QA scenarios",
        scenario_link(source, id, ctx)
      )

  defp text("should_not_run", [source, id], _reason, ctx),
    do:
      line(
        "#{scenario("Optional", source, id, ctx)} was skipped.",
        "QA scenarios",
        scenario_link(source, id, ctx)
      )

  defp text("proof_below_minimum", facts, _reason, ctx),
    do:
      line(
        "#{plural(length(facts), "claim", "claims")} in the change description " <>
          "#{t(ctx, if(length(facts) == 1, do: "has", else: "have"), "had")} less proof " <>
          "than the policy #{t(ctx, "asks", "asked")} for."
      )

  defp text("diff_only_set", _subject, _reason, ctx),
    do:
      line(
        "Only QA scenarios written with the change #{t(ctx, "test", "tested")} it.",
        "QA scenarios",
        set_link("diff", ctx)
      )

  defp text("diff_set_weakened", [source, id], _reason, ctx),
    do:
      line(
        "Required scenario #{id} of the QA scenarios written with the change was made weaker.",
        "QA scenarios",
        scenario_link(source, id, ctx)
      )

  defp text(rule, [], %{"message" => message}, ctx)
       when rule in ~w(max_changed_files max_changed_lines) do
    case Regex.run(~r/(\d+) (files|lines), more than (\d+)/, message) do
      [_, count, noun, limit] ->
        line(
          "The change #{t(ctx, "touches", "touched")} #{count} #{noun}, more than the limit of #{limit}."
        )

      nil ->
        line(message)
    end
  end

  defp text(_rule, _subject, %{"message" => message}, _ctx), do: line(message)

  defp phrase(text, href \\ nil), do: %{text: text, href: href || nil}

  defp line(text, label \\ nil, href \\ nil),
    do: %{text: text, link: if(href, do: %{label: label, href: href})}

  defp subjects(reasons), do: Enum.map(reasons, & &1["subject"])

  defp t(%{merged?: true}, _present, past), do: past
  defp t(_ctx, present, _past), do: present

  defp commit(%{head: nil} = ctx), do: t(ctx, "the latest commit", "the merged commit")

  defp commit(ctx),
    do: "#{t(ctx, "the latest commit", "the merged commit")}, #{short(ctx.head)}"

  defp resolved_commit(%{resolution_commit: commit}) when is_binary(commit),
    do: "the resolved merge commit, #{short(commit)}"

  defp resolved_commit(_ctx), do: "the resolved merge commit"

  defp missing_workflow_next_step(_name, %{merged?: true}), do: ""

  defp missing_workflow_next_step(_name, %{leased?: false}),
    do:
      " Acquire the merge lease again to merge afresh; " <>
        "the resolution is dropped and must be reported again."

  defp missing_workflow_next_step(name, _ctx), do: " Run #{name} on that commit, then merge."

  defp failed_workflow_next_step(_name, %{merged?: true}), do: ""

  defp failed_workflow_next_step(_name, %{leased?: false}),
    do:
      " Acquire the merge lease again, fix the resolution in a new merge commit " <>
        "and report it again."

  defp failed_workflow_next_step(name, _ctx),
    do:
      " Fix the resolution in a new merge commit, run #{name} on it and report the resolution again."

  defp short(sha), do: String.slice(sha, 0, 7)

  defp result(%{"message" => message}),
    do: if(String.ends_with?(message, "not_run"), do: "was skipped", else: "failed")

  defp short_set("intent"), do: "planned QA scenarios"
  defp short_set(_diff), do: "new QA scenarios"

  defp long_set("intent"), do: "planned QA scenarios"
  defp long_set(_diff), do: "QA scenarios written with the change"

  defp scenario(kind, source, id, ctx) do
    name = ctx.names[source][id]
    set = if source == "diff", do: " of the QA scenarios written with the change", else: ""
    "#{kind} scenario #{id}#{set}" <> if(name, do: ", \"#{name}\",", else: "")
  end

  defp plural(1, one, _many), do: "1 #{one}"
  defp plural(n, _one, many), do: "#{n} #{many}"

  defp workflow(name, ctx), do: ctx.evidence? && "#workflow-run-#{name}"

  defp set_link(source, ctx), do: ctx.names[source] && "#qa-set-#{source}"

  defp scenario_link(source, id, ctx),
    do: if(ctx.names[source][id], do: "#scenario-#{source}-#{id}", else: set_link(source, ctx))

  defp sets_link(reasons, ctx) do
    case reasons |> Enum.map(&hd(&1["subject"])) |> Enum.uniq() do
      [source] -> set_link(source, ctx)
      _both -> ctx.evidence? && "#qa-panel"
    end
  end

  defp approval_link(%{"subject" => [digest]}, ctx) do
    id = Items.id("scenario_set_approval", [digest])

    if MapSet.member?(ctx.item_ids, id),
      do: "#item-" <> String.replace(id, ":", "-"),
      else: set_link("intent", ctx)
  end

  defp approval_link(_reason, ctx), do: set_link("intent", ctx)
end
