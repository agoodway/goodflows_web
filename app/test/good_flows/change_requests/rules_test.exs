defmodule GoodFlows.ChangeRequests.RulesTest do
  use ExUnit.Case, async: true

  import GoodFlows.ChangeRequestFixtures

  alias GoodFlows.ChangeRequests.Rules
  alias GoodFlows.ReviewPolicies

  @head sha(1)

  defp policy(sections \\ %{}, version \\ 1),
    do:
      ReviewPolicies.compile(
        version,
        Map.merge(%{"format" => "review-policy/1", "paths" => []}, sections)
      )

  defp inputs(opts) do
    files = Keyword.get(opts, :files, [file("lib/a.ex")])
    claims = Keyword.get(opts, :claims, front_matter(@head))

    %{
      head: Keyword.get(opts, :head, @head),
      git_facts:
        Keyword.get(opts, :git_facts, %{document: git_facts(@head, files: files), digest: <<1>>}),
      claims: claims && %{front_matter: claims, digest: <<2>>},
      workflows: Keyword.get(opts, :workflows, %{}),
      policy: Keyword.get(opts, :policy, policy()),
      code_reviews: Keyword.get(opts, :code_reviews)
    }
  end

  defp evaluate(opts), do: Rules.evaluate(inputs(opts))
  defp rules(verdict), do: Enum.map(verdict.reasons, & &1["rule"])

  defp claims_with(overrides), do: front_matter(@head, overrides)

  test "nothing fired is mergeable with the head and policy version" do
    assert %{state: "mergeable", reasons: [], head: @head, policy_version: 4} =
             evaluate(policy: policy(%{}, 4))
  end

  test "no head: one git_facts_missing with an empty subject and a null head" do
    verdict =
      evaluate(
        head: nil,
        git_facts: nil,
        claims: nil,
        policy: policy(%{"evidence" => %{"required_workflows" => ["ci"]}})
      )

    assert %{
             state: "pending",
             head: nil,
             reasons: [%{"rule" => "git_facts_missing", "subject" => []}]
           } =
             verdict
  end

  test "facts only for another target: git_facts_missing names the head, which is kept" do
    verdict = evaluate(git_facts: nil, claims: nil)
    assert %{state: "pending", head: @head} = verdict
    assert [%{"rule" => "git_facts_missing", "subject" => [@head]}] = verdict.reasons
  end

  test "facts without claims: claims_missing and no claims rules" do
    verdict =
      evaluate(
        claims: nil,
        policy: policy(%{"size" => %{"max_changed_files" => 1}}),
        files: [file("a"), file("b")]
      )

    assert verdict.state == "pending"
    assert rules(verdict) == ["claims_missing", "max_changed_files"]
    assert hd(verdict.reasons)["subject"] == [@head]
  end

  test "pending outranks blocked, which outranks needs_review; reasons are sorted" do
    verdict =
      evaluate(
        claims: claims_with(%{"door" => "one_way"}),
        workflows: %{"ci" => assessment("failed", "r1"), "e2e" => nil},
        policy: policy(%{"evidence" => %{"required_workflows" => ["e2e", "ci"]}})
      )

    assert verdict.state == "pending"

    assert rules(verdict) == [
             "required_workflow_missing",
             "required_workflow_failed",
             "one_way_door"
           ]

    assert Enum.map(verdict.reasons, & &1["subject"]) == [["e2e"], ["ci"], []]

    blocked =
      evaluate(
        claims: claims_with(%{"door" => "one_way"}),
        workflows: %{"ci" => assessment("failed", "r1")},
        policy: policy(%{"evidence" => %{"required_workflows" => ["ci"]}})
      )

    assert blocked.state == "blocked"
    assert "one_way_door" in rules(blocked)
  end

  test "required workflows: qualified, unqualified, missing and none required" do
    required = policy(%{"evidence" => %{"required_workflows" => ["ci"]}})

    assert evaluate(policy: required, workflows: %{"ci" => assessment("qualified", "r")}).reasons ==
             []

    assert [%{"rule" => "required_workflow_missing"}] =
             evaluate(policy: required, workflows: %{"ci" => assessment("missing", nil)}).reasons

    assert [
             %{
               "rule" => "required_workflow_unqualified",
               "outcome" => "pending",
               "subject" => ["ci", "floor_not_covered"]
             }
           ] =
             evaluate(
               policy: required,
               workflows: %{"ci" => assessment("unqualified", "r", "floor_not_covered")}
             ).reasons

    assert [%{"rule" => "required_workflow_missing", "subject" => ["ci"]}] =
             evaluate(policy: required, workflows: %{"ci" => nil}).reasons

    assert evaluate(workflows: %{}).reasons == []
  end

  test "one_way_door follows the setting" do
    one_way = claims_with(%{"door" => "one_way"})

    for {setting, expected} <- [
          {"needs_review", "needs_review"},
          {"blocked", "blocked"},
          {"ignore", nil}
        ] do
      verdict =
        evaluate(claims: one_way, policy: policy(%{"claims" => %{"one_way_door" => setting}}))

      assert Enum.map(verdict.reasons, & &1["outcome"]) == List.wrap(expected), setting
    end

    assert evaluate(claims: claims_with(%{"door" => "two_way"})).reasons == []
  end

  test "proof_below_minimum lists the facts below the minimum" do
    entry = %{"fact" => "Cache keys are per project", "location" => "l", "proof" => "pointed"}

    claims =
      claims_with(%{
        "safe_because" => [entry, %{entry | "fact" => "Walked", "proof" => "walked"}]
      })

    assert [
             %{
               "rule" => "proof_below_minimum",
               "outcome" => "needs_review",
               "subject" => ["Cache keys are per project", "Walked"]
             }
           ] =
             evaluate(claims: claims).reasons

    assert [%{"subject" => ["Cache keys are per project"]}] =
             evaluate(
               claims: claims,
               policy: policy(%{"claims" => %{"min_proof_level" => "walked"}})
             ).reasons

    assert evaluate(
             claims: claims,
             policy: policy(%{"claims" => %{"min_proof_level" => "stated"}})
           ).reasons == []
  end

  test "proof_below_minimum says how many claims are below the minimum, singular or plural" do
    entry = %{"fact" => "Cache keys are per project", "location" => "l", "proof" => "pointed"}
    claims = claims_with(%{"safe_because" => [entry, %{entry | "fact" => "Walked"}]})

    assert [%{"message" => two}] = evaluate(claims: claims).reasons

    assert two ==
             "2 claims about why the change is safe have less proof than the policy's minimum, ran"

    assert [%{"message" => one}] =
             evaluate(claims: claims_with(%{"safe_because" => [entry]})).reasons

    assert one ==
             "1 claim about why the change is safe has less proof than the policy's minimum, ran"

    refute one =~ "safe-because"
  end

  test "open_items lists risks and question ids and follows the setting" do
    question = %{"id" => "q1", "text" => "t", "options" => ["a"], "recommendation" => "a"}
    risk = %{"risk" => "Slow query", "location" => "l", "affected" => "a"}
    claims = claims_with(%{"questions" => [question], "left_open" => [risk]})

    assert [
             %{
               "rule" => "open_items",
               "outcome" => "needs_review",
               "subject" => ["Slow query", "q1"]
             }
           ] =
             evaluate(claims: claims).reasons

    assert [%{"outcome" => "blocked"}] =
             evaluate(claims: claims, policy: policy(%{"claims" => %{"open_items" => "blocked"}})).reasons

    assert evaluate(claims: claims, policy: policy(%{"claims" => %{"open_items" => "ignore"}})).reasons ==
             []

    assert evaluate(claims: claims_with(%{"questions" => [], "left_open" => []})).reasons == []
  end

  test "path_match: one reason per entry, glob first then sorted paths, ignore adds none" do
    paths = [
      %{"glob" => "app/priv/**", "outcome" => "needs_review"},
      %{"glob" => "app/priv/repo/**", "outcome" => "needs_review"},
      %{"glob" => "docs/**", "outcome" => "ignore"},
      %{"glob" => ".github/workflows/*", "outcome" => "blocked"}
    ]

    files = [file("app/priv/repo/b.exs"), file("app/priv/repo/a.exs"), file("docs/x.md")]
    verdict = evaluate(files: files, policy: policy(%{"paths" => paths}))

    assert Enum.map(verdict.reasons, & &1["subject"]) == [
             ["app/priv/**", "app/priv/repo/a.exs", "app/priv/repo/b.exs"],
             ["app/priv/repo/**", "app/priv/repo/a.exs", "app/priv/repo/b.exs"]
           ]

    assert hd(verdict.reasons)["message"] =~ "app/priv/**"

    blocked =
      evaluate(files: [file(".github/workflows/ci.yml")], policy: policy(%{"paths" => paths}))

    assert blocked.state == "blocked"
  end

  test "path_match sees a rename out of a sensitive directory" do
    paths = [%{"glob" => "app/priv/repo/migrations/**", "outcome" => "needs_review"}]

    renamed =
      file("app/priv/a.exs", status: "renamed", old_path: "app/priv/repo/migrations/a.exs")

    assert [
             %{
               "rule" => "path_match",
               "subject" => ["app/priv/repo/migrations/**", "app/priv/repo/migrations/a.exs"]
             }
           ] =
             evaluate(files: [renamed], policy: policy(%{"paths" => paths})).reasons
  end

  test "path_match: root goodflows.toml needs review by default, after the policy's own paths" do
    toml = ["goodflows.toml", "goodflows.toml"]

    assert %{state: "needs_review", reasons: [%{"subject" => ^toml, "outcome" => "needs_review"}]} =
             evaluate(files: [file("goodflows.toml")])

    assert evaluate(files: [file("app/goodflows.toml"), file("goodflows.toml.bak")]).reasons == []

    for renamed <- [
          file("config/ci.toml", status: "renamed", old_path: "goodflows.toml"),
          file("goodflows.toml", status: "renamed", old_path: "config/ci.toml")
        ] do
      assert [%{"rule" => "path_match", "subject" => ^toml}] =
               evaluate(files: [renamed]).reasons
    end

    # Unrelated entries, an `ignore` included, add to the built-in rule.
    paths = [
      %{"glob" => "app/priv/**", "outcome" => "blocked"},
      %{"glob" => "*.toml", "outcome" => "ignore"}
    ]

    verdict =
      evaluate(
        files: [file("goodflows.toml"), file("app/priv/a.exs")],
        policy: policy(%{"paths" => paths})
      )

    assert Enum.map(verdict.reasons, &{&1["subject"], &1["outcome"]}) == [
             {["app/priv/**", "app/priv/a.exs"], "blocked"},
             {toml, "needs_review"}
           ]
  end

  test "path_match: a policy entry for exactly goodflows.toml replaces the built-in rule" do
    replace = &policy(%{"paths" => [%{"glob" => "goodflows.toml", "outcome" => &1}]})

    assert %{state: "mergeable", reasons: []} =
             evaluate(files: [file("goodflows.toml")], policy: replace.("ignore"))

    assert %{state: "blocked", reasons: [%{"outcome" => "blocked"}]} =
             evaluate(files: [file("goodflows.toml")], policy: replace.("blocked"))
  end

  test "size limits fire only above the limit" do
    size = policy(%{"size" => %{"max_changed_files" => 2, "max_changed_lines" => 1500}})

    assert evaluate(
             files: [file("a", additions: 1000, deletions: 500), file("b", additions: 0)],
             policy: size
           ).reasons == []

    over =
      evaluate(
        files: [file("a", additions: 1000, deletions: 501), file("b"), file("c")],
        policy: size
      )

    assert rules(over) == ["max_changed_files", "max_changed_lines"]
    assert Enum.all?(over.reasons, &(&1["subject"] == [] and &1["outcome"] == "needs_review"))
  end

  test "the same inputs give the same verdict, and rule plus subject is unique" do
    opts = [
      claims: claims_with(%{"door" => "one_way"}),
      files: [file("app/priv/repo/a.exs")],
      policy:
        policy(%{
          "paths" => [
            %{"glob" => "app/**", "outcome" => "needs_review"},
            %{"glob" => "app/priv/**", "outcome" => "blocked"}
          ]
        })
    ]

    first = evaluate(opts)
    assert first == evaluate(opts)
    keys = Enum.map(first.reasons, &{&1["rule"], &1["subject"]})
    assert keys == Enum.uniq(keys)
    assert first.inputs["git_facts"] == "01"
    assert first.inputs["claims"] == "02"
  end

  test "a Must without a result in the merge-result run is merge_result_failed as not_run" do
    set = %{
      version: 1,
      digest: "d1",
      approved: true,
      graded: true,
      revision: nil,
      scenarios: [%{id: "S1", priority: "must"}, %{id: "S2", priority: "must"}],
      coverage: []
    }

    run = fn run_id, results ->
      %{
        id: Ecto.UUID.generate(),
        run_id: run_id,
        source: "intent",
        digest: "d1",
        finished_at: ~U[2026-11-20 10:00:00Z],
        results: results,
        features: []
      }
    end

    verdict =
      Rules.evaluate(
        Map.merge(inputs([]), %{
          grading: %{
            linked?: true,
            intent: set,
            diff: nil,
            runs: [run.("head", %{"S1" => "passed", "S2" => "passed"})],
            index: nil
          },
          merge_result: %{base: sha(9), runs: [run.("mr", %{"S2" => "passed"})]}
        })
      )

    assert [%{"subject" => ["intent", "S1"], "outcome" => "blocked", "message" => message}] =
             Enum.filter(verdict.reasons, &(&1["rule"] == "merge_result_failed"))

    assert message == "Must scenario S1 of the intent set is not_run on the merge result"
  end

  test "inactive settings do not change the verdict" do
    opts = [claims: claims_with(%{"door" => "one_way"})]
    base = evaluate(opts)

    other =
      evaluate(
        opts ++
          [
            policy:
              policy(%{
                "merge" => %{"lease_ttl" => "1h", "regrade_merge_result" => false}
              })
          ]
      )

    assert {other.state, other.reasons} == {base.state, base.reasons}
  end

  describe "dependency_not_merged" do
    defp with_dependencies(dependencies, opts \\ []),
      do: opts |> inputs() |> Map.put(:dependencies, dependencies) |> Rules.evaluate()

    defp dependency(id, linking),
      do: %{
        change_id: id,
        change_requests: for({n, state} <- linking, do: %{number: n, state: state})
      }

    test "an open linking change request: pending, subject the id, message names it" do
      verdict = with_dependencies([dependency("add-login", [{40, "closed"}, {41, "open"}])])

      assert %{state: "pending", reasons: [reason]} = verdict
      assert %{"rule" => "dependency_not_merged", "subject" => ["add-login"]} = reason
      assert reason["message"] =~ "change request 41 links it"
      refute reason["message"] =~ "40"
      assert reason["message"] =~ "rebase onto a commit where add-login is archived"
    end

    test "several draft or open linking change requests are all named" do
      [reason] =
        with_dependencies([dependency("add-login", [{41, "draft"}, {45, "open"}])]).reasons

      assert reason["message"] =~ "change requests 41, 45 link it"
    end

    test "every linking change request closed" do
      [reason] =
        with_dependencies([dependency("add-login", [{40, "closed"}, {41, "closed"}])]).reasons

      assert reason["subject"] == ["add-login"]

      assert reason["message"] =~
               "Every change request linking change add-login is closed (40, 41)"

      assert reason["message"] =~ "rebase onto a commit where add-login is archived"
    end

    test "no linking change request" do
      [reason] = with_dependencies([dependency("add-login", [])]).reasons
      assert reason["message"] =~ "No change request links change add-login"
      assert reason["message"] =~ "rebase onto a commit where add-login is archived"
    end

    test "one merged linking change request satisfies it, whatever the others" do
      verdict =
        with_dependencies([
          dependency("add-login", [{40, "closed"}, {41, "merged"}, {42, "open"}])
        ])

      assert %{state: "mergeable", reasons: []} = verdict
      assert verdict.inputs["dependencies"] == ["add-login"]
    end

    test "one reason per unmerged id; inputs list every id in stored order" do
      verdict =
        with_dependencies([
          dependency("b-sessions", []),
          dependency("add-login", [{41, "merged"}]),
          dependency("a-tokens", [{43, "open"}])
        ])

      assert Enum.map(verdict.reasons, & &1["subject"]) == [["a-tokens"], ["b-sessions"]]
      assert verdict.inputs["dependencies"] == ["b-sessions", "add-login", "a-tokens"]
    end

    test "fires without Git facts, next to git_facts_missing" do
      verdict =
        with_dependencies([dependency("add-login", [])], git_facts: nil, claims: nil)

      assert rules(verdict) == ["dependency_not_merged", "git_facts_missing"]
    end

    test "no dependencies: nothing fires and inputs record an empty list" do
      verdict = with_dependencies([])
      assert verdict.reasons == []
      assert verdict.inputs["dependencies"] == []
    end
  end

  defp assessment(state, run_id, detail \\ nil),
    do: %{"state" => state, "run_id" => run_id, "detail" => detail, "strict" => detail != nil}

  describe "code reviews" do
    defp reviews(overrides) do
      Map.merge(
        %{
          deciding: %{review_id: "r-2", commit: @head, outcome: "fix_first"},
          newest: "r-9",
          failed: 1,
          stored: 9,
          full?: false
        },
        Map.new(overrides)
      )
    end

    defp judged(settings, code_reviews, opts \\ []) do
      policy = policy(%{"code_review" => settings})
      verdict = evaluate([policy: policy, code_reviews: code_reviews] ++ opts)
      Enum.map(verdict.reasons, &{&1["rule"], &1["outcome"], &1["subject"]})
    end

    @failed [{"code_review_failed", "blocked", ["r-2"]}]
    @person [{"code_review_needs_person", "needs_review", ["r-2"]}]
    @missing [{"code_review_missing", "pending", []}]

    test "failed_outcome decides what a failed review does, required or not" do
      for outcome <- ~w(fix_first dont_ship), required <- [true, false] do
        deciding = %{review_id: "r-2", commit: @head, outcome: outcome}

        for {setting, expected} <- [
              {"blocked", @failed},
              {"needs_review", @person},
              {"ignore", []}
            ] do
          settings = %{"failed_outcome" => setting, "required" => required}
          assert judged(settings, reviews(deciding: deciding)) == expected
        end
      end
    end

    test "max_failed hands a blocked review to a person" do
      settings = %{"failed_outcome" => "blocked", "max_failed" => 2}
      assert judged(settings, reviews(failed: 1)) == @failed
      assert judged(settings, reviews(failed: 2)) == @person
      assert judged(settings, reviews(failed: 3)) == @person
    end

    test "a failed review that does not cover the head is failed, not missing" do
      strict = %{"required" => true, "cover_head" => true}
      deciding = %{review_id: "r-2", commit: sha(7), outcome: "dont_ship"}
      old = reviews(deciding: deciding)

      assert judged(Map.put(strict, "failed_outcome", "blocked"), old) == @failed
      assert judged(Map.put(strict, "failed_outcome", "needs_review"), old) == @person
      assert judged(strict, old) == @missing
      assert judged(%{"cover_head" => true}, old) == []
    end

    test "at the review limit a person decides instead of a review that cannot come" do
      full = reviews(full?: true, stored: 100)
      assert judged(%{"failed_outcome" => "blocked", "max_failed" => 10}, full) == @person

      none = %{full | deciding: nil, failed: 0}

      assert judged(%{"required" => true}, none) ==
               [{"code_review_needs_person", "needs_review", ["r-9"]}]

      passed = %{full | deciding: %{review_id: "r-2", commit: sha(7), outcome: "ship"}, failed: 0}
      assert judged(%{"required" => true, "cover_head" => true}, passed) == @person
      assert judged(%{"required" => true}, passed) == []
      assert judged(%{}, full) == []
    end

    test "no rule runs without Git facts, but the inputs name the deciding review" do
      settings = %{"required" => true, "failed_outcome" => "blocked"}
      missing = [{"git_facts_missing", "pending", [@head]}]

      assert judged(settings, reviews([]), git_facts: nil, claims: nil) == missing
      assert judged(settings, nil, git_facts: nil, claims: nil) == missing

      verdict = evaluate(git_facts: nil, claims: nil, code_reviews: reviews([]))
      assert verdict.inputs["code_review"] == "r-2"
      assert %{"code_review" => nil} = evaluate(code_reviews: reviews(deciding: nil)).inputs
    end

    test "the message a person approves stays the same at any head and under any policy" do
      messages = fn deciding, full? ->
        for settings <- [
              %{"failed_outcome" => "needs_review"},
              %{"failed_outcome" => "blocked", "max_failed" => 1},
              %{"failed_outcome" => "blocked", "max_failed" => 4, "cover_head" => true},
              %{"required" => true, "cover_head" => true}
            ],
            head <- [@head, sha(8)],
            code_reviews = reviews(deciding: deciding, failed: 4, full?: full?),
            reason <-
              evaluate(
                head: head,
                git_facts: %{document: git_facts(head), digest: <<1>>},
                policy: policy(%{"code_review" => settings}),
                code_reviews: code_reviews
              ).reasons,
            reason["rule"] == "code_review_needs_person",
            uniq: true,
            do: reason["message"]
      end

      failed = %{review_id: "r-2", commit: @head, outcome: "fix_first"}
      assert [message] = messages.(failed, false)
      assert message =~ "4 code reviews"
      assert message =~ "r-2"
      # A review of uncommitted code that fills the change request changes nothing either.
      assert messages.(failed, true) == [message]

      assert [limit] = messages.(%{failed | outcome: "ship"}, true)
      assert limit =~ "9 code reviews"
    end
  end
end
