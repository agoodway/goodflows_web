defmodule GoodFlows.StoredChanges.FollowTest do
  # The verdict rule classes and the state a change's change requests
  # imply (drive-change-state-from-change-requests).
  use ExUnit.Case, async: true

  alias GoodFlows.Review.Items
  alias GoodFlows.StoredChanges.Follow

  @rules_source Path.expand("../../../lib/good_flows/change_requests/rules.ex", __DIR__)

  # Every rule name the verdict function can put in a reason: the first
  # argument of each `reason(...)` call in its source.
  defp produced_rules do
    ~r/reason\(\s*"([a-z_]+)"/
    |> Regex.scan(File.read!(@rules_source), capture: :all_but_first)
    |> List.flatten()
    |> Enum.uniq()
    |> Enum.sort()
  end

  test "every rule the verdict can produce is an agent's or a person's, never both" do
    produced = produced_rules()
    assert length(produced) > 25

    unclassed = produced -- (Follow.agent_rules() ++ Follow.person_rules())
    assert unclassed == [], "verdict rules with no class: #{inspect(unclassed)}"
    assert MapSet.disjoint?(MapSet.new(Follow.agent_rules()), MapSet.new(Follow.person_rules()))

    assert Enum.sort(Follow.agent_rules()) ==
             ~w(claims_missing code_review_failed code_review_missing feature_index_missing
                git_facts_missing
                merge_result_workflow_failed merge_result_workflow_missing
                merge_result_workflow_unqualified must_failed required_workflow_failed
                required_workflow_missing required_workflow_unqualified scenario_results_missing
                scenario_set_missing should_failed should_not_run unmapped_area)

    assert Enum.sort(Follow.person_rules()) ==
             ~w(code_review_needs_person dependency_not_merged diff_only_set diff_set_revision diff_set_weakened
                max_changed_files max_changed_lines merge_conflict_resolved merge_result_failed
                merge_result_ungraded one_way_door open_items parent_closed parent_not_merged
                path_match proof_below_minimum scenario_set_approval spec_gap undriven_feature)
  end

  defp reason(rule, outcome, subject \\ []),
    do: %{"rule" => rule, "outcome" => outcome, "subject" => subject, "message" => "m"}

  defp cr(state, verdict_state, reasons \\ [], opts \\ []) do
    verdict =
      verdict_state &&
        %{
          state: verdict_state,
          reasons: reasons,
          review: %{"requested_changes" => Keyword.get(opts, :requested, 0)}
        }

    %{state: state, verdict: verdict, answers: Keyword.get(opts, :answers, %{})}
  end

  defp person, do: reason("open_items", "needs_review")
  defp agent, do: reason("claims_missing", "pending", ["head"])
  defp should, do: reason("should_failed", "needs_review", ["intent", "2"])

  describe "one change request" do
    test "a draft needs an agent whatever its verdict" do
      for verdict <- [nil, "pending", "needs_review", "mergeable"],
          do: assert(Follow.implied_state([cr("draft", verdict, [person()])]) == "in_progress")
    end

    test "an open one with no verdict or a pending verdict needs an agent" do
      assert Follow.implied_state([cr("open", nil)]) == "in_progress"
      assert Follow.implied_state([cr("open", "pending", [agent()])]) == "in_progress"
    end

    test "only a person's reasons, or a mergeable verdict, mean In review" do
      assert Follow.implied_state([cr("open", "needs_review", [person()])]) == "in_review"
      assert Follow.implied_state([cr("open", "mergeable", [should(), person()])]) == "in_review"
    end

    test "mixed agent and person reasons mean In progress" do
      reasons = [reason("must_failed", "blocked", ["intent", "1"]), person()]
      assert Follow.implied_state([cr("open", "blocked", reasons)]) == "in_progress"
    end

    test "an agent rule a person cleared no longer needs an agent" do
      [item] = Items.build([should()], nil, nil)
      open = fn answers -> cr("open", "needs_review", [should()], answers: answers) end

      assert Follow.implied_state([open.(%{})]) == "in_progress"
      assert Follow.implied_state([open.(%{item.id => "approve"})]) == "in_review"
      assert Follow.implied_state([open.(%{"other" => "approve"})]) == "in_progress"
    end

    test "a request_change or reject answer needs an agent" do
      blocked = cr("open", "blocked", [person()], requested: 1)
      assert Follow.implied_state([blocked]) == "in_progress"
    end

    test "merged means Done whatever its verdict; all closed means Ready for agent" do
      assert Follow.implied_state([cr("merged", "needs_review", [person()])]) == "done"
      assert Follow.implied_state([cr("closed", "mergeable")]) == "ready_for_agent"
    end
  end

  test "several change requests: merged, then agent work, then open, then all closed" do
    review = cr("open", "needs_review", [person()])
    building = cr("draft", "pending", [agent()])
    closed = cr("closed", "mergeable")

    assert Follow.implied_state([review, building, cr("merged", "mergeable")]) == "done"
    assert Follow.implied_state([review, building, closed]) == "in_progress"
    assert Follow.implied_state([closed, review]) == "in_review"
    assert Follow.implied_state([closed, closed]) == "ready_for_agent"
  end

  test "an unclassed rule is not given a class at runtime" do
    assert_raise KeyError, fn ->
      Follow.implied_state([
        cr("open", "needs_review", [reason("brand_new_rule", "needs_review")])
      ])
    end
  end
end
