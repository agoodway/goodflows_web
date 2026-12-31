defmodule GoodFlows.Review.ItemsTest do
  use ExUnit.Case, async: true

  alias GoodFlows.JsonDocument
  alias GoodFlows.Review.Items

  defp reason(rule, outcome, subject),
    do: %{"rule" => rule, "outcome" => outcome, "subject" => subject, "message" => rule}

  test "each needs_review rule gives the item kind of the table" do
    for {rule, kind} <- [
          {"diff_only_set", "diff_only_set"},
          {"spec_gap", "spec_gap"},
          {"one_way_door", "one_way_door"},
          {"unmapped_area", "unmapped_area"},
          {"undriven_feature", "undriven_feature"},
          {"should_failed", "failed_scenario"},
          {"should_not_run", "not_run"},
          {"proof_below_minimum", "unproven_claim"},
          {"path_match", "sensitive_path"},
          {"max_changed_files", "size"},
          {"max_changed_lines", "size"},
          {"merge_conflict_resolved", "merge_conflict_resolved"},
          {"code_review_needs_person", "code_review"}
        ] do
      assert [%{kind: ^kind, rule: ^rule, answers: ["approve", "request_change"]}] =
               Items.build([reason(rule, "needs_review", ["x"])], nil)
    end
  end

  test "a resolution's reasons are items only when they need review" do
    needs_review = reason("merge_conflict_resolved", "needs_review", ["g/**", "p", "g/a"])

    reasons = [
      needs_review,
      reason("merge_conflict_resolved", "blocked", ["h/**", "p", "h/a"]),
      reason("merge_result_workflow_missing", "pending", ["ci"]),
      reason("merge_result_workflow_failed", "blocked", ["ci"])
    ]

    assert [%{kind: "merge_conflict_resolved", subject: ["g/**", "p", "g/a"]}] =
             Items.build(reasons, nil)

    assert "merge_conflict_resolved" in Items.kinds()
    assert {[%{"rule" => "merge_result_workflow_missing"}], blocked} = Items.context(reasons)

    assert Enum.map(blocked, & &1["rule"]) ==
             ~w(merge_conflict_resolved merge_result_workflow_failed)
  end

  test "risk is risky for the sensitive kinds and a resolution under a policy glob" do
    risky = ~w(sensitive_path one_way_door question code_review)

    for kind <- Items.kinds() -- ["merge_conflict_resolved"] do
      expected = if kind in risky, do: :risky, else: :ordinary
      assert {kind, Items.risk(%{kind: kind, subject: ["x"]})} == {kind, expected}
    end

    for {scope, risk} <- [{"db/**", :risky}, {"feature:checkout", :ordinary}] do
      item = %{kind: "merge_conflict_resolved", subject: [scope, "p", "db/a"]}
      assert Items.risk(item) == risk
    end
  end

  test "diff_set_weakened is one item per weakened Must, answered approve or reject" do
    reasons = [
      reason("diff_set_weakened", "needs_review", ["diff", "S3"]),
      reason("diff_set_weakened", "needs_review", ["diff", "S5"])
    ]

    assert [
             %{
               kind: "diff_set_weakened",
               subject: ["diff", "S3"],
               answers: ["approve", "reject"]
             },
             %{kind: "diff_set_weakened", subject: ["diff", "S5"], answers: ["approve", "reject"]}
           ] = Items.build(reasons, nil)

    assert "diff_set_weakened" in Items.kinds()
  end

  test "scenario_set_approval is an item only with a digest; other context is never one" do
    with_digest = reason("scenario_set_approval", "pending", ["5e1c"])
    without = reason("scenario_set_approval", "pending", [])
    missing = reason("required_workflow_missing", "pending", ["ci"])
    must = reason("must_failed", "blocked", ["intent", "S3"])
    door = reason("one_way_door", "blocked", [])

    assert [%{kind: "scenario_set_approval", answers: ["approve", "reject"], subject: ["5e1c"]}] =
             Items.build([with_digest, without, missing, must, door], nil)

    assert {[^without, ^missing], [^must, ^door]} =
             Items.context([with_digest, without, missing, must, door])
  end

  test "open_items splits into questions and open risks with indexed subjects" do
    claims = %{
      "questions" => [%{"id" => "q1"}, %{"id" => "q2"}],
      "left_open" => [%{"risk" => "slow"}, %{"risk" => "slow"}]
    }

    items =
      Items.build([reason("open_items", "needs_review", ["q1", "q2", "slow", "slow"])], claims)

    assert Enum.map(items, &{&1.kind, &1.subject}) == [
             {"question", ["q1"]},
             {"question", ["q2"]},
             {"open_item", ["0", "slow"]},
             {"open_item", ["1", "slow"]}
           ]

    assert hd(items).answers == ["choose", "request_change"]
    [_, _, a, b] = items
    assert a.id != b.id
  end

  test "ids are the rule and the subject's canonical JSON digest, the same at every head" do
    subject = ["app/priv/**", "app/priv/a.exs"]
    hex = Base.encode16(JsonDocument.digest(subject), case: :lower)
    assert Items.id("path_match", subject) == "path_match:" <> hex

    [at_a] = Items.build([reason("path_match", "needs_review", subject)], nil)
    [at_b] = Items.build([reason("path_match", "needs_review", subject)], %{"questions" => []})
    assert at_a.id == at_b.id
  end

  test "sensitive_path ids key each matched file on its blob, which no path can equal" do
    blob = String.duplicate("d4", 20)
    glob = "app/priv/**"
    reason = reason("path_match", "needs_review", [glob, blob, "app/priv/b.exs"])
    with_blob = %{"path" => "app/priv/b.exs", "blob" => blob}

    [as_paths] = Items.build([reason], nil, [%{"path" => blob}, %{"path" => "app/priv/b.exs"}])
    assert as_paths.id == Items.id("path_match", [glob, "app/priv/b.exs", blob])

    [as_blob] = Items.build([reason], nil, [%{"path" => blob}, with_blob])
    assert as_blob.id == Items.id("path_match", [glob, %{"blob" => blob}, blob])
    assert as_blob.id != as_paths.id
    assert as_blob.subject == [glob, blob, "app/priv/b.exs"]

    renamed = %{"path" => "app/priv/c.exs", "old_path" => "app/priv/b.exs", "blob" => blob}
    moved = reason("path_match", "needs_review", [glob, "app/priv/b.exs", "app/priv/c.exs"])
    [one_key] = Items.build([moved], nil, [renamed])
    assert one_key.id == Items.id("path_match", [glob, %{"blob" => blob}])
  end

  test "resolve clears needs_review only when every item is approved or chosen" do
    items =
      Items.build(
        [
          reason("one_way_door", "needs_review", []),
          reason("max_changed_files", "needs_review", [])
        ],
        nil
      )

    [door, size] = Enum.map(items, & &1.id)

    assert Items.resolve("needs_review", items, %{door => "approve", size => "approve"}) ==
             {"mergeable", %{"items" => 2, "cleared" => 2, "requested_changes" => 0}}

    assert Items.resolve("needs_review", items, %{door => "approve"}) ==
             {"needs_review", %{"items" => 2, "cleared" => 1, "requested_changes" => 0}}

    assert Items.resolve("needs_review", items, %{door => "approve", size => "request_change"}) ==
             {"blocked", %{"items" => 2, "cleared" => 1, "requested_changes" => 1}}

    assert Items.resolve("needs_review", items, %{door => "reject", size => "request_change"}) ==
             {"blocked", %{"items" => 2, "cleared" => 0, "requested_changes" => 2}}

    assert {"pending", %{"requested_changes" => 1}} =
             Items.resolve("pending", items, %{door => "request_change"})

    assert {"blocked", _review} =
             Items.resolve("blocked", items, %{door => "approve", size => "approve"})

    assert {"pending", _review} =
             Items.resolve("pending", items, %{door => "approve", size => "approve"})
  end

  test "resolve does not count a rejected scenario_set_approval as a requested change" do
    items =
      Items.build(
        [
          reason("scenario_set_approval", "pending", ["5e1c"]),
          reason("one_way_door", "needs_review", [])
        ],
        nil
      )

    [approval, door] = Enum.map(items, & &1.id)

    assert Items.resolve("pending", items, %{approval => "reject"}) ==
             {"pending", %{"items" => 2, "cleared" => 0, "requested_changes" => 0}}

    assert Items.resolve("needs_review", items, %{approval => "reject", door => "request_change"}) ==
             {"blocked", %{"items" => 2, "cleared" => 0, "requested_changes" => 1}}
  end
end
