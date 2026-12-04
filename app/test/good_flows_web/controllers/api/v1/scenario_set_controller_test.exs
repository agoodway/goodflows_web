defmodule GoodFlowsWeb.Api.V1.ScenarioSetControllerTest do
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.GradingFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures
  import Ecto.Query
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Caches.Keys
  alias GoodFlows.Repo
  alias GoodFlows.ScenarioSets.{Decision, Version}
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx do
    project = project_fixture(ctx.account)
    policy!(ctx.sk_conn, project.slug, %{"scenarios" => %{"require_approved_intent" => true}})
    cr = create_cr(ctx.sk_conn, project.slug, %{"change_id" => "add-export"})
    %{project: project, number: cr["number"]}
  end

  defp sets_path(ctx, suffix \\ ""),
    do: cr_path(ctx.project.slug, ctx.number, "/scenario-sets" <> suffix)

  defp upload(conn, ctx, body), do: post_json(conn, sets_path(ctx), body)

  defp count(schema), do: Repo.aggregate(schema, :count)

  test "sk_ uploads and approves, pk_ reads, pk_ and ck_ are refused", ctx do
    body = set_body(intent_fm("add-export"))

    assert ctx.pk_conn |> upload(ctx, body) |> json_response(403)
    assert count(Version) == 0

    created = ctx.sk_conn |> upload(ctx, body) |> json_response(201)
    assert_schema(created, "ScenarioSetVersionResponse", ApiSpec.spec())

    assert %{"version" => 1, "source" => "intent", "approved" => false, "duplicate" => false} =
             created["data"]

    digest = created["data"]["digest"]
    assert digest == digest_of(body)

    assert ctx.pk_conn
           |> post_json(sets_path(ctx, "/intent/approvals"), %{"digest" => digest})
           |> json_response(403)

    list = ctx.pk_conn |> get(sets_path(ctx)) |> json_response(200)
    assert_schema(list, "ScenarioSetListResponse", ApiSpec.spec())

    assert [%{"version" => 1, "digest" => ^digest, "approved" => false}] =
             list["data"]["intent"]["versions"]

    assert list["data"]["diff"] == %{"current" => nil, "versions" => []}

    owner = Repo.preload(ctx.sk_key, :account_user).account_user
    {:ok, {_key, ck}} = Keys.mint(owner, ctx.project, %{"access" => "read_write"})
    assert api_conn(ck) |> get(sets_path(ctx)) |> json_response(403)
    assert api_conn(ck) |> upload(ctx, body) |> json_response(403)

    assert build_conn()
           |> put_req_header("accept", "application/json")
           |> get(sets_path(ctx))
           |> json_response(401)
  end

  test "unknown change request is 404 before the body is read", ctx do
    path = cr_path(ctx.project.slug, 999, "/scenario-sets")
    assert ctx.sk_conn |> post_json(path, "{") |> json_response(404)
    assert ctx.sk_conn |> get(path) |> json_response(404)
  end

  test "body rules: 413, 415, 400, unknown key 422", ctx do
    big = Jason.encode!(%{"content" => String.duplicate("a", 1_048_577 - 28), "sections" => []})
    assert byte_size(big) == 1_048_577
    assert ctx.sk_conn |> upload(ctx, big) |> json_response(413)

    conn =
      ctx.sk_conn
      |> put_req_header("content-type", "text/plain")
      |> post(sets_path(ctx), "x")

    assert json_response(conn, 415)
    assert ctx.sk_conn |> upload(ctx, "{") |> json_response(400)

    body = Map.put(set_body(intent_fm("add-export")), "digest", "x")

    assert %{"errors" => %{"body" => ["has an unknown field"]}} =
             ctx.sk_conn |> upload(ctx, body) |> json_response(422)

    assert count(Version) == 0
  end

  test "closed change requests: upload and approve are 409; reads work", ctx do
    body = set_body(intent_fm("add-export"))
    digest = ctx.sk_conn |> upload(ctx, body) |> json_response(201) |> get_in(["data", "digest"])

    ctx.sk_conn
    |> post_json(cr_path(ctx.project.slug, ctx.number, "/close"), %{})
    |> json_response(200)

    edited = set_body(intent_fm("add-export"), body: "edited\n")
    assert ctx.sk_conn |> upload(ctx, edited) |> json_response(409)

    assert ctx.sk_conn
           |> post_json(sets_path(ctx, "/intent/approvals"), %{"digest" => digest})
           |> json_response(409)

    assert count(Decision) == 0
    assert ctx.sk_conn |> get(sets_path(ctx, "/intent/versions/1")) |> json_response(200)
  end

  test "approved is left out while the policy does not require an approved intent set", ctx do
    policy!(
      ctx.sk_conn,
      ctx.project.slug,
      %{"scenarios" => %{"require_approved_intent" => false}},
      1
    )

    created = ctx.sk_conn |> upload(ctx, set_body(intent_fm("add-export"))) |> json_response(201)
    assert_schema(created, "ScenarioSetVersionResponse", ApiSpec.spec())
    refute Map.has_key?(created["data"], "approved")
    refute Map.has_key?(created["data"], "accepted")

    shown = ctx.sk_conn |> get(sets_path(ctx, "/intent/versions/1")) |> json_response(200)
    refute Map.has_key?(shown["data"], "approved")
    refute Map.has_key?(shown["data"], "accepted")

    listed = ctx.sk_conn |> get(sets_path(ctx)) |> json_response(200)
    assert_schema(listed, "ScenarioSetListResponse", ApiSpec.spec())
    refute Map.has_key?(listed["data"]["intent"]["current"], "approved")
    refute Map.has_key?(listed["data"]["intent"]["current"], "accepted")
    assert [version] = listed["data"]["intent"]["versions"]
    refute Map.has_key?(version, "approved")
    refute Map.has_key?(version, "accepted")

    diff = create_cr(ctx.sk_conn, ctx.project.slug)
    dctx = %{ctx | number: diff["number"]}
    diff_set = dctx.sk_conn |> upload(dctx, set_body(diff_fm(sha(1)))) |> json_response(201)
    refute Map.has_key?(diff_set["data"], "approved")
    assert diff_set["data"]["accepted"] == false
  end

  test "accepted: intent equals approved; a diff version is accepted through answers", ctx do
    intent = ctx.sk_conn |> upload(ctx, set_body(intent_fm("add-export"))) |> json_response(201)
    assert %{"approved" => false, "accepted" => false} = intent["data"]
    d1 = intent["data"]["digest"]

    _ =
      ctx.sk_conn
      |> post_json(sets_path(ctx, "/intent/approvals"), %{"digest" => d1})
      |> json_response(201)

    assert %{"approved" => true, "accepted" => true} =
             ctx.sk_conn
             |> get(sets_path(ctx, "/intent/versions/1"))
             |> json_response(200)
             |> Map.fetch!("data")

    slug = ctx.project.slug

    _ =
      ctx.sk_conn
      |> put_json("/api/v1/projects/#{slug}/review-policy", %{
        "previous_version" => 1,
        "policy" => %{
          "format" => "review-policy/1",
          "scenarios" => %{"require_approved_intent" => true, "diff_only" => "weakening"}
        }
      })
      |> json_response(201)

    diff = create_cr(ctx.sk_conn, slug)
    dctx = %{ctx | number: diff["number"]}
    head = sha(1)

    _ =
      ctx.sk_conn
      |> post_json(cr_path(slug, dctx.number, "/git-facts"), git_facts(head))
      |> json_response(201)

    _ =
      ctx.sk_conn
      |> post_markdown(cr_path(slug, dctx.number, "/claims"), claims(front_matter(head)))
      |> json_response(201)

    _ =
      ctx.sk_conn
      |> upload(dctx, set_body(diff_fm(head, [scenario("S1"), scenario("S3")])))
      |> json_response(201)

    v2 =
      ctx.sk_conn
      |> upload(dctx, set_body(diff_fm(head, [scenario("S1"), scenario("S3", "should")])))
      |> json_response(201)

    assert_schema(v2, "ScenarioSetVersionResponse", ApiSpec.spec())
    assert %{"approved" => false, "accepted" => false, "source" => "diff"} = v2["data"]
    d2 = v2["data"]["digest"]

    run = run_doc(d2, "diff", head, [result("S1"), result("S3")])

    _ =
      ctx.sk_conn |> post_json("/api/v1/projects/#{slug}/verify-runs", run) |> json_response(201)

    assert ctx.sk_conn
           |> post_json(sets_path(dctx, "/diff/approvals"), %{"digest" => d2})
           |> json_response(404)

    assert count(Decision) == 1

    [item] =
      ctx.sk_conn
      |> get(cr_path(slug, dctx.number, "/review"))
      |> json_response(200)
      |> get_in(["data", "items"])

    _ =
      ctx.sk_conn
      |> post_json(cr_path(slug, dctx.number, "/review/items/#{item["id"]}/answers"), %{
        "head" => head,
        "answer" => "approve"
      })
      |> json_response(201)

    docs_only = %{
      "format" => "git-facts/1",
      "head" => sha(2),
      "target" => %{"branch" => "main", "merge_base" => sha(0)},
      "commits" => [
        %{"sha" => head, "parents" => [sha(0)], "changed_files" => [file("lib/a.ex")]},
        %{"sha" => sha(2), "parents" => [head], "changed_files" => [file("docs/usage.md")]}
      ],
      "diff" => %{"files" => [file("lib/a.ex"), file("docs/usage.md")]}
    }

    _ =
      ctx.sk_conn
      |> post_json(cr_path(slug, dctx.number, "/git-facts"), docs_only)
      |> json_response(201)

    shown = ctx.sk_conn |> get(sets_path(dctx, "/diff/versions/2")) |> json_response(200)
    assert_schema(shown, "ScenarioSetVersionResponse", ApiSpec.spec())

    assert %{"approved" => false, "accepted" => true, "decisions" => [decision]} = shown["data"]
    assert %{"decision" => "approve", "channel" => "cli", "digest" => ^d2} = decision

    list = ctx.pk_conn |> get(sets_path(dctx)) |> json_response(200)
    assert_schema(list, "ScenarioSetListResponse", ApiSpec.spec())

    assert [%{"version" => 2, "accepted" => true, "approved" => false}, %{"accepted" => false}] =
             list["data"]["diff"]["versions"]

    assert %{"accepted" => true, "content" => nil} = list["data"]["diff"]["current"]
  end

  test "duplicate upload is 200; versions; missing version 404", ctx do
    body = set_body(intent_fm("add-export"), body: "# A\r\n  \r\n")
    ctx.sk_conn |> upload(ctx, body) |> json_response(201)

    assert %{"data" => %{"duplicate" => true, "version" => 1}} =
             ctx.sk_conn |> upload(ctx, body) |> json_response(200)

    shown = ctx.sk_conn |> get(sets_path(ctx, "/intent/versions/1")) |> json_response(200)
    assert shown["data"]["content"] == body["content"]
    assert ctx.sk_conn |> get(sets_path(ctx, "/intent/versions/2")) |> json_response(404)
    assert ctx.sk_conn |> get(sets_path(ctx, "/diff/versions/1")) |> json_response(404)
    assert ctx.sk_conn |> get(sets_path(ctx, "/other/versions/1")) |> json_response(404)
  end

  test "a body without a Scenarios heading is stored as sent", ctx do
    body =
      set_body(intent_fm("add-export"),
        body: "# Export notes\n\nNo scenario sections here.\n\n### S1 is not under a heading\n"
      )

    refute body["content"] =~ "## Scenarios"

    digest = digest_of(body)

    assert %{"data" => %{"version" => 1, "digest" => ^digest}} =
             ctx.sk_conn |> upload(ctx, body) |> json_response(201)

    shown = ctx.sk_conn |> get(sets_path(ctx, "/intent/versions/1")) |> json_response(200)
    assert shown["data"]["content"] == body["content"]
    assert shown["data"]["sections"] == body["sections"]
  end

  test "approve, repeat, reject, stale; pk_ redaction; diff decisions 404", ctx do
    body = set_body(intent_fm("add-export"))
    d1 = ctx.sk_conn |> upload(ctx, body) |> json_response(201) |> get_in(["data", "digest"])

    approval =
      ctx.sk_conn
      |> post_json(sets_path(ctx, "/intent/approvals"), %{"digest" => d1})
      |> json_response(201)

    assert_schema(approval, "ScenarioSetDecisionResponse", ApiSpec.spec())
    user_id = Repo.preload(ctx.sk_key, :account_user).account_user.user_id

    assert %{
             "decision" => "approve",
             "digest" => ^d1,
             "note" => nil,
             "decided_by" => %{"user_id" => ^user_id},
             "channel" => "cli"
           } = approval["data"]

    assert ctx.sk_conn
           |> post_json(sets_path(ctx, "/intent/approvals"), %{"digest" => d1})
           |> json_response(200)

    assert count(Decision) == 1

    assert %{"errors" => %{"note" => _}} =
             ctx.sk_conn
             |> post_json(sets_path(ctx, "/intent/rejections"), %{"digest" => d1})
             |> json_response(422)

    rejection =
      ctx.member_sk_conn
      |> post_json(sets_path(ctx, "/intent/rejections"), %{"digest" => d1, "note" => "wrong path"})
      |> json_response(201)

    assert rejection["data"]["note"] == "wrong path"

    assert ctx.sk_conn
           |> post_json(sets_path(ctx, "/intent/approvals"), %{
             "digest" => String.duplicate("b", 64)
           })
           |> json_response(409)

    for action <- ~w(approvals rejections) do
      assert ctx.sk_conn
             |> post_json(sets_path(ctx, "/diff/#{action}"), %{"digest" => d1, "note" => "n"})
             |> json_response(404)
    end

    pk = ctx.pk_conn |> get(sets_path(ctx, "/intent/versions/1")) |> json_response(200)
    assert_schema(pk, "ScenarioSetVersionResponse", ApiSpec.spec())

    assert %{
             "content" => nil,
             "sections" => nil,
             "front_matter" => nil,
             "approved" => false,
             "version" => 1,
             "digest" => ^d1,
             "scenarios" => [
               %{"id" => "S1", "priority" => "must"},
               %{"id" => "S2", "priority" => "should"}
             ],
             "decisions" => [first, second]
           } = pk["data"]

    assert first["decided_by"] == %{"user_id" => nil}
    assert second["note"] == nil

    sk = ctx.sk_conn |> get(sets_path(ctx, "/intent/versions/1")) |> json_response(200)
    assert sk["data"]["content"] == body["content"]
    assert length(sk["data"]["sections"]) == 2
    assert Enum.at(sk["data"]["decisions"], 1)["note"] == "wrong path"
  end

  test "compare lists changes", ctx do
    ctx.sk_conn
    |> upload(ctx, set_body(intent_fm("add-export", [scenario("S1")])))
    |> json_response(201)

    cmp = ctx.pk_conn |> get(sets_path(ctx, "/intent/compare")) |> json_response(200)
    assert_schema(cmp, "ScenarioSetCompareResponse", ApiSpec.spec())

    assert %{"from" => nil, "to" => 1, "changes" => [%{"id" => "S1", "change" => "added"}]} =
             cmp["data"]

    assert ctx.sk_conn |> get(sets_path(ctx, "/intent/compare?to=abc")) |> json_response(422)
  end

  test "approver other_member is enforced through the API", ctx do
    admin_key = ctx.sk_key
    owner = Repo.preload(admin_key, :account_user).account_user

    {:ok, :created, _} =
      GoodFlows.ReviewPolicies.write(ctx.project, owner, admin_key, %{
        "previous_version" => 1,
        "policy" => %{
          "format" => "review-policy/1",
          "scenarios" => %{"approver" => "other_member"}
        }
      })

    d1 =
      ctx.sk_conn
      |> upload(ctx, set_body(intent_fm("add-export")))
      |> json_response(201)
      |> get_in(["data", "digest"])

    assert ctx.sk_conn
           |> post_json(sets_path(ctx, "/intent/approvals"), %{"digest" => d1})
           |> json_response(403)

    assert ctx.member_sk_conn
           |> post_json(sets_path(ctx, "/intent/approvals"), %{"digest" => d1})
           |> json_response(201)
  end

  describe "approval with the change" do
    setup ctx do
      owner = Repo.preload(ctx.sk_key, :account_user).account_user
      {k2, k2_token} = GoodFlows.AccountsFixtures.api_key_fixture(owner, %{type: :private})
      %{owner: owner, k2: k2, k2_conn: api_conn(k2_token), f: set_body(intent_fm("add-export"))}
    end

    defp push_change!(conn, ctx, qa, status \\ "approved", body \\ "") do
      files = %{
        "change.md" =>
          "---\nformat: goodflows-change/1\nid: add-export\nstatus: #{status}\n---\n" <> body,
        "qa-scenarios.md" => qa
      }

      conn
      |> post_json("/api/v1/projects/#{ctx.project.slug}/changes", %{
        "files" => files,
        "source" => %{"commit" => nil, "branch" => nil, "dirty" => false}
      })
      |> json_response(201)
    end

    defp verdict_rules(ctx) do
      ctx.sk_conn
      |> get(cr_path(ctx.project.slug, ctx.number, "/verdict"))
      |> json_response(200)
      |> get_in(["data", "reasons"])
      |> Enum.map(& &1["rule"])
    end

    defp with_approval(body), do: Map.put(body, "approval", "change")

    defp decisions_on(digest),
      do: Repo.all(from d in Decision, where: d.digest == ^digest, order_by: d.id)

    defp events_of(ctx, type),
      do:
        Repo.all(
          from e in GoodFlows.ProjectEvents.Event,
            where: e.project_id == ^ctx.project.id and e.type == ^type,
            order_by: e.id
        )

    test "an upload matching an approved change version is approved through the change", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      verdicts_before = length(events_of(ctx, "verdict_changed"))

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert_schema(created, "ScenarioSetVersionResponse", ApiSpec.spec())
      assert created["data"]["change_approval"] == %{"recorded" => true}
      assert created["data"]["approved"] == true
      assert length(events_of(ctx, "verdict_changed")) - verdicts_before == 1
      refute "scenario_set_approval" in verdict_rules(ctx)

      shown = ctx.sk_conn |> get(sets_path(ctx, "/intent/versions/1")) |> json_response(200)
      assert_schema(shown, "ScenarioSetVersionResponse", ApiSpec.spec())
      user_id = ctx.owner.user_id

      assert [
               %{
                 "decision" => "approve",
                 "channel" => "change",
                 "change" => %{"id" => "add-export", "version" => 1},
                 "decided_by" => %{"user_id" => ^user_id}
               }
             ] = shown["data"]["decisions"]

      digest = digest_of(ctx.f)
      assert [row] = decisions_on(digest)
      assert row.api_key_id == ctx.sk_key.id
      assert row.account_user_id == ctx.owner.id

      pk = ctx.pk_conn |> get(sets_path(ctx, "/intent/versions/1")) |> json_response(200)
      assert [%{"change" => %{"id" => "add-export", "version" => 1}}] = pk["data"]["decisions"]

      assert [approved] = events_of(ctx, "scenario_set_approved")

      assert approved.data == %{
               "source" => "intent",
               "digest" => digest,
               "via" => "change",
               "change_id" => "add-export",
               "change_version" => 1
             }

      assert {approved.actor_membership_id, approved.actor_key_id, approved.actor_channel} ==
               {ctx.owner.id, ctx.sk_key.id, "change"}

      assert [uploaded] = events_of(ctx, "scenario_set_uploaded")
      assert {uploaded.actor_key_id, uploaded.actor_channel} == {ctx.k2.id, "cli"}
    end

    test "the feed shows the approval came from the change", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)

      other = create_cr(ctx.sk_conn, ctx.project.slug, %{"change_id" => "add-other"})
      other_path = cr_path(ctx.project.slug, other["number"], "/scenario-sets")

      clicked =
        ctx.sk_conn
        |> post_json(other_path, set_body(intent_fm("add-other")))
        |> json_response(201)
        |> get_in(["data", "digest"])

      ctx.sk_conn
      |> post_json(other_path <> "/intent/approvals", %{"digest" => clicked})
      |> json_response(201)

      feed =
        ctx.sk_conn
        |> get("/api/v1/projects/#{ctx.project.slug}/events?limit=200")
        |> json_response(200)

      assert_schema(feed, "ProjectEventListResponse", ApiSpec.spec())
      digest = digest_of(ctx.f)

      by_digest = fn type, d ->
        Enum.filter(feed["data"], &(&1["type"] == type and &1["data"]["digest"] == d))
      end

      assert [approved] = by_digest.("scenario_set_approved", digest)
      assert approved["number"] == ctx.number

      assert approved["data"] == %{
               "source" => "intent",
               "digest" => digest,
               "via" => "change",
               "change_id" => "add-export",
               "change_version" => 1
             }

      assert approved["actor"] == %{
               "user_id" => ctx.owner.user_id,
               "key_id" => ctx.sk_key.id,
               "channel" => "change"
             }

      assert [uploaded] = by_digest.("scenario_set_uploaded", digest)
      assert %{"key_id" => k2_id, "channel" => "cli"} = uploaded["actor"]
      assert k2_id == ctx.k2.id

      assert [click] = by_digest.("scenario_set_approved", clicked)
      assert click["data"] == %{"source" => "intent", "digest" => clicked}
      assert click["actor"]["channel"] == "cli"

      delivery = %{
        "format" => "goodflows-webhook/1",
        "project" => ctx.project.slug,
        "webhook_id" => Ecto.UUID.generate(),
        "event" => approved
      }

      assert_schema(delivery, "WebhookDelivery", ApiSpec.spec())

      pk_feed =
        ctx.pk_conn
        |> get("/api/v1/projects/#{ctx.project.slug}/events?limit=200")
        |> json_response(200)

      assert [%{"actor" => nil, "data" => %{"via" => "change"}}] =
               Enum.filter(
                 pk_feed["data"],
                 &(&1["type"] == "scenario_set_approved" and &1["data"]["digest"] == digest)
               )
    end

    test "a click approval has no change link and its event no via", ctx do
      d1 = ctx.sk_conn |> upload(ctx, ctx.f) |> json_response(201) |> get_in(["data", "digest"])

      approval =
        ctx.sk_conn
        |> post_json(sets_path(ctx, "/intent/approvals"), %{"digest" => d1})
        |> json_response(201)

      assert_schema(approval, "ScenarioSetDecisionResponse", ApiSpec.spec())
      assert Map.fetch!(approval["data"], "change") == nil
      assert [event] = events_of(ctx, "scenario_set_approved")
      assert event.data == %{"source" => "intent", "digest" => d1}
    end

    test "a duplicate upload of an unapproved current version is approved", ctx do
      ctx.k2_conn |> upload(ctx, ctx.f) |> json_response(201)
      assert decisions_on(digest_of(ctx.f)) == []
      assert "scenario_set_approval" in verdict_rules(ctx)

      push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      dup = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)
      assert_schema(dup, "ScenarioSetVersionResponse", ApiSpec.spec())

      assert %{
               "duplicate" => true,
               "approved" => true,
               "change_approval" => %{"recorded" => true}
             } =
               dup["data"]

      assert [%Decision{channel: "change"}] = decisions_on(digest_of(ctx.f))

      refute "scenario_set_approval" in verdict_rules(ctx)
    end

    test "one differing byte approves nothing", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      extra = Map.update!(ctx.f, "content", &(&1 <> "\n"))

      created = ctx.k2_conn |> upload(ctx, with_approval(extra)) |> json_response(201)

      assert created["data"]["change_approval"] == %{
               "recorded" => false,
               "reason" => "content_differs"
             }

      assert decisions_on(digest_of(extra)) == []
    end

    test "a change with no approved version, or no stored change, approves nothing", ctx do
      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)

      assert created["data"]["change_approval"] == %{
               "recorded" => false,
               "reason" => "no_approved_change_version"
             }

      push_change!(ctx.sk_conn, ctx, ctx.f["content"], "proposed")
      dup = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)

      assert dup["data"]["change_approval"] == %{
               "recorded" => false,
               "reason" => "no_approved_change_version"
             }

      assert count(Decision) == 0
    end

    test "the approver policy refuses the pusher", ctx do
      {:ok, :created, _} =
        GoodFlows.ReviewPolicies.write(ctx.project, ctx.owner, ctx.sk_key, %{
          "previous_version" => 1,
          "policy" => %{
            "format" => "review-policy/1",
            "scenarios" => %{"approver" => "other_member"}
          }
        })

      push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)

      assert created["data"]["change_approval"] == %{
               "recorded" => false,
               "reason" => "approver_forbidden"
             }

      assert count(Decision) == 0
    end

    test "a version pushed with a revoked key approves nothing", ctx do
      {k, k_token} = GoodFlows.AccountsFixtures.api_key_fixture(ctx.owner, %{type: :private})
      push_change!(api_conn(k_token), ctx, ctx.f["content"])
      {:ok, _} = GoodFlows.Accounts.revoke_api_key(k)

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)

      assert created["data"]["change_approval"] == %{
               "recorded" => false,
               "reason" => "approver_forbidden"
             }

      assert count(Decision) == 0
    end

    test "a version pushed with an expired key approves nothing", ctx do
      {k, k_token} = GoodFlows.AccountsFixtures.api_key_fixture(ctx.owner, %{type: :private})
      push_change!(api_conn(k_token), ctx, ctx.f["content"])

      k
      |> Ecto.Changeset.change(expires_at: DateTime.add(DateTime.utc_now(:second), -60))
      |> Repo.update!()

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)

      assert created["data"]["change_approval"] == %{
               "recorded" => false,
               "reason" => "approver_forbidden"
             }

      assert count(Decision) == 0
    end

    test "a version whose pusher membership was deleted approves nothing", ctx do
      member = GoodFlows.AccountsFixtures.user_fixture()
      member_au = GoodFlows.AccountsFixtures.account_user_fixture(ctx.account, member, :member)
      {_key, token} = GoodFlows.AccountsFixtures.api_key_fixture(member_au, %{type: :private})
      push_change!(api_conn(token), ctx, ctx.f["content"])
      Repo.delete!(member_au)

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)

      assert created["data"]["change_approval"] == %{
               "recorded" => false,
               "reason" => "approver_forbidden"
             }

      assert count(Decision) == 0
    end

    test "a rejected digest stays rejected", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      d1 = ctx.k2_conn |> upload(ctx, ctx.f) |> json_response(201) |> get_in(["data", "digest"])

      ctx.member_sk_conn
      |> post_json(sets_path(ctx, "/intent/rejections"), %{"digest" => d1, "note" => "wrong path"})
      |> json_response(201)

      dup = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)

      assert dup["data"]["change_approval"] == %{
               "recorded" => false,
               "reason" => "digest_rejected"
             }

      assert [%Decision{decision: "reject"}] = decisions_on(d1)
      assert events_of(ctx, "scenario_set_approved") == []
    end

    test "a rejection comes before the change version checks", ctx do
      d1 = ctx.k2_conn |> upload(ctx, ctx.f) |> json_response(201) |> get_in(["data", "digest"])

      ctx.member_sk_conn
      |> post_json(sets_path(ctx, "/intent/rejections"), %{"digest" => d1, "note" => "wrong path"})
      |> json_response(201)

      none = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)

      assert none["data"]["change_approval"] == %{
               "recorded" => false,
               "reason" => "digest_rejected"
             }

      push_change!(ctx.sk_conn, ctx, ctx.f["content"] <> "\n")
      differs = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)

      assert differs["data"]["change_approval"] == %{
               "recorded" => false,
               "reason" => "digest_rejected"
             }

      assert [%Decision{decision: "reject"}] = decisions_on(d1)
    end

    test "the decision and its approver check use the pusher, not the uploader", ctx do
      {:ok, :created, _} =
        GoodFlows.ReviewPolicies.write(ctx.project, ctx.owner, ctx.sk_key, %{
          "previous_version" => 1,
          "policy" => %{
            "format" => "review-policy/1",
            "scenarios" => %{"require_approved_intent" => true, "approver" => "other_member"}
          }
        })

      member = GoodFlows.AccountsFixtures.user_fixture()
      member_au = GoodFlows.AccountsFixtures.account_user_fixture(ctx.account, member, :member)

      {member_key, token} =
        GoodFlows.AccountsFixtures.api_key_fixture(member_au, %{type: :private})

      push_change!(api_conn(token), ctx, ctx.f["content"])

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert created["data"]["change_approval"] == %{"recorded" => true}

      shown = ctx.sk_conn |> get(sets_path(ctx, "/intent/versions/1")) |> json_response(200)
      member_id = member.id
      assert [%{"decided_by" => %{"user_id" => ^member_id}}] = shown["data"]["decisions"]

      assert [row] = decisions_on(digest_of(ctx.f))
      assert {row.account_user_id, row.api_key_id} == {member_au.id, member_key.id}

      assert [approved] = events_of(ctx, "scenario_set_approved")

      assert {approved.actor_membership_id, approved.actor_key_id, approved.actor_channel} ==
               {member_au.id, member_key.id, "change"}

      feed =
        ctx.sk_conn
        |> get("/api/v1/projects/#{ctx.project.slug}/events?limit=200")
        |> json_response(200)

      assert [%{"actor" => %{"user_id" => ^member_id}}] =
               Enum.filter(feed["data"], &(&1["type"] == "scenario_set_approved"))
    end

    test "the approver policy is applied to the pusher, not the uploader", ctx do
      {:ok, :created, _} =
        GoodFlows.ReviewPolicies.write(ctx.project, ctx.owner, ctx.sk_key, %{
          "previous_version" => 1,
          "policy" => %{
            "format" => "review-policy/1",
            "scenarios" => %{"require_approved_intent" => true, "approver" => "admin"}
          }
        })

      push_change!(ctx.member_sk_conn, ctx, ctx.f["content"])
      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)

      assert created["data"]["change_approval"] == %{
               "recorded" => false,
               "reason" => "approver_forbidden"
             }

      assert count(Decision) == 0
    end

    test "another project's matching version, or another change's approved one, approves nothing",
         ctx do
      other_project = project_fixture(ctx.account)
      push_change!(ctx.sk_conn, %{ctx | project: other_project}, ctx.f["content"])

      ctx.sk_conn
      |> post_json("/api/v1/projects/#{ctx.project.slug}/changes", %{
        "files" => %{
          "change.md" =>
            "---\nformat: goodflows-change/1\nid: add-other\nstatus: approved\n---\n",
          "qa-scenarios.md" => set_body(intent_fm("add-other"))["content"]
        },
        "source" => %{"commit" => nil, "branch" => nil, "dirty" => false}
      })
      |> json_response(201)

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)

      assert created["data"]["change_approval"] == %{
               "recorded" => false,
               "reason" => "no_approved_change_version"
             }

      assert count(Decision) == 0
    end

    test "uploading again records no second change approval; a click in between does", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      d1 = digest_of(ctx.f)
      ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)

      again = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)
      assert again["data"]["change_approval"] == %{"recorded" => true}
      assert [_one] = decisions_on(d1)

      ctx.k2_conn
      |> post_json(sets_path(ctx, "/intent/approvals"), %{"digest" => d1})
      |> json_response(201)

      assert [%{channel: "change"}, %{channel: "cli"}] = decisions_on(d1)

      third = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)
      assert third["data"]["change_approval"] == %{"recorded" => true}

      assert [%{channel: "change"}, %{channel: "cli"}, %{channel: "change"}] = decisions_on(d1)
      assert length(events_of(ctx, "scenario_set_approved")) == 3
    end

    test "a policy change does not undo a standing change approval on repeat", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)

      {:ok, :created, _} =
        GoodFlows.ReviewPolicies.write(ctx.project, ctx.owner, ctx.sk_key, %{
          "previous_version" => 1,
          "policy" => %{
            "format" => "review-policy/1",
            "scenarios" => %{"require_approved_intent" => true, "approver" => "other_member"}
          }
        })

      again = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)
      assert again["data"]["change_approval"] == %{"recorded" => true}
      assert count(Decision) == 1
    end

    test "bad approval values and approval on a diff set are refused", ctx do
      for value <- ["yes", nil, true, "Change"] do
        assert %{"errors" => %{"approval" => [_ | _]}} =
                 ctx.k2_conn
                 |> upload(ctx, Map.put(ctx.f, "approval", value))
                 |> json_response(422)
      end

      assert count(Version) == 0

      diff = create_cr(ctx.sk_conn, ctx.project.slug)
      dctx = %{ctx | number: diff["number"]}

      assert %{"errors" => %{"approval" => [_ | _]}} =
               ctx.k2_conn
               |> upload(dctx, with_approval(set_body(diff_fm(sha(1)))))
               |> json_response(422)

      bad_sections = Map.put(set_body(diff_fm(sha(1))), "sections", [])

      assert %{"errors" => %{"approval" => [_ | _], "sections" => [_ | _]}} =
               ctx.k2_conn
               |> upload(dctx, with_approval(bad_sections))
               |> json_response(422)

      bad_base = set_body(Map.put(diff_fm(sha(1)), "base", 5))

      assert %{"errors" => %{"approval" => [_ | _], "content.base" => [_ | _]}} =
               ctx.k2_conn
               |> upload(dctx, with_approval(bad_base))
               |> json_response(422)

      assert count(Version) == 0
    end

    test "an upload without approval is unchanged", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      created = ctx.k2_conn |> upload(ctx, ctx.f) |> json_response(201)
      refute Map.has_key?(created["data"], "change_approval")
      assert count(Decision) == 0

      dup = ctx.k2_conn |> upload(ctx, ctx.f) |> json_response(200)
      refute Map.has_key?(dup["data"], "change_approval")
    end

    test "an older approved version counts when a newer one is proposed", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      push_change!(ctx.sk_conn, ctx, ctx.f["content"] <> "\n", "proposed")
      push_change!(ctx.sk_conn, ctx, ctx.f["content"], "proposed")

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert created["data"]["change_approval"] == %{"recorded" => true}

      shown = ctx.sk_conn |> get(sets_path(ctx, "/intent/versions/1")) |> json_response(200)
      assert [%{"change" => %{"id" => "add-export", "version" => 1}}] = shown["data"]["decisions"]
    end

    test "the newest of several matching approved versions counts", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      push_change!(ctx.sk_conn, ctx, ctx.f["content"], "archived", "Archived.\n")

      ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)

      assert [%{change_id: "add-export", change_version: 2}] = decisions_on(digest_of(ctx.f))
    end

    test "the change approval keeps its link after the stored change is deleted", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      Repo.delete_all(GoodFlows.StoredChanges.Change)

      shown = ctx.sk_conn |> get(sets_path(ctx, "/intent/versions/1")) |> json_response(200)

      assert [%{"channel" => "change", "change" => %{"id" => "add-export", "version" => 1}}] =
               shown["data"]["decisions"]
    end

    test "OpenAPI describes approval, change_approval and the change channel", ctx do
      schemas =
        ctx.sk_conn
        |> get("/api/v1/openapi")
        |> json_response(200)
        |> get_in(["components", "schemas"])

      assert schemas["ScenarioSetUploadRequest"]["properties"]["approval"]["enum"] == ["change"]

      change_approval = schemas["ScenarioSetVersion"]["properties"]["change_approval"]
      assert change_approval["properties"]["recorded"]["type"] == "boolean"

      assert Enum.sort(change_approval["properties"]["reason"]["enum"]) ==
               ~w(approver_forbidden content_differs digest_rejected no_approved_change_version)

      decision = schemas["ScenarioSetDecision"]
      assert "change" in decision["properties"]["channel"]["enum"]
      assert decision["properties"]["change"]["nullable"] == true
      assert "change" in decision["required"]
    end
  end
end
