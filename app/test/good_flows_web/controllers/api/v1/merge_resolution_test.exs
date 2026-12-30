defmodule GoodFlowsWeb.Api.V1.MergeResolutionTest do
  @moduledoc """
  The merge-coordination rules for a conflict resolution a lease holder
  reports: the resolution route, when a resolution applies, the
  `merge_conflict_resolved` and merge-result workflow reasons, the
  heartbeat that releases a lease whose verdict needs review, and the
  merge-result runs that count while a resolution applies.
  """
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.GradingFixtures
  import GoodFlows.MergeFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Caches.Keys
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.MergeLeases.{Lease, Resolution}
  alias GoodFlows.Repo
  alias GoodFlowsWeb.ApiSpec

  @migration "app/priv/repo/migrations/1_x.exs"
  @plain "app/lib/y.ex"
  @patch sha(77)
  @m sha(900)

  setup :api_setup

  setup ctx do
    project = project_fixture(ctx.account)
    slug = project.slug

    policy!(ctx.sk_conn, slug, %{
      "paths" => [%{"glob" => "app/priv/repo/**", "outcome" => "needs_review"}],
      "evidence" => %{"required_workflows" => ["ci"]}
    })

    %{project: project, slug: slug}
  end

  defp ready!(ctx, head \\ sha(1), opts \\ []) do
    number = mergeable!(ctx.sk_conn, ctx.slug, head, opts)
    ci!(ctx, head, "passed")
    assert verdict(ctx.sk_conn, ctx.slug, number)["state"] == "mergeable"
    number
  end

  defp ci!(ctx, commit, outcome, opts \\ []) do
    ctx.sk_conn
    |> post_json(
      "/api/v1/projects/#{ctx.slug}/workflow-runs",
      run_document(commit, outcome, opts)
    )
    |> json_response(201)
  end

  defp report(conn, slug, lease_id, body),
    do: put_json(conn, lease_path(slug, lease_id, "/resolution"), body)

  defp body(paths, opts \\ []) do
    %{
      "commit" => Keyword.get(opts, :commit, @m),
      "paths" => paths,
      "patch_id" => Keyword.get(opts, :patch_id, @patch)
    }
  end

  defp report!(ctx, lease_id, paths, opts \\ []) do
    ctx.sk_conn
    |> report(ctx.slug, lease_id, body(paths, opts))
    |> json_response(200)
    |> Map.fetch!("data")
  end

  defp resolved(verdict), do: reasons(verdict, "merge_conflict_resolved")

  defp v(ctx, number), do: verdict(ctx.sk_conn, ctx.slug, number)

  defp ck_conn(ctx) do
    owner = Repo.preload(ctx.sk_key, :account_user).account_user
    {:ok, {_key, ck}} = Keys.mint(owner, ctx.project, %{"access" => "read_write"})
    api_conn(ck)
  end

  defp resolution_count, do: Repo.aggregate(Resolution, :count)

  defp feed(ctx, type),
    do:
      Enum.filter(events(ctx.sk_conn, ctx.slug, %{"limit" => 200})["data"], &(&1["type"] == type))

  describe "reporting a resolution" do
    test "stores the report under an active lease and answers an equal report unchanged", ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))

      data = report!(ctx, lease["id"], ["app/lib/x.ex"])

      assert %{
               "lease_id" => lease_id,
               "change_request" => ^number,
               "head" => head,
               "base" => base,
               "commit" => @m,
               "paths" => ["app/lib/x.ex"],
               "patch_id" => @patch,
               "reported_at" => reported_at
             } = data

      assert lease_id == lease["id"] and head == sha(1) and base == sha(200)
      assert is_binary(reported_at)

      assert report!(ctx, lease["id"], ["app/lib/x.ex"]) == data
      assert resolution_count() == 1
    end

    test "paths compare as a set and come back sorted; another report replaces the stored one",
         ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))

      first = report!(ctx, lease["id"], ["b.ex", "a.ex"])
      assert first["paths"] == ["a.ex", "b.ex"]
      assert report!(ctx, lease["id"], ["a.ex", "b.ex"])["reported_at"] == first["reported_at"]

      second = report!(ctx, lease["id"], ["a.ex"], patch_id: nil)
      assert second["patch_id"] == nil
      assert second["paths"] == ["a.ex"]
      assert second["reported_at"] != first["reported_at"]
      assert [%Resolution{patch_id: nil, paths: ["a.ex"]}] = Repo.all(Resolution)
    end

    test "an unknown key, empty or invalid paths and malformed SHAs are 422 without echoes",
         ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))

      secret = "s3cr3t-value"

      cases = [
        {Map.put(body(["a.ex"]), "note", secret), "note"},
        {Map.put(body(["a.ex"]), "a.b-" <> secret, "x"), "body"},
        {Map.put(body(["a.ex"]), "bad key!", secret), "body"},
        {Map.put(body(["a.ex"]), String.duplicate("k", 65), secret), "body"},
        {Map.put(body(["a.ex"]), String.duplicate("k", 64), secret), String.duplicate("k", 64)},
        {body([]), "paths"},
        {body(["a.ex", "a.ex"]), "paths"},
        {body(["/etc/" <> secret]), "paths[0]"},
        {body(["a\u0001" <> secret]), "paths[0]"},
        {body(["a\u007F" <> secret]), "paths[0]"},
        {body(["a\u0085" <> secret]), "paths[0]"},
        {body(["a\u009F" <> secret]), "paths[0]"},
        {body([String.duplicate("a", 4097)]), "paths[0]"},
        {body(["a.ex"], commit: "main-" <> secret), "commit"},
        {body(["a.ex"], patch_id: secret), "patch_id"},
        {Map.delete(body(["a.ex"]), "patch_id"), "patch_id"},
        {Map.delete(body(["a.ex"]), "commit"), "commit"},
        {body(Enum.map(1..10_001, &"p#{&1}")), "paths"}
      ]

      for {bad, key} <- cases do
        conn = report(ctx.sk_conn, ctx.slug, lease["id"], bad)
        assert %{"errors" => errors} = json_response(conn, 422)
        assert Map.has_key?(errors, key), "expected an error on #{key}, got #{inspect(errors)}"
        refute conn.resp_body =~ secret
      end

      assert %{"errors" => %{"note" => [message]} = errors} =
               ctx.sk_conn
               |> report(ctx.slug, lease["id"], Map.put(body(["a.ex"]), "note", "x"))
               |> json_response(422)

      assert map_size(errors) == 1
      assert message =~ "send only commit, paths and patch_id"

      assert report!(ctx, lease["id"], Enum.map(1..10_000, &"p#{&1}"))["paths"] |> length() ==
               10_000

      assert resolution_count() == 1
    end

    test "a body larger than the Git facts body limit is 413 and stores nothing", ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      huge = Jason.encode!(body([String.duplicate("a", 16 * 1024 * 1024)]))

      assert %{"errors" => %{"detail" => _}} =
               ctx.sk_conn
               |> report(ctx.slug, lease["id"], huge)
               |> json_response(413)

      assert resolution_count() == 0
    end

    test "a public, cache, revoked or missing key cannot report; another member's key can",
         ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))

      for {conn, status} <- [{ctx.pk_conn, 403}, {ck_conn(ctx), 403}, {build_conn(), 401}] do
        assert conn |> report(ctx.slug, lease["id"], body(["a.ex"])) |> json_response(status)
      end

      assert ctx.other_conn
             |> report(ctx.slug, lease["id"], body(["a.ex"]))
             |> json_response(404)

      assert resolution_count() == 0

      assert ctx.member_sk_conn
             |> report(ctx.slug, lease["id"], body(["a.ex"]))
             |> json_response(200)
    end

    test "a released, expired or unknown lease is lease_not_active", ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      assert ctx.sk_conn |> release(ctx.slug, lease["id"]) |> response(204)

      assert %{"errors" => %{"error" => "lease_not_active"}} =
               ctx.sk_conn |> report(ctx.slug, lease["id"], body(["a.ex"])) |> json_response(409)

      second = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      at = DateTime.add(DateTime.utc_now(), -30, :second)

      {1, _} =
        Repo.update_all(from(l in Lease, where: l.id == ^second["id"]), set: [expires_at: at])

      for id <- [second["id"], Ecto.UUID.generate(), "not-a-uuid"] do
        assert %{"errors" => %{"error" => "lease_not_active", "detail" => detail}} =
                 ctx.sk_conn |> report(ctx.slug, id, body(["a.ex"])) |> json_response(409)

        assert detail =~ "acquire a new lease, merge again and report the resolution under it"
      end

      assert %{"errors" => %{"detail" => "The lease is unknown, released or expired"}} =
               ctx.sk_conn |> heartbeat(ctx.slug, lease["id"]) |> json_response(409)

      assert resolution_count() == 0
    end

    test "a lease whose head is no longer the change request's head is stale_head", ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      facts!(ctx.sk_conn, ctx.slug, number, sha(2))

      assert %{"errors" => %{"error" => "stale_head", "head" => head, "detail" => detail}} =
               ctx.sk_conn |> report(ctx.slug, lease["id"], body(["a.ex"])) |> json_response(409)

      assert head == sha(2)
      assert detail =~ "acquire a lease at the current head, then report the resolution again"

      assert resolution_count() == 0
    end
  end

  describe "the merge_resolution_reported event" do
    test "is recorded once per new or changed resolution, with the lease's number and key",
         ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      lease_id = lease["id"]
      key_id = ctx.sk_key.id

      report!(ctx, lease_id, ["b.ex", "a.ex", "c.ex"])
      report!(ctx, lease_id, ["a.ex", "b.ex", "c.ex"])

      assert [event] = feed(ctx, "merge_resolution_reported")

      assert %{
               "number" => ^number,
               "actor" => %{"key_id" => ^key_id, "channel" => "cli", "user_id" => user_id},
               "data" => data
             } = event

      assert is_binary(user_id)

      assert data == %{
               "lease_id" => lease_id,
               "target_branch" => "main",
               "base" => sha(200),
               "commit" => @m,
               "path_count" => 3
             }

      report!(ctx, lease_id, ["a.ex"], commit: sha(901))

      assert [_, %{"number" => ^number, "data" => changed}] =
               feed(ctx, "merge_resolution_reported")

      assert changed["commit"] == sha(901) and changed["path_count"] == 1
    end

    test "is not recorded for a refused report", ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))

      assert ctx.pk_conn |> report(ctx.slug, lease["id"], body(["a.ex"])) |> json_response(403)

      assert ctx.sk_conn
             |> report(ctx.slug, lease["id"], Map.put(body(["a.ex"]), "note", "x"))
             |> json_response(422)

      facts!(ctx.sk_conn, ctx.slug, number, sha(2))

      assert ctx.sk_conn |> report(ctx.slug, lease["id"], body(["a.ex"])) |> json_response(409)

      assert feed(ctx, "merge_resolution_reported") == []
    end
  end

  describe "resolved paths that match a review-gated glob" do
    test "add one needs_review reason per glob with the key and the matched paths", ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@plain, @migration])

      verdict = v(ctx, number)

      assert [
               %{
                 "outcome" => "needs_review",
                 "subject" => ["app/priv/repo/**", @patch, @migration]
               }
             ] = resolved(verdict)

      refute Enum.any?(verdict["reasons"], &(@plain in &1["subject"]))
    end

    test "include the built-in goodflows.toml entry under a policy that does not list it",
         ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@plain, "goodflows.toml"])

      assert [%{"outcome" => "needs_review", "subject" => subject}] = resolved(v(ctx, number))
      assert subject == ["goodflows.toml", @patch, "goodflows.toml"]
    end

    test "take the outcome of the policy entry and skip ignore entries", ctx do
      policy!(
        ctx.sk_conn,
        ctx.slug,
        %{
          "paths" => [
            %{"glob" => "app/priv/repo/**", "outcome" => "blocked"},
            %{"glob" => "app/lib/**", "outcome" => "ignore"}
          ],
          "evidence" => %{"required_workflows" => ["ci"]}
        },
        1
      )

      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@plain, @migration], patch_id: nil)

      assert [%{"outcome" => "blocked", "subject" => subject}] = resolved(v(ctx, number))
      assert subject == ["app/priv/repo/**", "commit:" <> @m, @migration]
    end

    test "add to path_match on the same glob", ctx do
      number = mergeable!(ctx.sk_conn, ctx.slug, sha(1), files: [file(@migration)])
      ci!(ctx, sha(1), "passed")
      sensitive = item!(packet(ctx.sk_conn, ctx.slug, number), "sensitive_path")

      ctx.sk_conn
      |> answer(ctx.slug, number, sensitive["id"], %{"head" => sha(1), "answer" => "approve"})
      |> json_response(201)

      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@migration])

      verdict = v(ctx, number)
      assert [%{"subject" => ["app/priv/repo/**", @migration]}] = reasons(verdict, "path_match")
      assert [%{"subject" => ["app/priv/repo/**", @patch, @migration]}] = resolved(verdict)
    end

    test "make a packet item an approval clears", ctx do
      number = ready!(ctx)
      ci!(ctx, @m, "passed")
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@plain, @migration])

      assert v(ctx, number)["state"] == "needs_review"
      item = item!(packet(ctx.sk_conn, ctx.slug, number), "merge_conflict_resolved")
      assert item["answers"] == ["approve", "request_change"]

      assert %{
               "glob" => "app/priv/repo/**",
               "paths" => [@migration],
               "commit" => @m,
               "base" => base,
               "patch_id" => @patch
             } = item["data"]

      assert base == sha(200)

      answer(ctx.sk_conn, ctx.slug, number, item["id"], %{
        "head" => sha(1),
        "answer" => "approve"
      })
      |> json_response(201)

      assert v(ctx, number)["state"] == "mergeable"
    end
  end

  describe "resolved paths in a driven feature" do
    defp driven_checkout!(ctx) do
      policy!(
        ctx.sk_conn,
        ctx.slug,
        %{
          "evidence" => %{"required_workflows" => []},
          "coverage" => %{"unmapped_areas" => "ignore", "undriven_features" => "ignore"}
        },
        1
      )

      number = mergeable!(ctx.sk_conn, ctx.slug, sha(1), attrs: %{"change_id" => "add-export"})

      ctx.sk_conn
      |> post_json("/api/v1/projects/#{ctx.slug}/feature-index", %{
        "features" => [
          feature("checkout", ["app/lib/checkout/**"]),
          feature("billing", ["app/lib/billing/**"])
        ]
      })
      |> json_response(201)

      digest =
        ctx.sk_conn
        |> post_json(
          cr_path(ctx.slug, number, "/scenario-sets"),
          set_body(intent_fm("add-export"))
        )
        |> json_response(201)
        |> get_in(["data", "digest"])

      ctx.sk_conn
      |> post_json(
        "/api/v1/projects/#{ctx.slug}/verify-runs",
        run_doc(digest, "intent", sha(1), [result("S1"), result("S2")],
          features: [%{"id" => "checkout", "entry_point" => nil, "result" => "passed"}]
        )
      )
      |> json_response(201)

      assert v(ctx, number)["state"] == "mergeable"
      number
    end

    test "need review; a mapped feature no counted run drove does not", ctx do
      number = driven_checkout!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], ["app/lib/checkout/a.ex", "app/lib/billing/b.ex"])

      assert [%{"outcome" => "needs_review", "subject" => subject}] = resolved(v(ctx, number))
      assert subject == ["feature:checkout", @patch, "app/lib/checkout/a.ex"]

      item = item!(packet(ctx.sk_conn, ctx.slug, number), "merge_conflict_resolved")

      assert item["data"] == %{
               "id" => "checkout",
               "title" => "Feature checkout",
               "paths" => ["app/lib/checkout/a.ex"],
               "commit" => @m,
               "base" => sha(200),
               "patch_id" => @patch
             }
    end

    test "key on the merge commit when the patch ID is null", ctx do
      number = driven_checkout!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], ["app/lib/checkout/a.ex"], patch_id: nil)

      assert [%{"outcome" => "needs_review", "subject" => subject}] = resolved(v(ctx, number))
      assert subject == ["feature:checkout", "commit:" <> @m, "app/lib/checkout/a.ex"]
    end
  end

  test "the orchestrator answers a resolution in a driven feature, not one under a policy glob",
       ctx do
    number = driven_checkout!(ctx)
    bot = account_user_fixture(ctx.account, user_fixture(), :member)
    {_key, token} = api_key_fixture(bot, %{type: :private})

    limit! = fn value, previous ->
      settings = %{
        "coverage" => %{"unmapped_areas" => "ignore", "undriven_features" => "ignore"},
        "paths" => [%{"glob" => "app/lib/checkout/secret/**", "outcome" => "needs_review"}],
        "orchestrator" => %{"user_id" => bot.user_id, "answer_reviews" => value}
      }

      policy!(ctx.sk_conn, ctx.slug, settings, previous)
    end

    limit!.("ordinary", 2)
    lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))

    # The secret file raises both items, and goodflows.toml is a built-in glob.
    report!(ctx, lease["id"], ["app/lib/checkout/secret/a.ex", "goodflows.toml"])
    items = items(packet(ctx.sk_conn, ctx.slug, number), "merge_conflict_resolved")

    assert %{
             "feature:checkout" => feature,
             "app/lib/checkout/secret/**" => glob,
             "goodflows.toml" => builtin
           } = Map.new(items, &{hd(&1["subject"]), &1})

    approve = fn item ->
      body = %{"head" => sha(1), "answer" => "approve"}
      answer(api_conn(token), ctx.slug, number, item["id"], body)
    end

    for item <- [glob, builtin] do
      assert %{"errors" => %{"error" => "orchestrator_forbidden"}} =
               item |> approve.() |> json_response(403)
    end

    assert feature |> approve.() |> json_response(201)
    assert v(ctx, number)["review"]["cleared"] == 1

    limit!.("any", 3)
    for item <- [glob, builtin], do: assert(item |> approve.() |> json_response(201))
  end

  describe "a merge_conflict_resolved packet item" do
    test "has the glob, the matched paths and the resolution's commit, base and patch ID", ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@plain, @migration], patch_id: nil)

      packet = packet(ctx.sk_conn, ctx.slug, number)
      assert_schema(%{"data" => packet}, "ReviewPacketResponse", ApiSpec.spec())
      item = item!(packet, "merge_conflict_resolved")

      assert %{"rule" => "merge_conflict_resolved", "answer" => nil} = item
      assert item["subject"] == ["app/priv/repo/**", "commit:" <> @m, @migration]
      assert item["answers"] == ["approve", "request_change"]

      assert item["data"] == %{
               "glob" => "app/priv/repo/**",
               "paths" => [@migration],
               "commit" => @m,
               "base" => sha(200),
               "patch_id" => nil
             }
    end

    test "keeps the resolution's commit, base and patch ID after the merge", ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@migration])
      before = item!(packet(ctx.sk_conn, ctx.slug, number), "merge_conflict_resolved")

      merge!(ctx, number, sha(950), lease["id"])

      packet = packet(ctx.sk_conn, ctx.slug, number)
      assert_schema(%{"data" => packet}, "ReviewPacketResponse", ApiSpec.spec())
      item = item!(packet, "merge_conflict_resolved")

      assert item["data"] == before["data"]

      assert %{"commit" => @m, "base" => base, "patch_id" => @patch} = item["data"]
      assert base == sha(200)
    end
  end

  describe "an answer to a resolution item" do
    setup ctx do
      number = ready!(ctx)
      ci!(ctx, @m, "passed")
      %{number: number}
    end

    defp approve_item!(ctx, number) do
      item = item!(packet(ctx.sk_conn, ctx.slug, number), "merge_conflict_resolved")

      ctx.sk_conn
      |> answer(ctx.slug, number, item["id"], %{"head" => sha(1), "answer" => "approve"})
      |> json_response(201)

      item
    end

    test "keeps counting for the same patch ID at a newer base", ctx do
      lease = acquire!(ctx.sk_conn, ctx.slug, ctx.number, sha(1), sha(200))
      report!(ctx, lease["id"], [@migration])
      item = approve_item!(ctx, ctx.number)
      assert v(ctx, ctx.number)["state"] == "mergeable"
      assert ctx.sk_conn |> release(ctx.slug, lease["id"]) |> response(204)

      lease = acquire!(ctx.sk_conn, ctx.slug, ctx.number, sha(1), sha(300))
      report!(ctx, lease["id"], [@migration])

      again = item!(packet(ctx.sk_conn, ctx.slug, ctx.number), "merge_conflict_resolved")
      assert again["id"] == item["id"]
      assert v(ctx, ctx.number)["state"] == "mergeable"
    end

    test "does not count at a newer base when the patch ID is null", ctx do
      lease = acquire!(ctx.sk_conn, ctx.slug, ctx.number, sha(1), sha(200))
      report!(ctx, lease["id"], [@migration], patch_id: nil)
      item = approve_item!(ctx, ctx.number)
      assert ctx.sk_conn |> release(ctx.slug, lease["id"]) |> response(204)

      lease = acquire!(ctx.sk_conn, ctx.slug, ctx.number, sha(1), sha(300))
      ci!(ctx, sha(901), "passed")
      report!(ctx, lease["id"], [@migration], patch_id: nil, commit: sha(901))

      again = item!(packet(ctx.sk_conn, ctx.slug, ctx.number), "merge_conflict_resolved")
      assert again["id"] != item["id"]
      assert again["answer"] == nil
      assert v(ctx, ctx.number)["state"] == "needs_review"
    end

    test "does not count for another merge commit at the same head and base when the patch ID is null",
         ctx do
      lease = acquire!(ctx.sk_conn, ctx.slug, ctx.number, sha(1), sha(200))
      report!(ctx, lease["id"], [@migration], patch_id: nil)
      item = approve_item!(ctx, ctx.number)
      assert item["subject"] == ["app/priv/repo/**", "commit:" <> @m, @migration]
      assert v(ctx, ctx.number)["state"] == "mergeable"

      ci!(ctx, sha(901), "passed")
      report!(ctx, lease["id"], [@migration], patch_id: nil, commit: sha(901))

      again = item!(packet(ctx.sk_conn, ctx.slug, ctx.number), "merge_conflict_resolved")
      assert again["subject"] == ["app/priv/repo/**", "commit:" <> sha(901), @migration]
      assert again["id"] != item["id"]
      assert again["answer"] == nil
      assert v(ctx, ctx.number)["state"] == "needs_review"
    end
  end

  describe "required workflows on the resolved merge commit" do
    test "are missing, then failed, then cleared by a newer clean pass", ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@plain])

      verdict = v(ctx, number)
      assert verdict["state"] == "pending"

      assert [%{"outcome" => "pending", "subject" => ["ci"]}] =
               reasons(verdict, "merge_result_workflow_missing")

      ci!(ctx, @m, "cancelled", started_at: "2026-11-05T12:30:00Z")
      assert [_] = reasons(v(ctx, number), "merge_result_workflow_missing")

      ci!(ctx, @m, "passed", started_at: "2026-11-05T14:00:00Z", dirty: true)
      ci!(ctx, @m, "failed", started_at: "2026-11-05T13:00:00Z")
      verdict = v(ctx, number)
      assert verdict["state"] == "blocked"
      assert reasons(verdict, "merge_result_workflow_missing") == []

      assert [%{"outcome" => "blocked", "subject" => ["ci"]}] =
               reasons(verdict, "merge_result_workflow_failed")

      ci!(ctx, @m, "passed", started_at: "2026-11-05T14:00:00Z")
      verdict = v(ctx, number)
      assert reasons(verdict, "merge_result_workflow_missing") == []
      assert reasons(verdict, "merge_result_workflow_failed") == []
      assert verdict["state"] == "mergeable"
    end

    test "name acquiring the lease again as the next step once no lease is held", ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@plain])

      assert [%{"message" => held}] = reasons(v(ctx, number), "merge_result_workflow_missing")
      assert held =~ "Run it on that commit"

      assert ctx.sk_conn |> release(ctx.slug, lease["id"]) |> response(204)

      assert [%{"message" => released}] =
               reasons(v(ctx, number), "merge_result_workflow_missing")

      assert released =~
               "Acquire the merge lease again to merge afresh; " <>
                 "the resolution is dropped and must be reported again"

      refute released =~ "Run it on that commit"
    end

    test "name acquiring the lease again after a failure once no lease is held", ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@plain])
      ci!(ctx, @m, "failed")

      assert [%{"message" => held}] = reasons(v(ctx, number), "merge_result_workflow_failed")
      assert held =~ "Fix the resolution and report it again"
      refute held =~ "Acquire the merge lease again"

      assert ctx.sk_conn |> release(ctx.slug, lease["id"]) |> response(204)

      assert [%{"message" => released}] =
               reasons(v(ctx, number), "merge_result_workflow_failed")

      assert released =~
               "Acquire the merge lease again, fix the resolution in a new merge commit " <>
                 "and report it again"
    end

    test "recompute the verdict without recording workflow_run_stored for the change request",
         ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@plain])
      assert v(ctx, number)["state"] == "pending"

      ci!(ctx, @m, "passed")
      assert v(ctx, number)["state"] == "mergeable"

      assert [%{"number" => ^number, "data" => %{"commit" => commit}}] =
               feed(ctx, "workflow_run_stored")

      assert commit == sha(1)
    end

    test "fire for no change request without a resolution, whether or not the base moved",
         ctx do
      number = ready!(ctx)
      acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      verdict = v(ctx, number)
      assert verdict["state"] == "mergeable"
      assert reasons(verdict, "merge_result_workflow_missing") == []
    end
  end

  describe "a heartbeat" do
    test "extends a lease while the verdict is pending or blocked", ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@plain])
      assert v(ctx, number)["state"] == "pending"

      first = Repo.get!(Lease, lease["id"]).expires_at

      assert %{"data" => %{"expires_at" => _}} =
               ctx.sk_conn |> heartbeat(ctx.slug, lease["id"]) |> json_response(200)

      assert DateTime.after?(Repo.get!(Lease, lease["id"]).expires_at, first)

      ci!(ctx, @m, "failed")
      assert v(ctx, number)["state"] == "blocked"
      assert ctx.sk_conn |> heartbeat(ctx.slug, lease["id"]) |> json_response(200)
      assert Repo.get!(Lease, lease["id"]).state == "active"
    end

    test "while the verdict needs review releases the lease and frees the slot", ctx do
      number = ready!(ctx)
      other = ready!(ctx, sha(2))
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@migration])
      ci!(ctx, @m, "passed")

      verdict = v(ctx, number)
      assert verdict["state"] == "needs_review"
      assert rules(verdict) == ["merge_conflict_resolved"]

      assert %{"errors" => %{"error" => "needs_review", "detail" => detail}} =
               ctx.sk_conn |> heartbeat(ctx.slug, lease["id"]) |> json_response(409)

      assert detail =~ "acquire"

      assert %Lease{state: "released", release_reason: "needs_review"} =
               Repo.get!(Lease, lease["id"])

      assert [%{"number" => ^number, "data" => data}] = feed(ctx, "lease_released")

      assert data["release_reason"] == "needs_review"
      assert data["lease_id"] == lease["id"]

      assert resolved(v(ctx, number)) != []
      assert acquire(ctx.sk_conn, ctx.slug, other, sha(2), sha(200)) |> json_response(201)
    end

    test "on a released or expired lease while the verdict needs review is lease_not_active",
         ctx do
      number = ready!(ctx)
      other = ready!(ctx, sha(2))

      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@migration])
      ci!(ctx, @m, "passed")
      assert ctx.sk_conn |> release(ctx.slug, lease["id"]) |> response(204)
      assert v(ctx, number)["state"] == "needs_review"
      released = Repo.get!(Lease, lease["id"])

      assert %{"errors" => %{"error" => "lease_not_active"}} =
               ctx.sk_conn |> heartbeat(ctx.slug, lease["id"]) |> json_response(409)

      assert Repo.get!(Lease, lease["id"]) == released
      assert [%{"data" => %{"release_reason" => "released"}}] = feed(ctx, "lease_released")

      lease = acquire!(ctx.sk_conn, ctx.slug, other, sha(2), sha(200))
      report!(ctx, lease["id"], [@migration], commit: sha(902))
      ci!(ctx, sha(902), "passed")
      assert v(ctx, other)["state"] == "needs_review"

      past = DateTime.add(DateTime.utc_now(), -60, :second)
      Repo.update_all(from(l in Lease, where: l.id == ^lease["id"]), set: [expires_at: past])
      expired = Repo.get!(Lease, lease["id"])

      assert %{"errors" => %{"error" => "lease_not_active"}} =
               ctx.sk_conn |> heartbeat(ctx.slug, lease["id"]) |> json_response(409)

      assert Repo.get!(Lease, lease["id"]) == expired
      assert [_] = feed(ctx, "lease_released")
    end
  end

  describe "a resolution stops applying" do
    setup ctx do
      number = ready!(ctx)
      ci!(ctx, @m, "passed")
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@migration])
      %{number: number, lease: lease}
    end

    test "not on a release, but on the next acquire, a retarget or a new head", ctx do
      %{number: number} = ctx
      assert ctx.sk_conn |> release(ctx.slug, ctx.lease["id"]) |> response(204)
      assert [_] = resolved(v(ctx, number))

      item = item!(packet(ctx.sk_conn, ctx.slug, number), "merge_conflict_resolved")

      ctx.sk_conn
      |> answer(ctx.slug, number, item["id"], %{
        "head" => sha(1),
        "answer" => "request_change",
        "note" => "Keep both columns"
      })
      |> json_response(201)

      assert v(ctx, number)["state"] == "blocked"

      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      verdict = v(ctx, number)
      assert resolved(verdict) == []
      assert reasons(verdict, "merge_result_workflow_missing") == []
      assert verdict["state"] == "mergeable"

      report!(ctx, lease["id"], [@migration], patch_id: sha(78))
      [new_item] = items(packet(ctx.sk_conn, ctx.slug, number), "merge_conflict_resolved")
      assert sha(78) in new_item["subject"]
      assert new_item["id"] != item["id"]
      assert new_item["answer"] == nil

      assert ctx.sk_conn |> release(ctx.slug, lease["id"]) |> response(204)
      assert ctx.sk_conn |> retarget(ctx.slug, number, "release/2") |> json_response(200)
      assert resolved(v(ctx, number)) == []
      assert ctx.sk_conn |> retarget(ctx.slug, number, "main") |> json_response(200)
      assert resolved(v(ctx, number)) == []
      assert resolution_count() == 0

      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@migration])
      assert [_] = resolved(v(ctx, number))
      facts!(ctx.sk_conn, ctx.slug, number, sha(2))
      assert resolved(v(ctx, number)) == []
      facts!(ctx.sk_conn, ctx.slug, number, sha(1))
      assert resolved(v(ctx, number)) == []
    end

    test "on a close", ctx do
      assert ctx.sk_conn |> release(ctx.slug, ctx.lease["id"]) |> response(204)
      _ = ctx.sk_conn |> post(cr_path(ctx.slug, ctx.number, "/close")) |> json_response(200)
      _ = ctx.sk_conn |> post(cr_path(ctx.slug, ctx.number, "/reopen")) |> json_response(200)
      assert resolved(v(ctx, ctx.number)) == []
    end

    test "an acquire refused by the verdict without the resolution keeps it", ctx do
      assert ctx.sk_conn |> release(ctx.slug, ctx.lease["id"]) |> response(204)
      ci!(ctx, sha(1), "failed", started_at: "2026-11-05T13:00:00Z")

      assert %{"errors" => %{"error" => "not_mergeable", "state" => "blocked"}} =
               ctx.sk_conn
               |> acquire(ctx.slug, ctx.number, sha(1), sha(200))
               |> json_response(409)

      assert [_] = resolved(v(ctx, ctx.number))
      assert resolution_count() == 1
    end
  end

  describe "merge-result runs while a resolution applies" do
    setup ctx do
      policy!(ctx.sk_conn, ctx.slug, %{"evidence" => %{"required_workflows" => []}}, 1)
      number = graded_mergeable!(ctx.sk_conn, ctx.slug, sha(1))

      digest =
        ctx.sk_conn
        |> get(cr_path(ctx.slug, number, "/verdict"))
        |> json_response(200)
        |> get_in(["data", "scenarios", "intent", "digest"])

      %{number: number, digest: digest}
    end

    defp mr_run!(ctx, commit, finished_at) do
      ctx.sk_conn
      |> post_json(
        "/api/v1/projects/#{ctx.slug}/verify-runs",
        run_doc(ctx.digest, "intent", commit, [result("S1"), result("S2")],
          merge_result: %{"base" => sha(200), "commit" => commit},
          finished_at: finished_at
        )
      )
      |> json_response(201)
    end

    test "count only on the resolution's commit", ctx do
      lease = acquire!(ctx.sk_conn, ctx.slug, ctx.number, sha(1), sha(200))
      mr_run!(ctx, sha(901), "2026-11-20T10:00:00Z")
      assert reasons(v(ctx, ctx.number), "merge_result_ungraded") == []

      report!(ctx, lease["id"], [@plain], commit: sha(902))
      assert [_] = reasons(v(ctx, ctx.number), "merge_result_ungraded")

      mr_run!(ctx, sha(902), "2026-11-20T09:00:00Z")
      verdict = v(ctx, ctx.number)
      assert reasons(verdict, "merge_result_ungraded") == []
      assert verdict["state"] == "mergeable"
    end

    test "without a resolution only the existing merge-result check applies", ctx do
      acquire!(ctx.sk_conn, ctx.slug, ctx.number, sha(1), sha(200))
      verdict = v(ctx, ctx.number)
      assert rules(verdict) == ["merge_result_ungraded"]
    end
  end

  describe "the merge record" do
    defp shown_merge(ctx, number),
      do:
        ctx.sk_conn
        |> get(cr_path(ctx.slug, number))
        |> json_response(200)
        |> get_in(["data", "merge"])

    defp merge!(ctx, number, merged_commit, lease_id) do
      body =
        ctx.sk_conn
        |> merged(
          ctx.slug,
          number,
          merged_commit,
          if(lease_id, do: %{"lease_id" => lease_id}, else: %{})
        )
        |> json_response(200)

      assert_schema(body, "ChangeRequestResponse", ApiSpec.spec())
      body["data"]["merge"]
    end

    test "holds the resolution that applied at merge, even under another merged commit",
         ctx do
      number = ready!(ctx)
      ci!(ctx, @m, "passed")
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@plain, @migration])

      merge = merge!(ctx, number, sha(950), lease["id"])

      assert merge["conflict_resolved"] == true

      assert merge["resolution"] == %{
               "commit" => @m,
               "base" => sha(200),
               "paths" => Enum.sort([@plain, @migration]),
               "patch_id" => @patch
             }

      assert shown_merge(ctx, number) == merge
    end

    test "shows a public key the resolution without its paths", ctx do
      number = ready!(ctx)
      ci!(ctx, @m, "passed")
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@plain, @migration])
      merge = merge!(ctx, number, sha(950), lease["id"])

      shown = ctx.pk_conn |> get(cr_path(ctx.slug, number)) |> json_response(200)
      assert_schema(shown, "ChangeRequestResponse", ApiSpec.spec())

      listed =
        ctx.pk_conn
        |> get("/api/v1/projects/#{ctx.slug}/change-requests")
        |> json_response(200)

      assert_schema(listed, "ChangeRequestListResponse", ApiSpec.spec())
      assert [%{"merge" => listed_merge}] = listed["data"]

      for public <- [shown["data"]["merge"], listed_merge] do
        assert public["conflict_resolved"] == true

        assert public["resolution"] == %{
                 "commit" => @m,
                 "base" => sha(200),
                 "paths" => nil,
                 "patch_id" => @patch
               }
      end

      assert shown_merge(ctx, number)["resolution"]["paths"] == Enum.sort([@plain, @migration])
      assert shown_merge(ctx, number) == merge
    end

    test "is false with no resolution, and a later report cannot change it", ctx do
      number = ready!(ctx)
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))

      merge = merge!(ctx, number, sha(950), lease["id"])
      assert merge["conflict_resolved"] == false
      assert merge["resolution"] == nil

      assert ctx.sk_conn
             |> report(ctx.slug, lease["id"], body([@plain]))
             |> json_response(409)

      assert shown_merge(ctx, number) == merge
    end

    test "a released lease's resolution still applies; a released then reacquired one does not",
         ctx do
      number = ready!(ctx)
      ci!(ctx, @m, "passed")
      lease = acquire!(ctx.sk_conn, ctx.slug, number, sha(1), sha(200))
      report!(ctx, lease["id"], [@plain], patch_id: nil)
      assert ctx.sk_conn |> release(ctx.slug, lease["id"]) |> response(204)

      merge = merge!(ctx, number, @m, nil)
      assert merge["conflict_resolved"] == true
      assert merge["merged_without_lease"] == true
      assert merge["resolution"]["patch_id"] == nil
    end

    test "is null for a merge recorded before the fields existed", ctx do
      number = ready!(ctx)
      merge!(ctx, number, sha(950), nil)

      Repo.update_all(ChangeRequest, set: [merged_conflict_resolved: nil, merged_resolution: nil])

      body = ctx.sk_conn |> get(cr_path(ctx.slug, number)) |> json_response(200)
      assert_schema(body, "ChangeRequestResponse", ApiSpec.spec())
      assert %{"conflict_resolved" => nil, "resolution" => nil} = body["data"]["merge"]
    end
  end
end
