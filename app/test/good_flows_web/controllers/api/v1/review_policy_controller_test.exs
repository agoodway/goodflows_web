defmodule GoodFlowsWeb.Api.V1.ReviewPolicyControllerTest do
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Caches.Keys
  alias GoodFlows.ReviewPolicies
  alias GoodFlows.WorkflowRuns.Producer.Unbound
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx do
    %{project: project_fixture(ctx.account)}
  end

  defp rp_path(slug, suffix \\ ""), do: "/api/v1/projects/#{slug}/review-policy#{suffix}"

  defp body(previous \\ 0, sections \\ %{}, note \\ "Require ci") do
    %{
      "previous_version" => previous,
      "policy" => Map.merge(%{"format" => "review-policy/1"}, sections),
      "note" => note
    }
  end

  defp admin_conn(ctx) do
    au = account_user_fixture(ctx.account, user_fixture(), :admin)
    {_key, token} = api_key_fixture(au, %{type: :private})
    {api_conn(token), au}
  end

  test "a new project reads version 0", ctx do
    data = ctx.sk_conn |> get(rp_path(ctx.project.slug)) |> json_response(200)
    assert_schema(data, "ReviewPolicyResponse", ApiSpec.spec())

    assert %{
             "version" => 0,
             "written_by" => nil,
             "note" => nil,
             "inserted_at" => nil,
             "effective" => %{
               "claims" => %{"min_proof_level" => "ran"},
               "size" => %{"max_changed_files" => 40},
               "evidence" => %{"required_workflows" => []},
               "scenarios" => %{"require_approved_intent" => false, "spec_gaps" => "ignore"},
               "coverage" => %{"unmapped_areas" => "ignore", "undriven_features" => "ignore"}
             }
           } = data["data"]

    assert ctx.sk_conn |> get(rp_path(ctx.project.slug, "/versions")) |> json_response(200) ==
             %{"data" => [], "next_cursor" => nil, "strict_authorization" => "available"}
  end

  test "an admin writes a version; a retry is 200; a stale write is 409", ctx do
    {conn, au} = admin_conn(ctx)
    created = conn |> put_json(rp_path(ctx.project.slug), body()) |> json_response(201)
    assert_schema(created, "ReviewPolicyResponse", ApiSpec.spec())

    assert %{
             "version" => 1,
             "previous_version" => 0,
             "note" => "Require ci",
             "written_by" => %{"user_id" => user_id},
             "active_settings" => active
           } = created["data"]

    assert user_id == au.user_id
    assert "claims.one_way_door" in active
    assert "coverage.undriven_features" in active
    assert "evidence.ignore_paths" in active
    assert "scenarios.approver" in active
    assert "merge.lease_ttl" in active
    assert "merge.regrade_merge_result" in active

    assert %{"data" => %{"version" => 1}} =
             conn |> put_json(rp_path(ctx.project.slug), body()) |> json_response(200)

    assert conn
           |> put_json(rp_path(ctx.project.slug), body(0, %{}, "other"))
           |> json_response(409)

    partial = body(1, %{"size" => %{"max_changed_files" => 10}})
    v2 = ctx.sk_conn |> put_json(rp_path(ctx.project.slug), partial) |> json_response(201)
    assert v2["data"]["effective"]["size"]["max_changed_lines"] == 1500
    assert v2["data"]["policy"] == partial["policy"]

    v1 = ctx.sk_conn |> get(rp_path(ctx.project.slug, "/versions/1")) |> json_response(200)
    assert v1["data"]["policy"] == %{"format" => "review-policy/1"}
    assert ctx.sk_conn |> get(rp_path(ctx.project.slug, "/versions/9")) |> json_response(404)
    assert ctx.sk_conn |> get(rp_path(ctx.project.slug, "/versions/x")) |> json_response(422)
  end

  test "public keys read with note and written_by null and cannot write", ctx do
    {:ok, :created, _} =
      ReviewPolicies.write(
        ctx.project,
        GoodFlows.Repo.preload(ctx.sk_key, :account_user).account_user,
        ctx.sk_key,
        body()
      )

    history = ctx.pk_conn |> get(rp_path(ctx.project.slug, "/versions")) |> json_response(200)
    assert_schema(history, "ReviewPolicyVersionListResponse", ApiSpec.spec())
    assert [%{"version" => 1, "note" => nil, "written_by" => nil}] = history["data"]

    assert %{"note" => nil, "written_by" => nil} =
             ctx.pk_conn
             |> get(rp_path(ctx.project.slug))
             |> json_response(200)
             |> Map.fetch!("data")

    assert ctx.pk_conn |> put_json(rp_path(ctx.project.slug), body(1)) |> json_response(403)
    assert ReviewPolicies.current(ctx.project).version == 1
  end

  test "a plain member gets 403 before the body is read", ctx do
    conn = ctx.member_sk_conn |> put_json(rp_path(ctx.project.slug), "{")
    assert json_response(conn, 403)
    assert ReviewPolicies.current(ctx.project).version == 0
  end

  test "cache keys, missing keys, unknown and other accounts' projects", ctx do
    owner = GoodFlows.Repo.preload(ctx.sk_key, :account_user).account_user
    {:ok, {_key, ck}} = Keys.mint(owner, ctx.project, %{"access" => "read"})
    assert api_conn(ck) |> get(rp_path(ctx.project.slug)) |> json_response(403)
    assert api_conn(ck) |> put_json(rp_path(ctx.project.slug), body()) |> json_response(403)

    assert build_conn()
           |> put_req_header("accept", "application/json")
           |> get(rp_path(ctx.project.slug))
           |> json_response(401)

    assert api_conn("sk_nope") |> get(rp_path(ctx.project.slug)) |> json_response(401)
    assert ctx.sk_conn |> get(rp_path("missing")) |> json_response(404)
    assert ctx.other_conn |> get(rp_path(ctx.project.slug)) |> json_response(404)
    assert ctx.sk_conn |> get(rp_path("Bad Slug")) |> json_response(422)
  end

  test "strict JSON bodies", ctx do
    slug = ctx.project.slug
    assert ctx.sk_conn |> put_json(rp_path(slug), "{") |> json_response(400)

    assert %{"errors" => %{"body" => ["has a duplicate key"]}} =
             ctx.sk_conn
             |> put_json(
               rp_path(slug),
               ~s({"previous_version": 0, "policy": {"format": "review-policy/1"}, "policy": {}})
             )
             |> json_response(422)

    assert ctx.sk_conn
           |> put_json(
             rp_path(slug),
             ~s({"previous_version": 0.5, "policy": {"format": "review-policy/1"}})
           )
           |> json_response(422)

    assert ctx.sk_conn
           |> put_req_header("content-type", "text/plain")
           |> put(rp_path(slug), "{}")
           |> json_response(415)

    assert ctx.sk_conn
           |> put_req_header("content-type", "application/json")
           |> put_req_header("content-encoding", "gzip")
           |> put(rp_path(slug), "{}")
           |> json_response(415)

    assert ctx.sk_conn
           |> put_req_header("content-type", "application/json")
           |> put_req_header("content-length", "262145")
           |> put(rp_path(slug), "{}")
           |> json_response(413)

    big =
      body(0, %{}, nil) |> Map.delete("note") |> Map.put("pad", String.duplicate("a", 262_200))

    assert ctx.sk_conn |> put_json(rp_path(slug), big) |> json_response(413)

    assert %{"errors" => %{"policy" => ["has an unknown field"]}} =
             ctx.sk_conn
             |> put_json(rp_path(slug), body(0, %{"rules" => []}))
             |> json_response(422)

    assert %{"errors" => %{"policy.scenarios.diff_only" => [_ | _]}} =
             ctx.sk_conn
             |> put_json(rp_path(slug), body(0, %{"scenarios" => %{"diff_only" => "blocked"}}))
             |> json_response(422)

    assert ReviewPolicies.current(ctx.project).version == 0

    assert %{
             "data" => %{
               "version" => 1,
               "policy" => %{"scenarios" => %{"diff_only" => "weakening"}}
             }
           } =
             ctx.sk_conn
             |> put_json(rp_path(slug), body(0, %{"scenarios" => %{"diff_only" => "weakening"}}))
             |> json_response(201)
  end

  test "every version object lists builtin_paths outside policy and effective", ctx do
    slug = ctx.project.slug
    builtin = [%{"glob" => "goodflows.toml", "outcome" => "needs_review"}]

    v0 = ctx.sk_conn |> get(rp_path(slug)) |> json_response(200)
    assert_schema(v0, "ReviewPolicyResponse", ApiSpec.spec())
    assert v0["data"]["builtin_paths"] == builtin
    assert v0["data"]["effective"]["paths"] == []

    own = [%{"glob" => "goodflows.toml", "outcome" => "blocked"}]

    created =
      ctx.sk_conn |> put_json(rp_path(slug), body(0, %{"paths" => own})) |> json_response(201)

    assert created["data"]["policy"]["paths"] == own
    assert created["data"]["effective"]["paths"] == own
    assert created["data"]["builtin_paths"] == builtin

    list = ctx.pk_conn |> get(rp_path(slug, "/versions")) |> json_response(200)
    assert_schema(list, "ReviewPolicyVersionListResponse", ApiSpec.spec())
    assert Enum.all?(list["data"], &(&1["builtin_paths"] == builtin))

    schemas = ctx.sk_conn |> get("/api/v1/openapi") |> json_response(200)

    description =
      schemas["components"]["schemas"]["ReviewPolicyVersion"]["properties"]["builtin_paths"][
        "description"
      ]

    assert description =~ "replaces a built-in entry"

    # Additive: a response from a server without the field still matches.
    refute "builtin_paths" in schemas["components"]["schemas"]["ReviewPolicyVersion"]["required"]
    old = Map.update!(v0, "data", &Map.delete(&1, "builtin_paths"))
    assert_schema(old, "ReviewPolicyResponse", ApiSpec.spec())
  end

  describe "builtin_ignore_paths" do
    @builtin ["goodflows/specs/**/*.md", "goodflows/changes/**/*.md"]

    defp refute_builtin_in(document) do
      for glob <- @builtin, do: refute(Jason.encode!(document) =~ glob)
    end

    test "every version object lists them, outside policy and effective", ctx do
      slug = ctx.project.slug

      v0 = ctx.sk_conn |> get(rp_path(slug)) |> json_response(200)
      assert_schema(v0, "ReviewPolicyResponse", ApiSpec.spec())
      assert v0["data"]["builtin_ignore_paths"] == @builtin
      assert v0["data"]["effective"]["evidence"]["ignore_paths"] == ["docs/**", "**/*.md"]
      refute_builtin_in(v0["data"]["policy"])
      refute_builtin_in(v0["data"]["effective"])

      shown_v0 = ctx.sk_conn |> get(rp_path(slug, "/versions/0")) |> json_response(200)
      assert shown_v0["data"]["builtin_ignore_paths"] == @builtin

      written = body(0, %{"evidence" => %{"ignore_paths" => ["docs/**"]}})
      created = ctx.sk_conn |> put_json(rp_path(slug), written) |> json_response(201)
      assert created["data"]["builtin_ignore_paths"] == @builtin

      current = ctx.sk_conn |> get(rp_path(slug)) |> json_response(200)
      assert_schema(current, "ReviewPolicyResponse", ApiSpec.spec())
      assert current["data"]["version"] == 1
      assert current["data"]["builtin_ignore_paths"] == @builtin
      assert current["data"]["policy"]["evidence"]["ignore_paths"] == ["docs/**"]
      assert current["data"]["effective"]["evidence"]["ignore_paths"] == ["docs/**"]
      refute_builtin_in(current["data"]["policy"])
      refute_builtin_in(current["data"]["effective"])

      _ = ctx.sk_conn |> put_json(rp_path(slug), body(1)) |> json_response(201)

      list = ctx.pk_conn |> get(rp_path(slug, "/versions")) |> json_response(200)
      assert_schema(list, "ReviewPolicyVersionListResponse", ApiSpec.spec())
      assert [_, _] = list["data"]
      assert Enum.all?(list["data"], &(&1["builtin_ignore_paths"] == @builtin))
    end

    test "the OpenAPI document says ignored paths also decide whether answers carry", ctx do
      schemas = ctx.sk_conn |> get("/api/v1/openapi") |> json_response(200)
      schemas = schemas["components"]["schemas"]

      evidence =
        schemas["ReviewPolicyDocument"]["properties"]["evidence"]["properties"]["ignore_paths"]

      builtin = schemas["ReviewPolicyVersion"]["properties"]["builtin_ignore_paths"]

      assert evidence["description"] =~ "review answers carry"
      assert builtin["description"] =~ "review answers carry"
    end

    test "a policy may also list them, and they do not count toward the 100-glob limit", ctx do
      slug = ctx.project.slug
      globs = Enum.map(1..98, &"docs/#{&1}/**") ++ @builtin

      created =
        ctx.sk_conn
        |> put_json(rp_path(slug), body(0, %{"evidence" => %{"ignore_paths" => globs}}))
        |> json_response(201)

      assert created["data"]["effective"]["evidence"]["ignore_paths"] == globs
      assert created["data"]["builtin_ignore_paths"] == @builtin

      hundred = Enum.map(1..100, &"docs/#{&1}/**")

      _ =
        ctx.sk_conn
        |> put_json(rp_path(slug), body(1, %{"evidence" => %{"ignore_paths" => hundred}}))
        |> json_response(201)

      ignore = ReviewPolicies.compiled(ctx.project.id).ignore
      assert length(ignore) == 102

      assert GoodFlows.FeatureIndex.ignored?(
               %{"path" => "goodflows/changes/add-login/change.md"},
               ignore
             )
    end
  end

  describe "coverage.ignore_paths" do
    test "is the default list at version 0, stored when written and listed as active", ctx do
      slug = ctx.project.slug

      v0 = ctx.sk_conn |> get(rp_path(slug)) |> json_response(200)
      assert v0["data"]["version"] == 0
      assert v0["data"]["effective"]["coverage"]["unmapped_areas"] == "ignore"

      assert v0["data"]["effective"]["coverage"]["ignore_paths"] ==
               ~w(**/*.md **/*.txt **/*.toml **/*.yaml **/*.yml **/*.ini **/*.cfg **/*.conf goodflows/changes/**)

      setup = %{
        "evidence" => %{"required_workflows" => ["ci"]},
        "coverage" => %{"unmapped_areas" => "needs_review", "ignore_paths" => ["app/config/**"]}
      }

      created = ctx.sk_conn |> put_json(rp_path(slug), body(0, setup)) |> json_response(201)
      assert_schema(created, "ReviewPolicyResponse", ApiSpec.spec())
      assert "coverage.ignore_paths" in created["data"]["active_settings"]

      current = ctx.sk_conn |> get(rp_path(slug)) |> json_response(200)
      assert current["data"]["version"] == 1
      assert current["data"]["effective"]["coverage"]["ignore_paths"] == ["app/config/**"]

      assert current["data"]["effective"]["evidence"]["ignore_paths"] ==
               ["docs/**", "**/*.md"]
    end

    test "an invalid value is refused with 422 on that key and nothing is stored", ctx do
      slug = ctx.project.slug
      put = &(ctx.sk_conn |> put_json(rp_path(slug), body(0, %{"coverage" => &1})))

      assert %{"errors" => %{"policy.coverage.ignore_paths" => [_ | _]}} =
               put.(%{"ignore_paths" => "app/config/**"}) |> json_response(422)

      too_many = Enum.map(1..101, &"app/config/#{&1}/**")

      assert %{"errors" => %{"policy.coverage.ignore_paths" => [_ | _]}} =
               put.(%{"ignore_paths" => too_many}) |> json_response(422)

      assert %{"errors" => %{"policy.coverage.ignore_paths[0]" => [brace]}} =
               put.(%{"ignore_paths" => ["app/{config,priv}/**"]}) |> json_response(422)

      assert brace == "must not contain [ ] { } or \\; write each alternative as its own glob"

      assert %{"errors" => %{"policy.coverage.ignore_paths[0]" => [star]}} =
               put.(%{"ignore_paths" => ["app/config**"]}) |> json_response(422)

      assert star ==
               "must use ** only as a whole path segment, such as a/**/b.ex; use * within a segment"

      assert ReviewPolicies.current(ctx.project).version == 0

      assert %{"data" => %{"version" => 1}} =
               put.(%{"ignore_paths" => Enum.take(too_many, 100)}) |> json_response(201)
    end
  end

  describe "evidence.required_jobs and strict_authorization" do
    test "reads report strict_authorization from the producer binding", ctx do
      {conn, _au} = admin_conn(ctx)
      slug = ctx.project.slug

      shown = ctx.pk_conn |> get(rp_path(slug)) |> json_response(200)
      assert_schema(shown, "ReviewPolicyResponse", ApiSpec.spec())
      assert shown["strict_authorization"] == "available"

      created = conn |> put_json(rp_path(slug), body()) |> json_response(201)
      assert created["strict_authorization"] == "available"

      for path <- [rp_path(slug, "/versions"), rp_path(slug, "/versions/1")] do
        assert ctx.sk_conn |> get(path) |> json_response(200) |> Map.get("strict_authorization") ==
                 "available"
      end

      listed = ctx.sk_conn |> get(rp_path(slug, "/versions")) |> json_response(200)
      assert_schema(listed, "ReviewPolicyVersionListResponse", ApiSpec.spec())

      refute Unbound.strict_available?()
    end

    test "required_jobs round-trips; a key set other than required_workflows is 422", ctx do
      {conn, _au} = admin_conn(ctx)
      slug = ctx.project.slug
      put = &(conn |> put_json(rp_path(slug), body(0, %{"evidence" => &1})))
      floors = %{"backend" => ["lint", "test"], "frontend" => ["build"]}

      for evidence <- [
            %{"required_workflows" => ["backend"], "required_jobs" => floors},
            %{"required_workflows" => ["backend", "frontend"], "required_jobs" => %{}},
            %{"required_jobs" => %{"backend" => ["test"]}}
          ] do
        assert %{"errors" => errors} = put.(evidence) |> json_response(422)
        assert Map.keys(errors) == ["policy.evidence.required_jobs"]
      end

      assert ReviewPolicies.current(ctx.project).version == 0

      evidence = %{"required_workflows" => ["backend", "frontend"], "required_jobs" => floors}
      created = put.(evidence) |> json_response(201)
      assert_schema(created, "ReviewPolicyResponse", ApiSpec.spec())
      assert created["data"]["policy"]["evidence"] == evidence
      assert created["data"]["effective"]["evidence"]["required_jobs"] == floors
      assert "evidence.required_jobs" in created["data"]["active_settings"]

      shown = ctx.sk_conn |> get(rp_path(slug)) |> json_response(200)
      assert shown["data"]["policy"]["evidence"] == evidence
    end

    test "the OpenAPI document describes required_jobs and strict_authorization", ctx do
      schemas =
        ctx.sk_conn
        |> get("/api/v1/openapi")
        |> json_response(200)
        |> get_in(["components", "schemas"])

      jobs =
        schemas["ReviewPolicyDocument"]["properties"]["evidence"]["properties"]["required_jobs"]

      assert jobs["additionalProperties"]["minItems"] == 1
      assert jobs["description"] =~ "required_workflows"

      for name <- ~w(ReviewPolicyResponse ReviewPolicyVersionListResponse) do
        assert "strict_authorization" in schemas[name]["required"]

        assert schemas[name]["properties"]["strict_authorization"]["enum"] ==
                 ["available", "unavailable"]
      end
    end
  end

  describe "review.carry" do
    test "QA 2: version 0 carries identical diffs only, and review.carry is active", ctx do
      data = ctx.sk_conn |> get(rp_path(ctx.project.slug)) |> json_response(200)
      assert_schema(data, "ReviewPolicyResponse", ApiSpec.spec())
      assert data["data"]["version"] == 0
      assert data["data"]["effective"]["review"] == %{"carry" => "identical_diff"}
      assert "review.carry" in data["data"]["active_settings"]
    end

    test "QA 6: unchanged_items is stored; any other value is 422 on policy.review.carry",
         ctx do
      slug = ctx.project.slug
      put = &(ctx.sk_conn |> put_json(rp_path(slug), body(0, %{"review" => &1})))

      for bad <- ["always", nil, true, ""] do
        assert %{"errors" => errors} = put.(%{"carry" => bad}) |> json_response(422)
        assert [message] = errors["policy.review.carry"]
        assert message =~ "identical_diff"
        assert message =~ "unchanged_items"
        assert Map.keys(errors) == ["policy.review.carry"]
      end

      assert %{"errors" => %{"policy.review" => ["has an unknown field"]}} =
               put.(%{"carry" => "unchanged_items", "mode" => "x"}) |> json_response(422)

      assert ReviewPolicies.current(ctx.project).version == 0

      created = put.(%{"carry" => "unchanged_items"}) |> json_response(201)
      assert_schema(created, "ReviewPolicyResponse", ApiSpec.spec())
      assert created["data"]["policy"]["review"] == %{"carry" => "unchanged_items"}
      assert created["data"]["effective"]["review"] == %{"carry" => "unchanged_items"}
      assert "review.carry" in created["data"]["active_settings"]

      partial =
        ctx.sk_conn
        |> put_json(rp_path(slug), body(1, %{"size" => %{"max_changed_files" => 10}}))
        |> json_response(201)

      assert partial["data"]["effective"]["review"] == %{"carry" => "identical_diff"}
    end

    test "the OpenAPI document describes review.carry", ctx do
      schemas = ctx.sk_conn |> get("/api/v1/openapi") |> json_response(200)
      review = schemas["components"]["schemas"]["ReviewPolicyDocument"]["properties"]["review"]
      carry = review["properties"]["carry"]
      assert carry["enum"] == ["identical_diff", "unchanged_items"]
      assert carry["description"] =~ "did not change"
      assert review["additionalProperties"] == false
    end
  end

  describe "code_review" do
    @code_review %{
      "required" => false,
      "failed_outcome" => "ignore",
      "max_failed" => 3,
      "cover_head" => false
    }
    @code_review_settings ~w(code_review.required code_review.failed_outcome
                             code_review.max_failed code_review.cover_head)

    defp put_code_review(ctx, section, previous \\ 0) do
      put_json(
        ctx.sk_conn,
        rp_path(ctx.project.slug),
        body(previous, %{"code_review" => section})
      )
    end

    test "QA 1: version 0 requires no review and ignores a failed one", ctx do
      data = ctx.sk_conn |> get(rp_path(ctx.project.slug)) |> json_response(200)
      assert_schema(data, "ReviewPolicyResponse", ApiSpec.spec())
      assert data["data"]["version"] == 0
      assert data["data"]["effective"]["code_review"] == @code_review
    end

    test "QA 2: an admin changes all four settings; omitted ones take their defaults", ctx do
      section = %{
        "required" => true,
        "failed_outcome" => "blocked",
        "max_failed" => 5,
        "cover_head" => true
      }

      created = ctx |> put_code_review(section) |> json_response(201)
      assert_schema(created, "ReviewPolicyResponse", ApiSpec.spec())
      assert created["data"]["policy"]["code_review"] == section
      assert created["data"]["effective"]["code_review"] == section
      assert @code_review_settings -- created["data"]["active_settings"] == []

      partial = ctx |> put_code_review(%{"required" => true}, 1) |> json_response(201)
      assert partial["data"]["policy"]["code_review"] == %{"required" => true}
      assert partial["data"]["effective"]["code_review"] == %{@code_review | "required" => true}
    end

    test "QA 2: any other value is 422 on its key and stores nothing", ctx do
      assert ctx |> put_code_review(%{"max_failed" => 1}) |> json_response(201)
      assert ctx |> put_code_review(%{"max_failed" => 10}, 1) |> json_response(201)

      for {key, bad, named} <- [
            {"max_failed", 0, "1 to 10"},
            {"max_failed", 11, "1 to 10"},
            {"failed_outcome", "pending", "ignore, needs_review or blocked"},
            {"required", "yes", "boolean"},
            {"cover_head", nil, "boolean"}
          ] do
        assert %{"errors" => errors} =
                 ctx |> put_code_review(%{key => bad}, 2) |> json_response(422)

        assert [{path, [message]}] = Map.to_list(errors)
        assert path == "policy.code_review.#{key}"
        assert message =~ named
      end

      assert %{"errors" => %{"policy.code_review" => ["has an unknown field"]}} =
               ctx |> put_code_review(%{"severity" => "p1"}, 2) |> json_response(422)

      assert ReviewPolicies.current(ctx.project).version == 2
    end

    test "the OpenAPI document describes the section", ctx do
      schemas = ctx.sk_conn |> get("/api/v1/openapi") |> json_response(200)

      section =
        schemas["components"]["schemas"]["ReviewPolicyDocument"]["properties"]["code_review"]

      assert section["additionalProperties"] == false

      assert %{
               "required" => %{"type" => "boolean"},
               "cover_head" => %{"type" => "boolean"},
               "failed_outcome" => %{"enum" => ["ignore", "needs_review", "blocked"]},
               "max_failed" => %{"type" => "integer", "minimum" => 1, "maximum" => 10}
             } = section["properties"]

      assert map_size(section["properties"]) == 4
      for {_key, setting} <- section["properties"], do: assert(setting["description"])
    end
  end

  describe "orchestrator" do
    @limits %{
      "approve_changes" => "two_way",
      "merge" => "two_way",
      "answer_questions" => "ordinary",
      "answer_reviews" => "ordinary"
    }
    @settings ~w(orchestrator.user_id orchestrator.approve_changes orchestrator.merge
                 orchestrator.answer_questions orchestrator.answer_reviews)

    setup ctx do
      bot = account_user_fixture(ctx.account, user_fixture(), :member)
      {conn, admin} = admin_conn(ctx)
      %{bot: bot, admin: admin, admin_conn: conn}
    end

    defp put_orchestrator(ctx, section, previous \\ 0) do
      put_json(
        ctx.admin_conn,
        rp_path(ctx.project.slug),
        body(previous, %{"orchestrator" => section})
      )
    end

    test "QA 1: version 0 has the default limits and no user_id", ctx do
      data = ctx.sk_conn |> get(rp_path(ctx.project.slug)) |> json_response(200)
      assert_schema(data, "ReviewPolicyResponse", ApiSpec.spec())
      assert data["data"]["version"] == 0
      assert data["data"]["effective"]["orchestrator"] == @limits
    end

    test "QA 1: an admin names a plain member; the limits take their defaults", ctx do
      section = %{"user_id" => ctx.bot.user_id}
      created = ctx |> put_orchestrator(section) |> json_response(201)
      assert_schema(created, "ReviewPolicyResponse", ApiSpec.spec())
      assert created["data"]["policy"]["orchestrator"] == section
      assert created["data"]["effective"]["orchestrator"] == Map.merge(@limits, section)
      assert @settings -- created["data"]["active_settings"] == []

      assert %{"errors" => %{"policy.orchestrator.merge" => [_]} = errors} =
               ctx |> put_orchestrator(%{"merge" => "ordinary"}, 1) |> json_response(422)

      assert map_size(errors) == 1

      assert %{"errors" => %{"policy.orchestrator" => ["has an unknown field"]}} =
               ctx |> put_orchestrator(%{"approve" => "any"}, 1) |> json_response(422)

      assert ReviewPolicies.current(ctx.project).version == 1
    end

    test "QA 1: a public key reads the limits and never the user_id", ctx do
      section = %{"user_id" => ctx.bot.user_id, "merge" => "any"}
      assert ctx |> put_orchestrator(section) |> json_response(201)

      for suffix <- ["", "/versions", "/versions/1"] do
        response = get(ctx.pk_conn, rp_path(ctx.project.slug, suffix))
        refute response(response, 200) =~ ctx.bot.user_id

        version = response |> json_response(200) |> Map.fetch!("data") |> List.wrap() |> hd()
        assert version["policy"]["orchestrator"] == %{"merge" => "any"}
        assert version["effective"]["orchestrator"] == %{@limits | "merge" => "any"}

        private = get(ctx.member_sk_conn, rp_path(ctx.project.slug, suffix))
        assert response(private, 200) =~ ctx.bot.user_id
      end
    end

    test "QA 2: an owner, an admin or anyone outside the account is refused", ctx do
      owner = GoodFlows.Repo.preload(ctx.sk_key, :account_user).account_user
      outsider = account_user_fixture(ctx.other_account, user_fixture(), :member)

      for bad <- [
            owner.user_id,
            ctx.admin.user_id,
            outsider.user_id,
            Ecto.UUID.generate(),
            "bot@example.com",
            "sixteen-bytes-id",
            "",
            nil,
            7
          ] do
        assert %{"errors" => errors} =
                 ctx |> put_orchestrator(%{"user_id" => bad}) |> json_response(422)

        assert [{"policy.orchestrator.user_id", [message]}] = Map.to_list(errors)
        if is_binary(bad) and bad != "", do: refute(message =~ bad)
      end

      # The member is checked before the version it replaces.
      assert %{"errors" => %{"policy.orchestrator.user_id" => [_]}} =
               ctx |> put_orchestrator(%{"user_id" => owner.user_id}, 5) |> json_response(422)

      assert ReviewPolicies.current(ctx.project).version == 0
    end

    test "an exact retry still returns the version after its member became an admin", ctx do
      section = %{"user_id" => ctx.bot.user_id}
      assert ctx |> put_orchestrator(section) |> json_response(201)
      {:ok, _promoted} = GoodFlows.Accounts.update_account_user_role(ctx.bot, :admin)

      assert %{"data" => %{"version" => 1}} =
               ctx |> put_orchestrator(section) |> json_response(200)

      assert %{"errors" => %{"policy.orchestrator.user_id" => [_]}} =
               ctx |> put_orchestrator(section, 1) |> json_response(422)

      assert ReviewPolicies.current(ctx.project).version == 1
    end

    test "the OpenAPI document describes the section", ctx do
      schemas = ctx.sk_conn |> get("/api/v1/openapi") |> json_response(200)

      section =
        schemas["components"]["schemas"]["ReviewPolicyDocument"]["properties"]["orchestrator"]

      assert section["additionalProperties"] == false
      properties = section["properties"]

      assert Enum.sort(Map.keys(properties)) ==
               ~w(answer_questions answer_reviews approve_changes merge user_id)

      assert properties["approve_changes"]["enum"] == ~w(none small_two_way two_way any)
      assert properties["merge"]["enum"] == ~w(none two_way any)
      assert properties["answer_questions"]["enum"] == ~w(none ordinary any)
      assert properties["answer_reviews"]["enum"] == ~w(none ordinary any)
    end
  end
end
