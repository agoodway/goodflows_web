defmodule GoodFlowsWeb.Api.V1.MergeQueueControllerTest do
  @moduledoc """
  The merge-coordination merge line: joining, reading and leaving it,
  queue priority on acquire, promotion when the slot opens, the turn
  deadline, and removal when a change request changes or misses its
  turn.
  """
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.CodeReviewFixtures, only: [code_review: 2, code_review!: 4]
  import GoodFlows.MergeFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Caches.Keys
  alias GoodFlows.MergeLeases
  alias GoodFlows.MergeLeases.{Lease, Resolution}
  alias GoodFlows.MergeQueue
  alias GoodFlows.MergeQueue.Entry
  alias GoodFlows.Repo
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx do
    project = project_fixture(ctx.account)
    %{project: project, slug: project.slug}
  end

  defp queue_path(slug, number), do: cr_path(slug, number, "/merge-queue")
  defp list_path(slug), do: "/api/v1/projects/#{slug}/merge-queue"

  defp join_queue(conn, slug, number, head, target \\ "main"),
    do: post_json(conn, queue_path(slug, number), %{"head" => head, "target_branch" => target})

  defp join!(ctx, number, head, status \\ 201) do
    body = ctx.sk_conn |> join_queue(ctx.slug, number, head) |> json_response(status)
    assert_schema(body, "MergeQueueEntryResponse", ApiSpec.spec())
    body["data"]
  end

  defp status!(ctx, number) do
    body = ctx.sk_conn |> get(queue_path(ctx.slug, number)) |> json_response(200)
    assert_schema(body, "MergeQueueEntryResponse", ApiSpec.spec())
    body["data"]
  end

  defp list!(ctx) do
    body = ctx.sk_conn |> get(list_path(ctx.slug)) |> json_response(200)
    assert_schema(body, "MergeQueueListResponse", ApiSpec.spec())
    body["data"]
  end

  defp leave!(ctx, number) do
    body = ctx.sk_conn |> delete(queue_path(ctx.slug, number)) |> json_response(200)
    assert_schema(body, "MergeQueueEntryResponse", ApiSpec.spec())
    body["data"]
  end

  defp acquire_with(conn, slug, number, head, extra),
    do:
      post_json(
        conn,
        cr_path(slug, number, "/merge-lease"),
        Map.merge(%{"head" => head, "base" => sha(0)}, extra)
      )

  defp conflict!(conn) do
    body = json_response(conn, 409)
    assert_schema(body, "CodedConflictResponse", ApiSpec.spec())
    body["errors"]
  end

  defp ck_conn(ctx) do
    owner = Repo.preload(ctx.sk_key, :account_user).account_user
    {:ok, {_key, ck}} = Keys.mint(owner, ctx.project, %{"access" => "read_write"})
    api_conn(ck)
  end

  defp entry!(entry_id), do: Repo.get!(Entry, entry_id)

  defp expire_turn!(entry_id) do
    at = DateTime.add(DateTime.utc_now(), -1, :second)
    {1, _} = Repo.update_all(from(e in Entry, where: e.id == ^entry_id), set: [claim_by: at])
    at
  end

  defp leases(number) do
    id =
      Repo.one!(
        from c in GoodFlows.ChangeRequests.ChangeRequest, where: c.number == ^number, select: c.id
      )

    Repo.all(from l in Lease, where: l.change_request_id == ^id)
  end

  describe "watching a branch fill up (scenario 1)" do
    setup ctx do
      a = mergeable!(ctx.sk_conn, ctx.slug, sha(1))
      b = mergeable!(ctx.sk_conn, ctx.slug, sha(2))
      c = mergeable!(ctx.sk_conn, ctx.slug, sha(3))
      %{a: a, b: b, c: c}
    end

    test "joins list in arrival order, waiting behind the holder", ctx do
      lease = acquire!(ctx.sk_conn, ctx.slug, ctx.a, sha(1), sha(0))

      first = join!(ctx, ctx.b, sha(2), 201)
      again = join!(ctx, ctx.b, sha(2), 200)
      assert again == first

      assert %{
               "change_request" => b,
               "head" => head,
               "target_branch" => "main",
               "position" => 1,
               "state" => "waiting",
               "claim_by" => nil
             } = first

      assert b == ctx.b and head == sha(2) and is_binary(first["entry_id"])

      join!(ctx, ctx.c, sha(3))

      assert [
               %{"change_request" => b, "position" => 1, "state" => "waiting", "claim_by" => nil},
               %{"change_request" => c, "position" => 2, "state" => "waiting", "claim_by" => nil}
             ] = list!(ctx)

      assert {b, c} == {ctx.b, ctx.c}

      retry = ctx.sk_conn |> acquire(ctx.slug, ctx.a, sha(1), sha(0)) |> json_response(200)
      assert retry["data"]["id"] == lease["id"]
      assert retry["data"]["expires_at"] == lease["expires_at"]

      assert %{"error" => "already_leased"} =
               ctx.sk_conn |> join_queue(ctx.slug, ctx.a, sha(1)) |> conflict!()

      assert ctx.pk_conn |> get(list_path(ctx.slug)) |> json_response(403)
      assert ck_conn(ctx) |> get(list_path(ctx.slug)) |> json_response(403)
      assert ctx.pk_conn |> join_queue(ctx.slug, ctx.b, sha(2)) |> json_response(403)
      assert build_conn() |> get(queue_path(ctx.slug, ctx.b)) |> json_response(401)
      assert ctx.sk_conn |> get(queue_path(ctx.slug, 999)) |> json_response(404)
      assert ctx.other_conn |> get(list_path(ctx.slug)) |> json_response(404)
    end

    test "leaving is idempotent and rejoining checks the head and target", ctx do
      acquire!(ctx.sk_conn, ctx.slug, ctx.a, sha(1), sha(0))
      join!(ctx, ctx.b, sha(2))
      join!(ctx, ctx.c, sha(3))

      assert leave!(ctx, ctx.b) == nil
      assert leave!(ctx, ctx.b) == nil
      assert status!(ctx, ctx.b) == nil

      assert Repo.all(from e in Entry, where: e.state == "removed", select: e.removal_reason) ==
               ["left"]

      stale = ctx.sk_conn |> join_queue(ctx.slug, ctx.b, sha(9)) |> conflict!()
      assert %{"error" => "stale_head", "detail" => detail} = stale
      assert detail =~ "report the current head, then join with it"
      refute Map.has_key?(stale, "head")

      assert %{"error" => "target_changed"} =
               ctx.sk_conn |> join_queue(ctx.slug, ctx.b, sha(2), "release/2") |> conflict!()

      assert [%{"change_request" => c, "position" => 1}] = list!(ctx)
      assert c == ctx.c
      assert Repo.aggregate(from(e in Entry, where: e.state in ~w(waiting ready)), :count) == 1
    end

    test "joining again is refused once the change request is no longer eligible", ctx do
      acquire!(ctx.sk_conn, ctx.slug, ctx.a, sha(1), sha(0))
      %{"entry_id" => entry_id} = join!(ctx, ctx.b, sha(2))
      policy!(ctx.sk_conn, ctx.slug, %{"evidence" => %{"required_workflows" => ["ci"]}})

      assert %{"error" => "not_mergeable", "state" => "pending"} =
               ctx.sk_conn |> join_queue(ctx.slug, ctx.b, sha(2)) |> conflict!()

      assert Repo.aggregate(Entry, :count) == 1
      assert %Entry{state: "removed", removal_reason: "ineligible"} = entry!(entry_id)
    end

    test "a join body takes exactly head and target_branch", ctx do
      for body <- [
            %{"head" => sha(2)},
            %{"head" => "main", "target_branch" => "main"},
            %{"head" => sha(2), "target_branch" => ""},
            %{"head" => sha(2), "target_branch" => "main", "extra" => 1}
          ] do
        assert ctx.sk_conn |> post_json(queue_path(ctx.slug, ctx.b), body) |> json_response(422)
      end

      assert Repo.aggregate(Entry, :count) == 0
    end

    test "a draft or unmergeable change request cannot join", ctx do
      draft = create_cr(ctx.sk_conn, ctx.slug)["number"]
      facts!(ctx.sk_conn, ctx.slug, draft, sha(5))

      assert %{"error" => "not_open", "detail" => detail} =
               ctx.sk_conn |> join_queue(ctx.slug, draft, sha(5)) |> conflict!()

      assert detail =~ "reopen it or mark it ready, then join"

      policy!(ctx.sk_conn, ctx.slug, %{
        "paths" => [%{"glob" => "app/priv/repo/migrations/**", "outcome" => "needs_review"}]
      })

      review =
        mergeable!(ctx.sk_conn, ctx.slug, sha(6), files: [file("app/priv/repo/migrations/x.exs")])

      assert %{"error" => "not_mergeable", "state" => "needs_review", "detail" => detail} =
               ctx.sk_conn |> join_queue(ctx.slug, review, sha(6)) |> conflict!()

      assert detail =~ "fix the reasons its verdict lists, then join"

      assert Repo.aggregate(Entry, :count) == 0
    end
  end

  describe "queue priority on acquire (scenario 2)" do
    setup ctx do
      a = mergeable!(ctx.sk_conn, ctx.slug, sha(1))
      b = mergeable!(ctx.sk_conn, ctx.slug, sha(2))
      c = mergeable!(ctx.sk_conn, ctx.slug, sha(3))
      d = mergeable!(ctx.sk_conn, ctx.slug, sha(4))
      %{a: a, b: b, c: c, d: d}
    end

    test "only the ready change request takes the slot a release opens", ctx do
      lease = acquire!(ctx.sk_conn, ctx.slug, ctx.a, sha(1), sha(0))
      join!(ctx, ctx.b, sha(2))
      join!(ctx, ctx.c, sha(3))

      errors = ctx.sk_conn |> acquire(ctx.slug, ctx.c, sha(3), sha(0)) |> conflict!()
      assert %{"error" => "slot_taken", "holder" => %{"change_request" => a}} = errors
      assert errors["detail"] =~ "join the merge line" and errors["detail"] =~ "merge-queue"
      assert a == ctx.a and errors["holder"]["expires_at"] == lease["expires_at"]
      refute Map.has_key?(errors, "id") or Map.has_key?(errors["holder"], "id")

      assert ctx.sk_conn |> release(ctx.slug, lease["id"]) |> response(204)

      assert %{"state" => "ready", "position" => 1, "claim_by" => claim_by} = status!(ctx, ctx.b)
      assert is_binary(claim_by)

      for {number, head} <- [{ctx.c, sha(3)}, {ctx.d, sha(4)}] do
        errors = ctx.sk_conn |> acquire(ctx.slug, number, head, sha(0)) |> conflict!()
        assert %{"error" => "slot_taken", "next_change_request" => next} = errors
        assert next == ctx.b
        refute Map.has_key?(errors, "holder")
      end

      assert %{"position" => 2, "detail" => queued} =
               ctx.sk_conn |> acquire(ctx.slug, ctx.c, sha(3), sha(0)) |> conflict!()

      assert queued =~ "merge_queue_ready" and not (queued =~ "join")

      unqueued = ctx.sk_conn |> acquire(ctx.slug, ctx.d, sha(4), sha(0)) |> conflict!()
      refute Map.has_key?(unqueued, "position")
      assert unqueued["detail"] =~ "join the line" and unqueued["detail"] =~ "/merge-queue"

      assert leases(ctx.c) == [] and leases(ctx.d) == []

      other =
        mergeable!(ctx.sk_conn, ctx.slug, sha(7),
          target: "release/2",
          attrs: %{"target_branch" => "release/2"}
        )

      assert acquire!(ctx.sk_conn, ctx.slug, other, sha(7), sha(0))

      entry_id = status!(ctx, ctx.b)["entry_id"]

      won =
        ctx.sk_conn
        |> acquire_with(ctx.slug, ctx.b, sha(2), %{"queue_entry" => entry_id})
        |> json_response(201)

      assert_schema(won, "MergeLeaseResponse", ApiSpec.spec())
      assert status!(ctx, ctx.b) == nil
      assert %Entry{state: "claimed", removal_reason: nil} = entry!(entry_id)
      assert [%{"change_request" => c, "position" => 1, "state" => "waiting"}] = list!(ctx)
      assert c == ctx.c

      assert ctx.sk_conn |> release(ctx.slug, won["data"]["id"]) |> response(204)
      assert %{"state" => "ready", "entry_id" => old} = status!(ctx, ctx.c)

      assert leave!(ctx, ctx.c) == nil
      assert %{"state" => "ready", "entry_id" => new} = join!(ctx, ctx.c, sha(3))
      assert new != old

      assert %{"error" => "stale_queue_entry"} =
               ctx.sk_conn
               |> acquire_with(ctx.slug, ctx.c, sha(3), %{"queue_entry" => old})
               |> conflict!()

      assert %{"state" => "ready", "entry_id" => ^new} = status!(ctx, ctx.c)
      assert leases(ctx.c) == []
    end

    test "queue_entry is refused for a waiting turn, an empty line or malformed input", ctx do
      lease = acquire!(ctx.sk_conn, ctx.slug, ctx.a, sha(1), sha(0))
      %{"entry_id" => waiting} = join!(ctx, ctx.b, sha(2))

      assert %{"error" => "stale_queue_entry"} =
               ctx.sk_conn
               |> acquire_with(ctx.slug, ctx.b, sha(2), %{"queue_entry" => waiting})
               |> conflict!()

      assert ctx.sk_conn |> release(ctx.slug, lease["id"]) |> response(204)
      assert leave!(ctx, ctx.b) == nil

      assert %{"error" => "stale_queue_entry"} =
               ctx.sk_conn
               |> acquire_with(ctx.slug, ctx.b, sha(2), %{"queue_entry" => waiting})
               |> conflict!()

      for value <- ["", nil, 7] do
        assert ctx.sk_conn
               |> acquire_with(ctx.slug, ctx.b, sha(2), %{"queue_entry" => value})
               |> json_response(422)
      end

      assert leases(ctx.b) == []
      assert acquire!(ctx.sk_conn, ctx.slug, ctx.b, sha(2), sha(0))
    end

    test "an unqueued acquire over an expired, unmarked lease is behind the line", ctx do
      lease = acquire!(ctx.sk_conn, ctx.slug, ctx.a, sha(1), sha(0))
      join!(ctx, ctx.b, sha(2))
      past = DateTime.add(DateTime.utc_now(), -5, :second)

      {1, _} =
        Repo.update_all(from(l in Lease, where: l.id == ^lease["id"]), set: [expires_at: past])

      errors = ctx.sk_conn |> acquire(ctx.slug, ctx.c, sha(3), sha(0)) |> conflict!()
      assert %{"error" => "slot_taken", "next_change_request" => next} = errors
      assert next == ctx.b
      refute Map.has_key?(errors, "holder") or Map.has_key?(errors, "position")
      assert leases(ctx.c) == []
      assert Repo.get!(Lease, lease["id"]).state == "active"
    end

    test "the first in line cannot take the slot before its turn is ready", ctx do
      lease = acquire!(ctx.sk_conn, ctx.slug, ctx.a, sha(1), sha(0))
      %{"entry_id" => b_entry, "state" => "waiting"} = join!(ctx, ctx.b, sha(2))
      past = DateTime.add(DateTime.utc_now(), -5, :second)

      {1, _} =
        Repo.update_all(from(l in Lease, where: l.id == ^lease["id"]), set: [expires_at: past])

      errors = ctx.sk_conn |> acquire(ctx.slug, ctx.b, sha(2), sha(0)) |> conflict!()
      assert %{"error" => "slot_taken", "next_change_request" => next, "position" => 1} = errors
      assert next == ctx.b
      refute Map.has_key?(errors, "holder")
      assert errors["detail"] =~ "merge_queue_ready"
      refute errors["detail"] =~ "join"
      assert leases(ctx.b) == []
      assert %Entry{state: "waiting"} = entry!(b_entry)
    end

    test "the holder's retry comes before the queue", ctx do
      lease = acquire!(ctx.sk_conn, ctx.slug, ctx.a, sha(1), sha(0))
      join!(ctx, ctx.b, sha(2))

      assert ctx.sk_conn
             |> acquire_with(ctx.slug, ctx.a, sha(1), %{"queue_entry" => "anything"})
             |> json_response(200)
             |> get_in(["data", "id"]) == lease["id"]
    end
  end

  describe "turn deadlines and invalidated entries (scenario 3)" do
    setup ctx do
      b = mergeable!(ctx.sk_conn, ctx.slug, sha(2))
      c = mergeable!(ctx.sk_conn, ctx.slug, sha(3))
      %{b: b, c: c}
    end

    test "a join on a free slot is ready at once with a five-minute turn", ctx do
      ready = join!(ctx, ctx.b, sha(2))
      assert %{"state" => "ready", "position" => 1} = ready
      entry = entry!(ready["entry_id"])
      assert DateTime.diff(entry.claim_by, entry.promoted_at, :second) == 300
      assert {:ok, entry.claim_by, 0} == DateTime.from_iso8601(ready["claim_by"])

      join!(ctx, ctx.c, sha(3))
      assert join!(ctx, ctx.b, sha(2), 200) == ready
    end

    test "a missed turn is removed by the sweep and the next becomes ready", ctx do
      %{"entry_id" => b_entry} = join!(ctx, ctx.b, sha(2))
      join!(ctx, ctx.c, sha(3))
      expire_turn!(b_entry)

      assert MergeQueue.sweep() >= 1
      assert %Entry{state: "removed", removal_reason: "claim_expired"} = entry!(b_entry)
      assert %{"state" => "ready", "position" => 1} = status!(ctx, ctx.c)

      assert %{"error" => "slot_taken", "next_change_request" => c} =
               ctx.sk_conn |> acquire(ctx.slug, ctx.b, sha(2), sha(0)) |> conflict!()

      assert c == ctx.c

      %{"entry_id" => rejoined, "position" => 2} = join!(ctx, ctx.b, sha(2))
      assert rejoined != b_entry
      c_claim = status!(ctx, ctx.c)["claim_by"]

      facts!(ctx.sk_conn, ctx.slug, ctx.b, sha(20))
      assert status!(ctx, ctx.b) == nil

      assert %Entry{state: "removed", removal_reason: "head_changed", head: head} =
               entry!(rejoined)

      assert head == sha(2)
      assert status!(ctx, ctx.c)["claim_by"] == c_claim
    end

    test "an expired turn is hidden before the sweep and cannot acquire", ctx do
      %{"entry_id" => b_entry} = join!(ctx, ctx.b, sha(2))
      join!(ctx, ctx.c, sha(3))
      expire_turn!(b_entry)

      assert status!(ctx, ctx.b) == nil
      assert [%{"change_request" => c, "position" => 1, "state" => "waiting"}] = list!(ctx)
      assert c == ctx.c

      assert %{"error" => "slot_taken"} =
               ctx.sk_conn |> acquire(ctx.slug, ctx.b, sha(2), sha(0)) |> conflict!()

      assert %{"error" => "stale_queue_entry"} =
               ctx.sk_conn
               |> acquire_with(ctx.slug, ctx.b, sha(2), %{"queue_entry" => b_entry})
               |> conflict!()

      assert leases(ctx.b) == []

      %{"entry_id" => fresh, "position" => 2} = join!(ctx, ctx.b, sha(2))
      assert fresh != b_entry
      assert %Entry{removal_reason: "claim_expired"} = entry!(b_entry)
    end

    test "close, merge, draft and retarget remove the entry and advance the line", ctx do
      a = mergeable!(ctx.sk_conn, ctx.slug, sha(1))
      d = mergeable!(ctx.sk_conn, ctx.slug, sha(4))
      e = mergeable!(ctx.sk_conn, ctx.slug, sha(5))
      lease = acquire!(ctx.sk_conn, ctx.slug, a, sha(1), sha(0))

      entries =
        for {number, head} <- [{ctx.b, sha(2)}, {ctx.c, sha(3)}, {d, sha(4)}, {e, sha(5)}],
            into: %{},
            do: {number, join!(ctx, number, head)["entry_id"]}

      _ = ctx.sk_conn |> post(cr_path(ctx.slug, ctx.c, "/draft")) |> json_response(200)
      _ = ctx.sk_conn |> post(cr_path(ctx.slug, d, "/close")) |> json_response(200)
      _ = ctx.sk_conn |> retarget(ctx.slug, e, "release/2") |> json_response(200)

      _ =
        ctx.sk_conn
        |> merged(ctx.slug, a, sha(100), %{"lease_id" => lease["id"]})
        |> json_response(200)

      assert entry!(entries[ctx.c]).removal_reason == "ineligible"
      assert entry!(entries[d]).removal_reason == "closed"
      assert entry!(entries[e]).removal_reason == "retargeted"
      assert %{"state" => "ready"} = status!(ctx, ctx.b)

      _ = ctx.sk_conn |> merged(ctx.slug, ctx.b, sha(101)) |> json_response(200)
      assert entry!(entries[ctx.b]).removal_reason == "merged"
      assert list!(ctx) == []
    end

    test "a recompute that loses eligibility removes the entry before any sweep", ctx do
      lease_holder = mergeable!(ctx.sk_conn, ctx.slug, sha(1))
      acquire!(ctx.sk_conn, ctx.slug, lease_holder, sha(1), sha(0))
      %{"entry_id" => b_entry} = join!(ctx, ctx.b, sha(2))

      policy!(ctx.sk_conn, ctx.slug, %{"evidence" => %{"required_workflows" => ["ci"]}})
      assert %Entry{state: "removed", removal_reason: "ineligible"} = entry!(b_entry)

      policy!(ctx.sk_conn, ctx.slug, %{}, 1)
      assert verdict(ctx.sk_conn, ctx.slug, ctx.b)["state"] == "mergeable"
      assert status!(ctx, ctx.b) == nil
    end

    test "a failed code review removes the ready entry and the next one gets the turn", ctx do
      policy!(ctx.sk_conn, ctx.slug, %{"code_review" => %{"failed_outcome" => "blocked"}})
      %{"entry_id" => b_entry, "state" => "ready"} = join!(ctx, ctx.b, sha(2))
      %{"entry_id" => c_entry} = join!(ctx, ctx.c, sha(3))

      review = code_review(sha(2), %{"outcome" => "dont_ship"})
      code_review!(ctx.sk_conn, ctx.slug, ctx.b, review)

      assert %Entry{state: "removed", removal_reason: "ineligible"} = entry!(b_entry)
      assert %Entry{state: "ready"} = entry!(c_entry)
    end

    test "a refused rejoin removes the ready entry and the next one gets the turn", ctx do
      %{"entry_id" => b_entry, "state" => "ready"} = join!(ctx, ctx.b, sha(2))
      %{"entry_id" => c_entry} = join!(ctx, ctx.c, sha(3))

      # A policy that no recompute has applied yet, as when the write's
      # recompute was enqueued; C's head then gets the run it requires.
      ci_policy = store_policy_unrecomputed!(ctx, %{"required_workflows" => ["ci"]})

      ctx.sk_conn
      |> post_json("/api/v1/projects/#{ctx.slug}/workflow-runs", run_document(sha(3), "passed"))
      |> json_response(201)

      assert %{"state" => "ready"} = status!(ctx, ctx.b)

      assert %{"error" => "not_mergeable", "state" => "pending"} =
               ctx.sk_conn |> join_queue(ctx.slug, ctx.b, sha(2)) |> conflict!()

      assert %Entry{state: "removed", removal_reason: "ineligible"} = entry!(b_entry)
      assert %{"state" => "ready", "entry_id" => ^c_entry} = status!(ctx, ctx.c)

      Repo.delete!(ci_policy)
      assert status!(ctx, ctx.b) == nil

      assert Repo.all(from e in Entry, where: e.state == "removed", select: e.removal_reason) == [
               "ineligible"
             ]
    end

    test "a recompute that removes the ready entry promotes the next one without a sweep",
         ctx do
      %{"entry_id" => b_entry, "state" => "ready"} = join!(ctx, ctx.b, sha(2))
      %{"entry_id" => c_entry, "state" => "waiting"} = join!(ctx, ctx.c, sha(3))

      ctx.sk_conn
      |> put_json(cr_path(ctx.slug, ctx.b, "/dependencies"), %{"change_ids" => ["add-login"]})
      |> json_response(200)

      assert %Entry{state: "removed", removal_reason: "ineligible"} = entry!(b_entry)
      assert %{"state" => "ready", "entry_id" => ^c_entry} = status!(ctx, ctx.c)
      assert Repo.aggregate("merge_queue_advances", :count) == 0
    end

    test "the deferred project recompute promotes the next one after it commits", ctx do
      %{"entry_id" => b_entry, "state" => "ready"} = join!(ctx, ctx.b, sha(2))
      %{"entry_id" => c_entry, "state" => "waiting"} = join!(ctx, ctx.c, sha(3))
      store_policy_unrecomputed!(ctx, %{"required_workflows" => ["ci"]})

      ctx.sk_conn
      |> post_json("/api/v1/projects/#{ctx.slug}/workflow-runs", run_document(sha(3), "passed"))
      |> json_response(201)

      assert GoodFlows.ChangeRequests.recompute_project(ctx.project.id) == 2

      assert %Entry{state: "removed", removal_reason: "ineligible"} = entry!(b_entry)
      assert %{"state" => "ready", "entry_id" => ^c_entry} = status!(ctx, ctx.c)
      assert Repo.aggregate("merge_queue_advances", :count) == 0
    end
  end

  # Stores a new policy version requiring `evidence` without the write's
  # recompute, so stored verdicts still predate it.
  defp store_policy_unrecomputed!(ctx, evidence) do
    current = GoodFlows.ReviewPolicies.current(ctx.project.id)

    %GoodFlows.ReviewPolicies.Version{}
    |> GoodFlows.ReviewPolicies.Version.changeset(%{
      project_id: ctx.project.id,
      version: current.version + 1,
      previous_version: current.version,
      document: %{"format" => "review-policy/1", "evidence" => evidence}
    })
    |> Repo.insert!()
  end

  describe "a retained resolution (scenario 4)" do
    setup ctx do
      policy!(ctx.sk_conn, ctx.slug, %{"evidence" => %{"required_workflows" => ["ci"]}})
      a = mergeable!(ctx.sk_conn, ctx.slug, sha(1))
      b = mergeable!(ctx.sk_conn, ctx.slug, sha(2))

      for head <- [sha(1), sha(2)] do
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{ctx.slug}/workflow-runs", run_document(head, "passed"))
        |> json_response(201)
      end

      %{a: a, b: b}
    end

    test "joins, becomes ready and acquires without losing it first", ctx do
      lease = acquire!(ctx.sk_conn, ctx.slug, ctx.b, sha(2), sha(200))

      ctx.sk_conn
      |> put_json(lease_path(ctx.slug, lease["id"], "/resolution"), %{
        "commit" => sha(900),
        "paths" => ["app/lib/y.ex"],
        "patch_id" => nil
      })
      |> json_response(200)

      assert ctx.sk_conn |> release(ctx.slug, lease["id"]) |> response(204)
      a_lease = acquire!(ctx.sk_conn, ctx.slug, ctx.a, sha(1), sha(0))

      assert [_] = reasons(verdict(ctx.sk_conn, ctx.slug, ctx.b), "merge_result_workflow_missing")
      assert Repo.aggregate(Resolution, :count) == 1

      join!(ctx, ctx.b, sha(2))
      assert ctx.sk_conn |> release(ctx.slug, a_lease["id"]) |> response(204)

      assert %{"state" => "ready"} = status!(ctx, ctx.b)
      assert Repo.aggregate(Resolution, :count) == 1
      assert [_] = reasons(verdict(ctx.sk_conn, ctx.slug, ctx.b), "merge_result_workflow_missing")

      assert acquire!(ctx.sk_conn, ctx.slug, ctx.b, sha(2), sha(0))
      assert Repo.aggregate(Resolution, :count) == 0
      assert reasons(verdict(ctx.sk_conn, ctx.slug, ctx.b), "merge_result_workflow_missing") == []
      assert Repo.all(from e in Entry, select: e.state) == ["claimed"]
    end
  end

  test "eligible_state rolls back what it recomputed", ctx do
    number = mergeable!(ctx.sk_conn, ctx.slug, sha(1))

    cr =
      GoodFlows.Repo.get_by!(GoodFlows.ChangeRequests.ChangeRequest,
        number: number,
        project_id: ctx.project.id
      )

    before = verdict(ctx.sk_conn, ctx.slug, number)

    {:ok, state} =
      Repo.transaction(fn ->
        MergeLeases.lock_change_requests([cr.id])
        MergeLeases.eligible_state(cr)
      end)

    assert state == "mergeable"
    assert verdict(ctx.sk_conn, ctx.slug, number) == before
  end
end
