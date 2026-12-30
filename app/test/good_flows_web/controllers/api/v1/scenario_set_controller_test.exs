defmodule GoodFlowsWeb.Api.V1.ScenarioSetControllerTest do
  use GoodFlowsWeb.ConnCase, async: true

  # The body of a set for scenarios S1 and S2 that server validation of a
  # stored change accepts.
  @sections "# QA scenarios\n\n## Scenarios\n\n### S1. Scenario S1\n\n### S2. Scenario S2\n"

  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.GradingFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures
  import Ecto.Query
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Caches.Keys
  alias GoodFlows.Repo
  alias GoodFlows.ScenarioSets
  alias GoodFlows.ScenarioSets.{Decision, Version}
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx do
    project = project_fixture(ctx.account)
    policy!(ctx.sk_conn, project.slug, %{"scenarios" => %{"require_approved_intent" => true}})
    # Linked the way a change request opened before changes had to be
    # approved is, so the tests push and approve add-export after it.
    cr = create_cr(ctx.sk_conn, project.slug)

    Repo.update_all(
      from(c in GoodFlows.ChangeRequests.ChangeRequest,
        where: c.project_id == ^project.id and c.number == ^cr["number"]
      ),
      set: [change_id: "add-export"]
    )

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

  describe "the orchestrator's limit" do
    # The owner writes policies and opens change request 1; `bot` is the
    # plain member the policy names.
    setup ctx do
      user = GoodFlows.AccountsFixtures.user_fixture()
      bot = GoodFlows.AccountsFixtures.account_user_fixture(ctx.account, user, :member)
      {_key, token} = GoodFlows.AccountsFixtures.api_key_fixture(bot, %{type: :private})
      created = ctx.sk_conn |> upload(ctx, set_body(intent_fm("add-export")))
      digest = json_response(created, 201)["data"]["digest"]
      %{bot: bot, bot_conn: api_conn(token), digest: digest}
    end

    defp orchestrate!(ctx, limits \\ %{}, approver \\ "any") do
      settings = %{
        "scenarios" => %{"require_approved_intent" => true, "approver" => approver},
        "orchestrator" => Map.put(limits, "user_id", ctx.bot.user_id)
      }

      previous = GoodFlows.ReviewPolicies.current(ctx.project).version
      policy!(ctx.sk_conn, ctx.project.slug, settings, previous)
    end

    defp decide(conn, ctx, route, body \\ %{}),
      do: post_json(conn, sets_path(ctx, "/intent/#{route}"), Map.put(body, "digest", ctx.digest))

    # The errors of a refused decision that recorded nothing.
    defp refused!(conn, ctx, route, body \\ %{}) do
      before = {count(Decision), count(GoodFlows.ProjectEvents.Event)}
      errors = (conn |> decide(ctx, route, body) |> json_response(403))["errors"]
      assert {count(Decision), count(GoodFlows.ProjectEvents.Event)} == before
      errors
    end

    defp set_approved?(ctx) do
      shown = ctx.sk_conn |> get(sets_path(ctx, "/intent/versions/1")) |> json_response(200)
      shown["data"]["approved"]
    end

    test "by default it approves and rejects, and none refuses both", ctx do
      orchestrate!(ctx)
      note = %{"note" => "too thin"}
      assert ctx.bot_conn |> decide(ctx, "rejections", note) |> json_response(201)
      assert ctx.bot_conn |> decide(ctx, "approvals") |> json_response(201)
      assert set_approved?(ctx)

      other = create_cr(ctx.sk_conn, ctx.project.slug, %{"change_id" => "add-other"})
      ctx = %{ctx | number: other["number"]}
      created = ctx.sk_conn |> upload(ctx, set_body(intent_fm("add-other")))
      ctx = %{ctx | digest: json_response(created, 201)["data"]["digest"]}
      orchestrate!(ctx, %{"answer_reviews" => "none"})

      for {route, body} <- [{"approvals", %{}}, {"rejections", note}] do
        assert %{"error" => "orchestrator_forbidden", "detail" => detail} =
                 refused!(ctx.bot_conn, ctx, route, body)

        assert detail =~ "orchestrator.answer_reviews is none"
      end

      refute set_approved?(ctx)

      # The limit binds no other member.
      assert ctx.member_sk_conn |> decide(ctx, "approvals") |> json_response(201)
      assert set_approved?(ctx)
    end

    test "an orchestrator that became an admin decides nothing", ctx do
      orchestrate!(ctx, %{"answer_reviews" => "any"})
      {:ok, _promoted} = GoodFlows.Accounts.update_account_user_role(ctx.bot, :admin)

      assert %{"error" => "orchestrator_forbidden", "detail" => detail} =
               refused!(ctx.bot_conn, ctx, "approvals")

      assert detail =~ "owner or admin"
    end

    test "it comes after the state and scenarios.approver, and before the body", ctx do
      orchestrate!(ctx, %{"answer_reviews" => "none"})
      # A rejection without its note.
      assert refused!(ctx.bot_conn, ctx, "rejections")["error"] == "orchestrator_forbidden"

      orchestrate!(ctx, %{"answer_reviews" => "none"}, "admin")
      refute Map.has_key?(refused!(ctx.bot_conn, ctx, "approvals"), "error")

      orchestrate!(ctx, %{"answer_reviews" => "none"})

      ctx.sk_conn
      |> post_json(cr_path(ctx.project.slug, ctx.number, "/close"), %{})
      |> json_response(200)

      assert ctx.bot_conn |> decide(ctx, "approvals") |> json_response(409)
    end

    test "it holds for a decision made from the dashboard", ctx do
      orchestrate!(ctx, %{"answer_reviews" => "none"})
      change_request = Repo.one!(GoodFlows.ChangeRequests.ChangeRequest)
      body = %{"digest" => ctx.digest}
      approve = fn -> ScenarioSets.decide(change_request, ctx.bot, nil, :approve, body) end

      assert approve.() == {:error, {:orchestrator_forbidden, {:answer_reviews, "none"}}}
      assert count(Decision) == 0

      orchestrate!(ctx)
      assert {:ok, :created, %Decision{}} = approve.()
    end

    # What happens to the orchestrator between its approval of the change
    # and the upload that asks for it.
    for later <- ["nothing changes", "every limit becomes none", "it becomes an admin"] do
      test "its approval of a change is credited to the uploaded set when #{later}", ctx do
        orchestrate!(ctx)
        approve_change!(ctx.bot_conn, ctx.project.slug, "add-login")
        cr = create_cr(ctx.sk_conn, ctx.project.slug, %{"change_id" => "add-login"})
        ctx = %{ctx | number: cr["number"]}

        case unquote(later) do
          "nothing changes" ->
            :ok

          "every limit becomes none" ->
            settings = ~w(approve_changes merge answer_questions answer_reviews)
            orchestrate!(ctx, Map.new(settings, &{&1, "none"}))

          "it becomes an admin" ->
            {:ok, _promoted} = GoodFlows.Accounts.update_account_user_role(ctx.bot, :admin)
        end

        body = %{
          "content" => GoodFlows.StoredChangeFixtures.qa_md("add-login"),
          "sections" => [%{"id" => "1", "sha256" => section_sha("1")}],
          "approval" => "change"
        }

        created = ctx.sk_conn |> upload(ctx, body) |> json_response(201)
        assert created["data"]["change_approval"] == %{"recorded" => true, "added" => []}
        assert created["data"]["approved"]

        assert [%Decision{decision: "approve", channel: "change"} = decision] =
                 Repo.all(Decision)

        assert decision.account_user_id == ctx.bot.id
      end
    end
  end

  describe "approval with the change" do
    setup ctx do
      owner = Repo.preload(ctx.sk_key, :account_user).account_user
      {k2, k2_token} = GoodFlows.AccountsFixtures.api_key_fixture(owner, %{type: :private})
      mate = GoodFlows.AccountsFixtures.user_fixture()
      mate_au = GoodFlows.AccountsFixtures.account_user_fixture(ctx.account, mate, :member)

      {mate_key, mate_token} =
        GoodFlows.AccountsFixtures.api_key_fixture(mate_au, %{type: :private})

      %{
        owner: owner,
        k2: k2,
        k2_conn: api_conn(k2_token),
        mate: mate,
        mate_au: mate_au,
        mate_key: mate_key,
        mate_conn: api_conn(mate_token),
        f: set_body(intent_fm("add-export"), body: @sections)
      }
    end

    defp changes_path(ctx, suffix),
      do: "/api/v1/projects/#{ctx.project.slug}/changes/add-export" <> suffix

    # Pushes a version of add-export with `conn`'s key. "approved" then
    # makes the approving move of that version with `mover` (default the
    # pusher's conn); "proposed" leaves the change where the push left it.
    defp push_change!(conn, ctx, qa, status \\ "approved", mover \\ nil) do
      pushed =
        conn
        |> GoodFlows.StoredChangeFixtures.push_stored_change(
          ctx.project.slug,
          %{"files" => change_files(qa), "source" => source()},
          []
        )
        |> json_response(201)

      if status == "approved", do: move!(mover || conn, ctx, "ready_for_agent", pushed)
      pushed
    end

    defp change_files(qa, extra \\ %{}) do
      Map.merge(
        %{
          "change.md" => GoodFlows.StoredChangeFixtures.change_md("add-export"),
          "qa-scenarios.md" => qa
        },
        extra
      )
    end

    defp source, do: %{"commit" => nil, "branch" => nil, "dirty" => false}

    defp move!(conn, ctx, to, pushed) do
      conn
      |> post_json(changes_path(ctx, "/state"), %{
        "to" => to,
        "version" => pushed["data"]["version"]
      })
      |> json_response(200)
    end

    # Puts add-export in in_progress, as change 3's moves will, and stores
    # an archive push of `qa` with `conn`'s key.
    defp archive_change!(conn, ctx, qa) do
      Repo.update_all(
        from(c in GoodFlows.StoredChanges.Change,
          where: c.project_id == ^ctx.project.id and c.change_id == "add-export"
        ),
        set: [state: "in_progress"]
      )

      latest =
        GoodFlows.StoredChangeFixtures.latest(conn, changes_path(ctx, ""))

      conn
      |> post_json(changes_path(ctx, "/versions"), %{
        "files" =>
          change_files(qa, %{
            "verification.md" => GoodFlows.StoredChangeFixtures.verification_md("add-export")
          }),
        "source" => source(),
        "base_version" => latest,
        "archive" => true
      })
      |> json_response(201)
    end

    # The upload recomputes the draft change request linking add-export,
    # so the approved change follows it into in_progress. Closing the
    # change request sends the change back to ready_for_agent, where it
    # takes pushes and moves again; reopening it starts the change again.
    defp set_cr!(ctx, action),
      do:
        ctx.sk_conn
        |> post(cr_path(ctx.project.slug, ctx.number, "/#{action}"))
        |> json_response(200)

    defp change_state(ctx) do
      Repo.one!(
        from c in GoodFlows.StoredChanges.Change,
          where: c.project_id == ^ctx.project.id and c.change_id == "add-export",
          select: {c.state, c.approved_version}
      )
    end

    defp approver!(ctx, approver, previous) do
      {:ok, :created, _} =
        GoodFlows.ReviewPolicies.write(ctx.project, ctx.owner, ctx.sk_key, %{
          "previous_version" => previous,
          "policy" => %{
            "format" => "review-policy/1",
            "scenarios" => %{"require_approved_intent" => true, "approver" => approver}
          }
        })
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

    defp refused?(response, reason),
      do: response["data"]["change_approval"] == %{"recorded" => false, "reason" => reason}

    test "scenario 12: the approving move approves the intent set, credited to the mover", ctx do
      approver!(ctx, "other_member", 1)
      push_change!(ctx.mate_conn, ctx, ctx.f["content"], "approved", ctx.sk_conn)
      assert change_state(ctx) == {"ready_for_agent", 1}

      created = ctx.sk_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert created["data"]["change_approval"] == %{"recorded" => true, "added" => []}
      assert created["data"]["approved"] == true
      refute "scenario_set_approval" in verdict_rules(ctx)

      digest = digest_of(ctx.f)
      assert [row] = decisions_on(digest)

      assert {row.account_user_id, row.api_key_id, row.channel, row.change_id, row.change_version} ==
               {ctx.owner.id, ctx.sk_key.id, "change", "add-export", 1}

      feed =
        ctx.sk_conn
        |> get("/api/v1/projects/#{ctx.project.slug}/events?limit=200")
        |> json_response(200)

      assert [approved] = Enum.filter(feed["data"], &(&1["type"] == "scenario_set_approved"))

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

      again = ctx.sk_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)
      assert again["data"]["change_approval"] == %{"recorded" => true, "added" => []}
      assert [_one] = events_of(ctx, "scenario_set_approved")

      edited = Map.update!(ctx.f, "content", &(&1 <> "One more line.\n"))
      differs = ctx.sk_conn |> upload(ctx, with_approval(edited)) |> json_response(201)
      assert refused?(differs, "content_differs")
      assert differs["data"]["approved"] == false
      assert decisions_on(digest_of(edited)) == []
    end

    test "an upload matching the approved version is approved, credited to the mover", ctx do
      push_change!(ctx.mate_conn, ctx, ctx.f["content"], "approved", ctx.sk_conn)
      verdicts_before = length(events_of(ctx, "verdict_changed"))

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert_schema(created, "ScenarioSetVersionResponse", ApiSpec.spec())
      assert created["data"]["change_approval"] == %{"recorded" => true, "added" => []}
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
      assert {row.account_user_id, row.api_key_id} == {ctx.owner.id, ctx.sk_key.id}

      pk = ctx.pk_conn |> get(sets_path(ctx, "/intent/versions/1")) |> json_response(200)
      assert [%{"change" => %{"id" => "add-export", "version" => 1}}] = pk["data"]["decisions"]

      assert [approved] = events_of(ctx, "scenario_set_approved")

      assert {approved.actor_membership_id, approved.actor_key_id, approved.actor_channel} ==
               {ctx.owner.id, ctx.sk_key.id, "change"}

      assert [uploaded] = events_of(ctx, "scenario_set_uploaded")
      assert {uploaded.actor_key_id, uploaded.actor_channel} == {ctx.k2.id, "cli"}
    end

    test "the feed shows the approval came from the change", ctx do
      push_change!(ctx.mate_conn, ctx, ctx.f["content"], "approved", ctx.sk_conn)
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

    # Trailing whitespace at the end of a piece is not a difference (the
    # only-adds check), so the differing byte is in the intro text.
    test "one differing byte approves nothing", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"])

      extra =
        Map.update!(ctx.f, "content", &String.replace(&1, "# QA scenarios", "# QA scenarioz"))

      created = ctx.k2_conn |> upload(ctx, with_approval(extra)) |> json_response(201)
      assert refused?(created, "content_differs")
      assert decisions_on(digest_of(extra)) == []
    end

    test "no stored change, or a version with no approving move, approves nothing", ctx do
      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert refused?(created, "no_approved_change_version")

      push_change!(ctx.sk_conn, ctx, ctx.f["content"], "proposed")
      dup = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)
      assert refused?(dup, "no_approved_change_version")

      assert count(Decision) == 0
    end

    test "an approval withdrawn by a move or a push approves nothing new", ctx do
      pushed = push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      move!(ctx.sk_conn, ctx, "ready_for_human", pushed)

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert refused?(created, "no_approved_change_version")

      move!(ctx.sk_conn, ctx, "ready_for_agent", pushed)
      push_change!(ctx.sk_conn, ctx, ctx.f["content"] <> "\n", "proposed")
      assert change_state(ctx) == {"ready_for_human", nil}

      dup = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)
      assert refused?(dup, "no_approved_change_version")
      assert count(Decision) == 0
    end

    test "a migrated archived change, with no approving move, approves nothing", ctx do
      GoodFlows.StoredChangeFixtures.store_change!(ctx.project, ctx.sk_key, "add-export",
        files: change_files(ctx.f["content"]),
        state: "done",
        archived: true
      )

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert refused?(created, "no_approved_change_version")
      assert count(Decision) == 0
    end

    test "only the version the approving move named counts", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"], "proposed")

      push_change!(
        ctx.sk_conn,
        ctx,
        String.replace(ctx.f["content"], "# QA scenarios", "# QA v2")
      )

      assert change_state(ctx) == {"ready_for_agent", 2}

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert refused?(created, "content_differs")
      assert count(Decision) == 0
    end

    test "under other_member the mover may approve a version another member pushed", ctx do
      approver!(ctx, "other_member", 1)
      push_change!(ctx.sk_conn, ctx, ctx.f["content"], "approved", ctx.mate_conn)

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert created["data"]["change_approval"] == %{"recorded" => true, "added" => []}

      assert [row] = decisions_on(digest_of(ctx.f))
      assert {row.account_user_id, row.api_key_id} == {ctx.mate_au.id, ctx.mate_key.id}

      assert [approved] = events_of(ctx, "scenario_set_approved")

      assert {approved.actor_membership_id, approved.actor_key_id, approved.actor_channel} ==
               {ctx.mate_au.id, ctx.mate_key.id, "change"}
    end

    test "scenario 3: a dashboard approving move is credited to its membership with no key",
         ctx do
      approver!(ctx, "other_member", 1)
      pushed = push_change!(ctx.sk_conn, ctx, ctx.f["content"], "proposed")

      {:ok, _moved} =
        GoodFlows.StoredChanges.move(
          ctx.project,
          GoodFlows.Review.dashboard_actor(ctx.mate_au),
          "add-export",
          %{"to" => "ready_for_agent", "version" => pushed["data"]["version"]}
        )

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert created["data"]["change_approval"] == %{"recorded" => true, "added" => []}

      assert [row] = decisions_on(digest_of(ctx.f))
      assert {row.account_user_id, row.api_key_id, row.channel} == {ctx.mate_au.id, nil, "change"}

      feed =
        ctx.sk_conn
        |> get("/api/v1/projects/#{ctx.project.slug}/events?limit=200")
        |> json_response(200)

      assert [approved] = Enum.filter(feed["data"], &(&1["type"] == "scenario_set_approved"))
      assert approved["data"]["via"] == "change"

      assert approved["actor"] == %{
               "user_id" => ctx.mate.id,
               "key_id" => nil,
               "channel" => "change"
             }
    end

    test "a dashboard approving move whose membership the policy refuses approves nothing",
         ctx do
      pushed = push_change!(ctx.sk_conn, ctx, ctx.f["content"], "proposed")

      {:ok, _moved} =
        GoodFlows.StoredChanges.move(
          ctx.project,
          GoodFlows.Review.dashboard_actor(ctx.mate_au),
          "add-export",
          %{"to" => "ready_for_agent", "version" => pushed["data"]["version"]}
        )

      approver!(ctx, "admin", 1)

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert refused?(created, "approver_forbidden")
      assert count(Decision) == 0
    end

    test "the current policy refusing the mover approves nothing and keeps the state", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      approver!(ctx, "other_member", 1)

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert refused?(created, "approver_forbidden")
      assert count(Decision) == 0
      assert change_state(ctx) == {"in_progress", 1}
    end

    test "the approver policy is applied to the mover, not the pusher or uploader", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"], "approved", ctx.mate_conn)
      approver!(ctx, "admin", 1)

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert refused?(created, "approver_forbidden")
      assert count(Decision) == 0
    end

    test "a pusher whose membership was deleted does not stop the mover", ctx do
      approver!(ctx, "other_member", 1)
      push_change!(ctx.mate_conn, ctx, ctx.f["content"], "approved", ctx.sk_conn)
      Repo.delete!(ctx.mate_au)

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert created["data"]["change_approval"] == %{"recorded" => true, "added" => []}
    end

    test "a mover's revoked key approves nothing; a pusher's revoked key does not matter", ctx do
      {k, k_token} = GoodFlows.AccountsFixtures.api_key_fixture(ctx.owner, %{type: :private})
      push_change!(ctx.sk_conn, ctx, ctx.f["content"], "approved", api_conn(k_token))
      {:ok, _} = GoodFlows.Accounts.revoke_api_key(k)

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert refused?(created, "approver_forbidden")
      assert count(Decision) == 0
      assert change_state(ctx) == {"in_progress", 1}
      set_cr!(ctx, "close")

      {p, p_token} = GoodFlows.AccountsFixtures.api_key_fixture(ctx.owner, %{type: :private})
      push_change!(api_conn(p_token), ctx, ctx.f["content"] <> "\n", "approved", ctx.sk_conn)
      {:ok, _} = GoodFlows.Accounts.revoke_api_key(p)
      set_cr!(ctx, "reopen")

      edited = Map.update!(ctx.f, "content", &(&1 <> "\n"))
      ok = ctx.k2_conn |> upload(ctx, with_approval(edited)) |> json_response(201)
      assert ok["data"]["change_approval"] == %{"recorded" => true, "added" => []}
    end

    test "a mover's expired key approves nothing", ctx do
      {k, k_token} = GoodFlows.AccountsFixtures.api_key_fixture(ctx.owner, %{type: :private})
      push_change!(ctx.sk_conn, ctx, ctx.f["content"], "approved", api_conn(k_token))

      k
      |> Ecto.Changeset.change(expires_at: DateTime.add(DateTime.utc_now(:second), -60))
      |> Repo.update!()

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert refused?(created, "approver_forbidden")
      assert count(Decision) == 0
    end

    test "a mover whose membership was deleted approves nothing", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"], "approved", ctx.mate_conn)
      Repo.delete!(ctx.mate_au)

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert refused?(created, "approver_forbidden")
      assert count(Decision) == 0
    end

    test "a rejected digest stays rejected", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      d1 = ctx.k2_conn |> upload(ctx, ctx.f) |> json_response(201) |> get_in(["data", "digest"])

      ctx.member_sk_conn
      |> post_json(sets_path(ctx, "/intent/rejections"), %{"digest" => d1, "note" => "wrong path"})
      |> json_response(201)

      dup = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)
      assert refused?(dup, "digest_rejected")
      assert [%Decision{decision: "reject"}] = decisions_on(d1)
      assert events_of(ctx, "scenario_set_approved") == []
    end

    test "a rejection comes before the change version checks", ctx do
      d1 = ctx.k2_conn |> upload(ctx, ctx.f) |> json_response(201) |> get_in(["data", "digest"])

      ctx.member_sk_conn
      |> post_json(sets_path(ctx, "/intent/rejections"), %{"digest" => d1, "note" => "wrong path"})
      |> json_response(201)

      none = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)
      assert refused?(none, "digest_rejected")

      push_change!(ctx.sk_conn, ctx, ctx.f["content"] <> "\n")
      differs = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)
      assert refused?(differs, "digest_rejected")

      assert [%Decision{decision: "reject"}] = decisions_on(d1)
    end

    test "another project's approved change, or another change's, approves nothing", ctx do
      other_project = project_fixture(ctx.account)
      push_change!(ctx.sk_conn, %{ctx | project: other_project}, ctx.f["content"])

      ctx.sk_conn
      |> GoodFlows.StoredChangeFixtures.push_stored_change(
        ctx.project.slug,
        %{
          "files" => %{
            "change.md" => GoodFlows.StoredChangeFixtures.change_md("add-other"),
            "qa-scenarios.md" => set_body(intent_fm("add-other"), body: @sections)["content"]
          },
          "source" => source()
        },
        []
      )
      |> json_response(201)

      ctx.sk_conn
      |> post_json("/api/v1/projects/#{ctx.project.slug}/changes/add-other/state", %{
        "to" => "ready_for_agent",
        "version" => 1
      })
      |> json_response(200)

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert refused?(created, "no_approved_change_version")
      assert count(Decision) == 0
    end

    test "uploading again records no second change approval; a click in between does", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      d1 = digest_of(ctx.f)
      ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)

      again = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)
      assert again["data"]["change_approval"] == %{"recorded" => true, "added" => []}
      assert [_one] = decisions_on(d1)

      ctx.k2_conn
      |> post_json(sets_path(ctx, "/intent/approvals"), %{"digest" => d1})
      |> json_response(201)

      assert [%{channel: "change"}, %{channel: "cli"}] = decisions_on(d1)

      third = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)
      assert third["data"]["change_approval"] == %{"recorded" => true, "added" => []}

      assert [%{channel: "change"}, %{channel: "cli"}, %{channel: "change"}] = decisions_on(d1)
      assert length(events_of(ctx, "scenario_set_approved")) == 3
    end

    test "a policy change does not undo a standing change approval on repeat", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      approver!(ctx, "other_member", 1)

      again = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)
      assert again["data"]["change_approval"] == %{"recorded" => true, "added" => []}
      assert count(Decision) == 1
    end

    test "moving the change out of ready_for_agent keeps the recorded decision", ctx do
      pushed = push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)

      set_cr!(ctx, "close")
      move!(ctx.sk_conn, ctx, "backlog", pushed)
      assert change_state(ctx) == {"backlog", nil}

      # A reopen is now refused while the change is in backlog; put the
      # change request back to draft directly, as one opened before that
      # rule can still be.
      Repo.update_all(
        from(c in GoodFlows.ChangeRequests.ChangeRequest,
          where: c.project_id == ^ctx.project.id and c.number == ^ctx.number
        ),
        set: [state: "draft"]
      )

      shown = ctx.sk_conn |> get(sets_path(ctx, "/intent/versions/1")) |> json_response(200)
      assert shown["data"]["approved"] == true

      again = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)
      assert again["data"]["change_approval"] == %{"recorded" => true, "added" => []}
      assert count(Decision) == 1
    end

    test "a later approval of the same change does not record the digest again", ctx do
      push_change!(ctx.sk_conn, ctx, ctx.f["content"])
      ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)

      assert change_state(ctx) == {"in_progress", 1}
      set_cr!(ctx, "close")
      assert change_state(ctx) == {"ready_for_agent", 1}

      ctx.sk_conn
      |> GoodFlows.StoredChangeFixtures.push_stored_change(
        ctx.project.slug,
        %{
          "files" =>
            change_files(ctx.f["content"], %{
              "change.md" =>
                GoodFlows.StoredChangeFixtures.change_md("add-export", "size: project\n")
            }),
          "source" => source()
        },
        []
      )
      |> json_response(201)

      move!(ctx.sk_conn, ctx, "ready_for_agent", %{"data" => %{"version" => 2}})
      assert change_state(ctx) == {"ready_for_agent", 2}
      set_cr!(ctx, "reopen")

      again = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(200)
      assert again["data"]["change_approval"] == %{"recorded" => true, "added" => []}
      assert [%{change_version: 1}] = decisions_on(digest_of(ctx.f))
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

    test "an archived change approves through the approved version it still holds", ctx do
      push_change!(ctx.mate_conn, ctx, ctx.f["content"], "approved", ctx.sk_conn)
      archive_change!(ctx.mate_conn, ctx, ctx.f["content"])
      assert change_state(ctx) == {"in_progress", 1}

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert created["data"]["change_approval"] == %{"recorded" => true, "added" => []}
      assert [row] = decisions_on(digest_of(ctx.f))

      assert {row.account_user_id, row.api_key_id, row.change_version} ==
               {ctx.owner.id, ctx.sk_key.id, 1}
    end

    test "an archived version with no approved_version approves through the move before it",
         ctx do
      approver!(ctx, "other_member", 1)
      push_change!(ctx.mate_conn, ctx, ctx.f["content"], "approved", ctx.sk_conn)
      archive_change!(ctx.sk_conn, ctx, ctx.f["content"])

      Repo.update_all(
        from(c in GoodFlows.StoredChanges.Change, where: c.change_id == "add-export"),
        set: [approved_version: nil, state: "done"]
      )

      created = ctx.k2_conn |> upload(ctx, with_approval(ctx.f)) |> json_response(201)
      assert created["data"]["change_approval"] == %{"recorded" => true, "added" => []}
      assert [row] = decisions_on(digest_of(ctx.f))

      assert {row.account_user_id, row.api_key_id, row.change_version} ==
               {ctx.owner.id, ctx.sk_key.id, 2}

      edited = Map.update!(ctx.f, "content", &(&1 <> "\n"))
      differs = ctx.k2_conn |> upload(ctx, with_approval(edited)) |> json_response(201)
      assert refused?(differs, "content_differs")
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

      assert change_approval["properties"]["added"]["items"]["type"] == "string"
      change = decision["properties"]["change"]
      assert Enum.sort(change["required"]) == ~w(added id version)
      assert change["properties"]["added"]["items"]["type"] == "string"
    end
  end
end
