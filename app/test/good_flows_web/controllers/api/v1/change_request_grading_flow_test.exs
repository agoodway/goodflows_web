defmodule GoodFlowsWeb.Api.V1.ChangeRequestGradingFlowTest do
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.GradingFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Caches.ObjectStore.Fake
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx do
    %{project: project_fixture(ctx.account)}
  end

  defp policy!(ctx, settings) do
    policy = %{
      "previous_version" => 0,
      "policy" => Map.merge(%{"format" => "review-policy/1"}, settings)
    }

    ctx.sk_conn
    |> put_json("/api/v1/projects/#{ctx.project.slug}/review-policy", policy)
    |> json_response(201)
  end

  defp verdict(conn, ctx),
    do: conn |> get(cr_path(ctx.project.slug, 1, "/verdict")) |> json_response(200)

  test "open, facts, claims, approved set, index, run with artifact, mergeable", ctx do
    slug = ctx.project.slug
    head = sha(1)

    policy!(ctx, %{
      "scenarios" => %{"require_approved_intent" => true},
      "coverage" => %{"unmapped_areas" => "needs_review", "undriven_features" => "needs_review"}
    })

    _ = create_cr(ctx.sk_conn, slug, %{"change_id" => "add-export"})

    _ =
      ctx.sk_conn
      |> post_json(cr_path(slug, 1, "/git-facts"), git_facts(head))
      |> json_response(201)

    _ =
      ctx.sk_conn
      |> post_markdown(cr_path(slug, 1, "/claims"), claims(front_matter(head, %{"cr" => 1})))
      |> json_response(201)

    digest =
      ctx.sk_conn
      |> post_json(cr_path(slug, 1, "/scenario-sets"), set_body(intent_fm("add-export")))
      |> json_response(201)
      |> get_in(["data", "digest"])

    _ =
      ctx.sk_conn
      |> post_json(cr_path(slug, 1, "/scenario-sets/intent/approvals"), %{"digest" => digest})
      |> json_response(201)

    _ =
      ctx.sk_conn
      |> post_json("/api/v1/projects/#{slug}/feature-index", %{
        "features" => [feature("export", ["lib/**"])]
      })
      |> json_response(201)

    _ = ctx.sk_conn |> post(cr_path(slug, 1, "/ready")) |> json_response(200)

    pending = verdict(ctx.sk_conn, ctx)["data"]
    assert %{"rule" => "scenario_results_missing"} = hd(pending["reasons"])
    assert pending["counted_runs"] == []

    shot = "png bytes"

    doc =
      run_doc(digest, "intent", head, [result("S1"), result("S2", "passed")],
        features: [%{"id" => "export", "entry_point" => "/export", "result" => "passed"}],
        artifacts: [artifact("shot-1", shot)]
      )

    runs = "/api/v1/projects/#{slug}/verify-runs"
    ack = ctx.sk_conn |> post_json(runs, doc) |> json_response(201)
    assert %{"status" => "uploading", "uploads" => [upload]} = ack["data"]
    assert verdict(ctx.sk_conn, ctx)["data"]["counted_runs"] == []

    :ok = Fake.put(upload["upload_url"], upload["upload_headers"], shot)

    assert ctx.sk_conn
           |> post_json(runs <> "/#{doc["run_id"]}/commit", %{})
           |> json_response(200)
           |> get_in(["data", "status"]) == "final"

    sk = verdict(ctx.sk_conn, ctx)
    assert_schema(sk, "VerdictResponse", ApiSpec.spec())

    assert %{"state" => state, "counted_runs" => [run_id], "head" => ^head} = sk["data"]
    assert state in ["mergeable", "needs_review"]
    assert run_id == doc["run_id"]
    assert sk["data"]["scenarios"]["intent"]["digest"] == digest

    assert sk["data"]["coverage"] == %{
             "version" => 1,
             "unmapped_areas" => [],
             "features" => [%{"id" => "export", "driven" => true}]
           }
  end

  describe "diff-only weakening" do
    setup ctx do
      policy!(ctx, %{
        "scenarios" => %{"require_approved_intent" => true, "diff_only" => "weakening"}
      })

      _ = create_cr(ctx.sk_conn, ctx.project.slug)
      :ok
    end

    defp upload_diff!(ctx, scenarios, body \\ "# QA scenarios\n") do
      ctx.sk_conn
      |> post_json(
        cr_path(ctx.project.slug, 1, "/scenario-sets"),
        set_body(diff_fm(sha(1), scenarios), body: body)
      )
      |> json_response(201)
      |> get_in(["data", "digest"])
    end

    test "the verdict reads the diff baseline and acceptance", ctx do
      slug = ctx.project.slug
      head = sha(1)

      _ =
        ctx.sk_conn
        |> post_json(cr_path(slug, 1, "/git-facts"), git_facts(head))
        |> json_response(201)

      _ =
        ctx.sk_conn
        |> post_markdown(cr_path(slug, 1, "/claims"), claims(front_matter(head, %{"cr" => 1})))
        |> json_response(201)

      d1 = upload_diff!(ctx, [scenario("S1"), scenario("S3")])
      d2 = upload_diff!(ctx, [scenario("S1"), scenario("S3", "should")])

      sk = verdict(ctx.sk_conn, ctx)
      assert_schema(sk, "VerdictResponse", ApiSpec.spec())
      reasons = Enum.map(sk["data"]["reasons"], &{&1["rule"], &1["subject"]})
      assert {"diff_set_weakened", ["diff", "S3"]} in reasons
      refute Enum.any?(reasons, &match?({"diff_only_set", _}, &1))

      assert %{"version" => 2, "accepted" => false, "baseline_version" => 1, "approved" => false} =
               sk["data"]["scenarios"]["diff"]

      assert sk["data"]["inputs"]["diff_baseline_digest"] == d1

      cr =
        GoodFlows.Repo.get_by!(GoodFlows.ChangeRequests.ChangeRequest, project_id: ctx.project.id)

      GoodFlows.Repo.insert!(%GoodFlows.ScenarioSets.Decision{
        change_request_id: cr.id,
        digest: d2,
        decision: "approve",
        channel: "cli",
        account_user_id: ctx.sk_key.account_user_id,
        api_key_id: ctx.sk_key.id
      })

      _ = upload_diff!(ctx, [scenario("S1"), scenario("S3", "should")], "# v3\n")
      _ = upload_diff!(ctx, [scenario("S1"), scenario("S3", "should")], "# v4\n")

      sk = verdict(ctx.sk_conn, ctx)
      assert_schema(sk, "VerdictResponse", ApiSpec.spec())

      assert %{"version" => 4, "accepted" => false, "baseline_version" => 2} =
               sk["data"]["scenarios"]["diff"]

      assert sk["data"]["inputs"]["diff_baseline_digest"] == d2
      refute Enum.any?(sk["data"]["reasons"], &(&1["rule"] == "diff_set_weakened"))
    end

    defp new_head!(ctx, head) do
      slug = ctx.project.slug

      _ =
        ctx.sk_conn
        |> post_json(cr_path(slug, 1, "/git-facts"), git_facts(head))
        |> json_response(201)

      _ =
        ctx.sk_conn
        |> post_markdown(cr_path(slug, 1, "/claims"), claims(front_matter(head, %{"cr" => 1})))
        |> json_response(201)
    end

    defp diff_run!(ctx, revision, scenarios, commit) do
      digest =
        ctx.sk_conn
        |> post_json(
          cr_path(ctx.project.slug, 1, "/scenario-sets"),
          set_body(diff_fm(revision, scenarios))
        )
        |> json_response(201)
        |> get_in(["data", "digest"])

      doc = run_doc(digest, "diff", commit, Enum.map(scenarios, &result(&1["id"])))

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{ctx.project.slug}/verify-runs", doc)
        |> json_response(201)

      {digest, doc["run_id"]}
    end

    test "end to end: pass, demote and accept, then push without new answers", ctx do
      slug = ctx.project.slug

      new_head!(ctx, sha(1))
      {_d1, r1} = diff_run!(ctx, sha(1), [scenario("S1"), scenario("S3")], sha(1))
      v1 = verdict(ctx.sk_conn, ctx)["data"]
      assert v1["state"] == "mergeable"
      assert v1["counted_runs"] == [r1]

      new_head!(ctx, sha(2))
      demoted = [scenario("S1"), scenario("S3", "should")]
      {d2, _r2} = diff_run!(ctx, sha(2), demoted, sha(2))
      v2 = verdict(ctx.sk_conn, ctx)["data"]
      assert v2["state"] == "needs_review"
      assert v2["scenarios"]["diff"]["baseline_version"] == 1

      packet = ctx.sk_conn |> get(cr_path(slug, 1, "/review")) |> json_response(200)
      assert [item] = packet["data"]["items"]
      assert %{"kind" => "diff_set_weakened", "subject" => ["diff", "S3"]} = item
      assert item["data"]["digest"] == d2

      _ =
        ctx.member_sk_conn
        |> post_json(cr_path(slug, 1, "/review/items/#{item["id"]}/answers"), %{
          "head" => sha(2),
          "answer" => "approve"
        })
        |> json_response(201)

      accepted = verdict(ctx.sk_conn, ctx)["data"]
      assert accepted["state"] == "mergeable"
      assert %{"accepted" => true, "baseline_version" => 2} = accepted["scenarios"]["diff"]

      new_head!(ctx, sha(3))
      assert verdict(ctx.sk_conn, ctx)["data"]["state"] == "pending"

      {_d3, r3} = diff_run!(ctx, sha(3), demoted, sha(3))
      v3 = verdict(ctx.sk_conn, ctx)
      assert_schema(v3, "VerdictResponse", ApiSpec.spec())

      assert %{"state" => "mergeable", "head" => head, "counted_runs" => [^r3]} = v3["data"]
      assert head == sha(3)

      assert %{"version" => 3, "accepted" => false, "baseline_version" => 2, "graded" => true} =
               v3["data"]["scenarios"]["diff"]

      assert v3["data"]["reasons"] == []
      assert v3["data"]["review"] == %{"items" => 0, "cleared" => 0, "requested_changes" => 0}
    end
  end

  describe "coverage.ignore_paths and evidence" do
    setup ctx do
      policy!(ctx, %{
        "evidence" => %{"required_workflows" => ["ci"]},
        "scenarios" => %{"require_approved_intent" => true},
        "coverage" => %{"unmapped_areas" => "needs_review", "ignore_paths" => ["app/config/**"]}
      })

      slug = ctx.project.slug
      _ = create_cr(ctx.sk_conn, slug, %{"change_id" => "add-export"})

      _ =
        ctx.sk_conn
        |> post_json(cr_path(slug, 1, "/git-facts"), git_facts(sha(1)))
        |> json_response(201)

      _ =
        ctx.sk_conn
        |> post_markdown(cr_path(slug, 1, "/claims"), claims(front_matter(sha(1), %{"cr" => 1})))
        |> json_response(201)

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{slug}/workflow-runs", run_document(sha(1), "passed"))
        |> json_response(201)

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{slug}/feature-index", %{
          "features" => [feature("lib", ["lib/**"])]
        })
        |> json_response(201)

      digest =
        ctx.sk_conn
        |> post_json(cr_path(slug, 1, "/scenario-sets"), set_body(intent_fm("add-export")))
        |> json_response(201)
        |> get_in(["data", "digest"])

      _ =
        ctx.sk_conn
        |> post_json(cr_path(slug, 1, "/scenario-sets/intent/approvals"), %{"digest" => digest})
        |> json_response(201)

      doc = run_doc(digest, "intent", sha(1), [result("S1"), result("S2")])

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{slug}/verify-runs", doc)
        |> json_response(201)

      %{run_id: doc["run_id"]}
    end

    defp commit_one!(ctx, head, changed) do
      slug = ctx.project.slug

      facts = %{
        "format" => "git-facts/1",
        "head" => head,
        "target" => %{"branch" => "main", "merge_base" => sha(0)},
        "commits" => [
          %{"sha" => sha(1), "parents" => [sha(0)], "changed_files" => [file("lib/a.ex")]},
          %{"sha" => head, "parents" => [sha(1)], "changed_files" => [file(changed)]}
        ],
        "diff" => %{"files" => [file("lib/a.ex"), file(changed)]}
      }

      _ =
        ctx.sk_conn |> post_json(cr_path(slug, 1, "/git-facts"), facts) |> json_response(201)

      _ =
        ctx.sk_conn
        |> post_markdown(cr_path(slug, 1, "/claims"), claims(front_matter(head, %{"cr" => 1})))
        |> json_response(201)

      verdict(ctx.sk_conn, ctx)["data"]
    end

    defp rules(verdict), do: Enum.map(verdict["reasons"], &{&1["rule"], &1["subject"]})

    test "a config-only commit still needs fresh runs", ctx do
      assert %{"state" => "mergeable", "counted_runs" => [run_id]} =
               verdict(ctx.sk_conn, ctx)["data"]

      assert run_id == ctx.run_id

      v = commit_one!(ctx, sha(2), "app/config/config.exs")
      assert %{"head" => head, "state" => "pending", "counted_runs" => []} = v
      assert head == sha(2)
      assert {"required_workflow_missing", ["ci"]} in rules(v)
      assert {"scenario_results_missing", ["intent"]} in rules(v)
      assert v["coverage"]["unmapped_areas"] == []
    end

    test "a docs-only commit keeps the earlier verify run counting", ctx do
      v = commit_one!(ctx, sha(3), "docs/usage.md")
      assert %{"head" => head, "counted_runs" => [run_id]} = v
      assert head == sha(3)
      assert run_id == ctx.run_id
      refute Enum.any?(rules(v), &match?({"scenario_results_missing", _}, &1))
    end

    test "diff set revision naming, paths and size still see a coverage-ignored file", ctx do
      slug = ctx.project.slug

      settings = %{
        "evidence" => %{"required_workflows" => ["ci"]},
        "scenarios" => %{"require_approved_intent" => true},
        "paths" => [%{"glob" => "app/config/config.exs", "outcome" => "needs_review"}],
        "size" => %{"max_changed_files" => 1, "max_changed_lines" => 1},
        "coverage" => %{"unmapped_areas" => "needs_review", "ignore_paths" => ["app/config/**"]}
      }

      _ =
        ctx.sk_conn
        |> put_json("/api/v1/projects/#{slug}/review-policy", %{
          "previous_version" => 1,
          "policy" => Map.merge(%{"format" => "review-policy/1"}, settings)
        })
        |> json_response(201)

      _ =
        ctx.sk_conn
        |> post_json(cr_path(slug, 1, "/scenario-sets"), set_body(diff_fm(sha(1))))
        |> json_response(201)

      v = commit_one!(ctx, sha(2), "app/config/config.exs")
      assert {"diff_set_revision", [sha(1)]} in rules(v)
      assert {"path_match", ["app/config/config.exs", "app/config/config.exs"]} in rules(v)
      assert {"max_changed_files", []} in rules(v)
      assert {"max_changed_lines", []} in rules(v)
      assert v["coverage"]["unmapped_areas"] == []

      v = commit_one!(ctx, sha(3), "docs/usage.md")
      refute Enum.any?(rules(v), &match?({"diff_set_revision", _}, &1))
    end
  end

  describe "built-in goodflows ignore paths" do
    setup ctx do
      policy!(ctx, %{
        "evidence" => %{"ignore_paths" => ["docs/**"]},
        "scenarios" => %{"require_approved_intent" => true}
      })

      slug = ctx.project.slug
      _ = create_cr(ctx.sk_conn, slug, %{"change_id" => "add-export"})

      _ =
        ctx.sk_conn
        |> post_json(cr_path(slug, 1, "/git-facts"), git_facts(sha(1)))
        |> json_response(201)

      digest =
        ctx.sk_conn
        |> post_json(cr_path(slug, 1, "/scenario-sets"), set_body(intent_fm("add-export")))
        |> json_response(201)
        |> get_in(["data", "digest"])

      _ =
        ctx.sk_conn
        |> post_json(cr_path(slug, 1, "/scenario-sets/intent/approvals"), %{"digest" => digest})
        |> json_response(201)

      doc = run_doc(digest, "intent", sha(1), [result("S1"), result("S2")])

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{slug}/verify-runs", doc)
        |> json_response(201)

      %{run_id: doc["run_id"]}
    end

    # Reports a head whose commits after sha(1) are `later` ([{sha, files}]).
    defp report_after_h1!(ctx, later) do
      slug = ctx.project.slug
      h1 = %{"sha" => sha(1), "parents" => [sha(0)], "changed_files" => [file("lib/a.ex")]}

      {commits, _parent} =
        Enum.map_reduce(later, sha(1), fn {commit, files}, parent ->
          {%{"sha" => commit, "parents" => [parent], "changed_files" => files}, commit}
        end)

      {head, _files} = List.last(later)

      facts = %{
        "format" => "git-facts/1",
        "head" => head,
        "target" => %{"branch" => "main", "merge_base" => sha(0)},
        "commits" => [h1 | commits],
        "diff" => %{"files" => [file("lib/a.ex") | Enum.flat_map(later, &elem(&1, 1))]}
      }

      _ =
        ctx.sk_conn |> post_json(cr_path(slug, 1, "/git-facts"), facts) |> json_response(201)

      verdict(ctx.sk_conn, ctx)["data"]
    end

    defp missing_run?(verdict),
      do: Enum.any?(verdict["reasons"], &(&1["rule"] == "scenario_results_missing"))

    test "a change-files-only commit keeps the earlier verify run counting", ctx do
      change = file("goodflows/changes/add-login/change.md")
      spec = file("goodflows/specs/login/spec.md")

      v = report_after_h1!(ctx, [{sha(2), [change, spec]}])
      assert v["head"] == sha(2)
      assert v["counted_runs"] == [ctx.run_id]
      refute missing_run?(v)

      archived =
        file("goodflows/changes/archive/2026-11-29-add-login/change.md", %{
          status: "renamed",
          old_path: "goodflows/changes/add-login/change.md"
        })

      v = report_after_h1!(ctx, [{sha(2), [change, spec]}, {sha(3), [archived]}])
      assert v["head"] == sha(3)
      assert v["counted_runs"] == [ctx.run_id]

      policy = ctx.sk_conn |> get("/api/v1/projects/#{ctx.project.slug}/review-policy")
      data = json_response(policy, 200)["data"]
      assert data["version"] == 1
      assert data["policy"]["evidence"]["ignore_paths"] == ["docs/**"]
    end

    test "a code commit still makes the earlier verify run stale", ctx do
      assert verdict(ctx.sk_conn, ctx)["data"]["counted_runs"] == [ctx.run_id]

      v = report_after_h1!(ctx, [{sha(2), [file("goodflows/fixtures/data.json")]}])
      assert v["counted_runs"] == []
      assert missing_run?(v)

      moved = file("goodflows/changes/x.md", %{status: "renamed", old_path: "app/lib/x.ex"})
      v = report_after_h1!(ctx, [{sha(3), [moved]}])
      assert v["head"] == sha(3)
      assert v["counted_runs"] == []
      assert missing_run?(v)
    end

    test "a diff set still names a head after change-files-only commits", ctx do
      _ =
        ctx.sk_conn
        |> post_json(cr_path(ctx.project.slug, 1, "/scenario-sets"), set_body(diff_fm(sha(1))))
        |> json_response(201)

      v = report_after_h1!(ctx, [{sha(2), [file("goodflows/changes/add-login/change.md")]}])
      assert v["head"] == sha(2)
      refute Enum.any?(v["reasons"], &(&1["rule"] == "diff_set_revision"))

      v = report_after_h1!(ctx, [{sha(3), [file("lib/b.ex")]}])
      assert v["head"] == sha(3)

      assert %{"subject" => [revision]} =
               Enum.find(v["reasons"], &(&1["rule"] == "diff_set_revision"))

      assert revision == sha(1)
    end

    test "a required workflow still counts only at the head", ctx do
      slug = ctx.project.slug

      _ =
        ctx.sk_conn
        |> put_json("/api/v1/projects/#{slug}/review-policy", %{
          "previous_version" => 1,
          "policy" => %{
            "format" => "review-policy/1",
            "evidence" => %{"ignore_paths" => ["docs/**"], "required_workflows" => ["ci"]},
            "scenarios" => %{"require_approved_intent" => true}
          }
        })
        |> json_response(201)

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{slug}/workflow-runs", run_document(sha(1), "passed"))
        |> json_response(201)

      v = verdict(ctx.sk_conn, ctx)["data"]
      refute Enum.any?(v["reasons"], &(&1["rule"] == "required_workflow_missing"))

      v = report_after_h1!(ctx, [{sha(2), [file("goodflows/changes/add-login/change.md")]}])
      assert v["head"] == sha(2)
      assert v["counted_runs"] == [ctx.run_id]
      refute missing_run?(v)

      assert {"required_workflow_missing", ["ci"]} in Enum.map(
               v["reasons"],
               &{&1["rule"], &1["subject"]}
             )
    end
  end

  describe "verdict response" do
    setup ctx do
      policy!(ctx, %{
        "coverage" => %{"unmapped_areas" => "needs_review", "undriven_features" => "needs_review"}
      })

      slug = ctx.project.slug
      _ = create_cr(ctx.sk_conn, slug, %{"change_id" => "add-export"})

      files = [file("lib/a.ex"), file("priv/b.sql")]

      _ =
        ctx.sk_conn
        |> post_json(cr_path(slug, 1, "/git-facts"), git_facts(sha(1), files: files))
        |> json_response(201)

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{slug}/feature-index", %{
          "features" => [feature("lib", ["lib/**"])]
        })
        |> json_response(201)

      :ok
    end

    test "sk_ sees coverage subjects and feature ids", ctx do
      sk = verdict(ctx.sk_conn, ctx)
      assert_schema(sk, "VerdictResponse", ApiSpec.spec())

      assert %{
               "scenarios" => %{"intent" => nil, "diff" => nil},
               "counted_runs" => [],
               "coverage" => %{
                 "version" => 1,
                 "unmapped_areas" => ["priv/b.sql"],
                 "features" => [%{"id" => "lib", "driven" => false}]
               }
             } = sk["data"]

      reasons = Enum.map(sk["data"]["reasons"], &{&1["rule"], &1["subject"]})
      assert {"unmapped_area", ["priv/b.sql"]} in reasons
      assert {"undriven_feature", ["lib"]} in reasons
      assert %{"feature_index_version" => 1} = sk["data"]["inputs"]
    end

    test "pk_ sees coverage redacted, keeping driven", ctx do
      pk = verdict(ctx.pk_conn, ctx)
      assert_schema(pk, "VerdictResponse", ApiSpec.spec())

      assert %{
               "version" => 1,
               "unmapped_areas" => nil,
               "features" => [%{"id" => nil, "driven" => false}]
             } = pk["data"]["coverage"]

      assert pk["data"]["counted_runs"] == []
      assert Enum.all?(pk["data"]["reasons"], &(&1["subject"] == nil and &1["message"] == nil))
    end
  end

  describe "default coverage.ignore_paths" do
    @default_coverage_ignore ~w(**/*.md **/*.txt **/*.toml **/*.yaml **/*.yml **/*.ini **/*.cfg **/*.conf goodflows/changes/**)

    defp unmapped_verdict!(ctx, paths) do
      slug = ctx.project.slug
      _ = create_cr(ctx.sk_conn, slug)

      _ =
        ctx.sk_conn
        |> post_json(
          cr_path(slug, 1, "/git-facts"),
          git_facts(sha(1), files: Enum.map(paths, &file/1))
        )
        |> json_response(201)

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{slug}/feature-index", %{
          "features" => [feature("lib", ["lib/**"])]
        })
        |> json_response(201)

      v = verdict(ctx.sk_conn, ctx)["data"]
      unmapped = for %{"rule" => "unmapped_area", "subject" => s} <- v["reasons"], do: s
      {v, unmapped}
    end

    test "a policy that omits coverage.ignore_paths gets version 0's list and skips those files",
         ctx do
      written = policy!(ctx, %{"coverage" => %{"unmapped_areas" => "needs_review"}})
      refute Map.has_key?(written["data"]["policy"]["coverage"], "ignore_paths")
      assert written["data"]["effective"]["coverage"]["ignore_paths"] == @default_coverage_ignore

      {v, unmapped} =
        unmapped_verdict!(ctx, [
          "README.md",
          "config/app.yaml",
          "setup.cfg",
          "goodflows/changes/x/verification.json",
          "data/fixture.json",
          "src/new.ex"
        ])

      assert Enum.sort(unmapped) == [["data/fixture.json"], ["src/new.ex"]]
      assert Enum.sort(v["coverage"]["unmapped_areas"]) == ["data/fixture.json", "src/new.ex"]
    end

    test "an explicit coverage.ignore_paths replaces the default", ctx do
      written =
        policy!(ctx, %{
          "coverage" => %{"unmapped_areas" => "needs_review", "ignore_paths" => ["config/**"]}
        })

      assert written["data"]["effective"]["coverage"]["ignore_paths"] == ["config/**"]

      {v, unmapped} = unmapped_verdict!(ctx, ["notes.txt", "config/app.yaml"])
      assert unmapped == [["notes.txt"]]
      assert v["coverage"]["unmapped_areas"] == ["notes.txt"]
    end
  end
end
