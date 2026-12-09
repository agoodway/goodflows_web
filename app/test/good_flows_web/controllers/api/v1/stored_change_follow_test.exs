defmodule GoodFlowsWeb.Api.V1.StoredChangeFollowTest do
  # A stored change follows its change requests into In progress, In
  # review and Done (drive-change-state-from-change-requests): the start
  # move, the refused manual moves, the moves change requests make, their
  # history and events, and the archive pushes around Done.
  use GoodFlowsWeb.ConnCase, async: true
  use Mimic

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.GradingFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.ChangeRequests
  alias GoodFlows.MergeLeases
  alias GoodFlows.MergeLeases.Lease
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.ReviewPolicies
  alias GoodFlows.StoredChangeFixtures
  alias GoodFlows.StoredChanges.Change
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx do
    stub(PgFlow, :enqueue, fn ChangeRequests.RecomputeJob, _input ->
      {:ok, Ecto.UUID.generate()}
    end)

    sk_key = Repo.preload(ctx.sk_key, :account_user)
    %{project: project_fixture(ctx.account), owner: sk_key.account_user, sk_key: sk_key}
  end

  @source %{"commit" => nil, "branch" => nil, "dirty" => true}

  defp cpath(ctx, suffix \\ ""), do: "/api/v1/projects/#{ctx.project.slug}/changes#{suffix}"

  defp change_md(id, extra), do: StoredChangeFixtures.change_md(id) <> extra

  defp files(id, extra \\ ""),
    do: %{
      "change.md" => change_md(id, extra),
      "qa-scenarios.md" => StoredChangeFixtures.qa_md(id)
    }

  defp archive_files(id, extra),
    do: Map.put(files(id, extra), "verification.md", StoredChangeFixtures.verification_md(id))

  defp push(ctx, id, files, base, extra \\ %{}) do
    body = Map.merge(%{"files" => files, "source" => @source, "base_version" => base}, extra)
    post_json(ctx.sk_conn, cpath(ctx, "/#{id}/versions"), body)
  end

  defp move(ctx, id, body), do: post_json(ctx.sk_conn, cpath(ctx, "/#{id}/state"), body)

  defp change(ctx, id), do: Repo.get_by!(Change, project_id: ctx.project.id, change_id: id)

  defp moves(ctx, id) do
    listed = ctx.sk_conn |> get(cpath(ctx, "/#{id}/transitions")) |> json_response(200)
    assert_schema(listed, "StoredChangeTransitionListResponse", ApiSpec.spec())
    listed["data"]
  end

  defp newest_move(ctx, id), do: hd(moves(ctx, id))

  # Oldest first.
  defp state_events(ctx) do
    ctx.sk_conn
    |> get("/api/v1/projects/#{ctx.project.slug}/events")
    |> json_response(200)
    |> Map.fetch!("data")
    |> Enum.filter(&(&1["type"] == "change_state_changed"))
  end

  # Creates `id`, pushes version 1 and approves it (the member approves, as
  # the default approver policy wants a member other than the pusher).
  defp approve!(ctx, id) do
    post_json(ctx.sk_conn, cpath(ctx), %{"id" => id, "title" => "A title"}) |> json_response(201)
    push(ctx, id, files(id), 0) |> json_response(201)

    ctx.member_sk_conn
    |> post_json(cpath(ctx, "/#{id}/state"), %{"to" => "ready_for_agent", "version" => 1})
    |> json_response(200)
  end

  defp start!(ctx, id), do: move(ctx, id, %{"to" => "in_progress"}) |> json_response(200)

  defp open_cr!(ctx, attrs) do
    body = Map.merge(%{"title" => "Build it", "source_branch" => "feat/x"}, attrs)
    {:ok, cr} = ChangeRequests.create(ctx.account, ctx.project, ctx.sk_key, body)
    cr
  end

  # A change request linking `change_id` the way one opened before changes
  # had to be approved does.
  defp linked_before!(ctx, change_id) do
    ctx
    |> open_cr!(%{"source_branch" => "feat/#{change_id}"})
    |> Ecto.Changeset.change(change_id: change_id)
    |> Repo.update!()
  end

  defp reload(cr), do: Repo.get!(ChangeRequests.ChangeRequest, cr.id)

  defp needs_review!(ctx, cr, head) do
    {:ok, _status, cr} = ChangeRequests.report_git_facts(cr, ctx.sk_key, git_facts(head))

    question = %{
      "id" => "1",
      "text" => "Per IP or per key?",
      "options" => ["Per IP", "Per key"],
      "recommendation" => "Per key"
    }

    stated = %{
      "fact" => "Numbers are per project",
      "location" => "app/lib/good_flows/change_requests.ex:1",
      "proof" => "stated"
    }

    claims = claims(front_matter(head, %{"questions" => [question], "safe_because" => [stated]}))
    {:ok, _status, cr} = ChangeRequests.upload_claims(cr, ctx.sk_key, claims)
    cr
  end

  defp transition!(cr, ctx, action) do
    {:ok, cr} = ChangeRequests.transition(reload(cr), ctx.sk_key, action)
    cr
  end

  defp answer!(ctx, cr, kind, answer, extra \\ %{}) do
    cr = reload(cr)
    item = Enum.find(Review.packet(cr).items, &(&1.kind == kind))
    actor = Review.cli_actor(ctx.owner, ctx.sk_key)
    body = Map.merge(%{"head" => cr.head, "answer" => answer}, extra)
    {:ok, _} = Review.answer(cr, actor, item.id, body)
  end

  defp merge!(ctx, cr) do
    {:ok, cr} =
      ChangeRequests.report_merge(reload(cr), ctx.sk_key, %{
        "merged_commit" => sha(99),
        "target_branch" => "main"
      })

    cr
  end

  defp verdict_state(cr), do: ChangeRequests.verdict(cr).state

  # Approves and starts `id`, then takes a change request for it to `open`
  # with a verify run that passes the Must scenario and fails the Should
  # one, so its verdict has a should_failed reason (claims `overrides`).
  defp should_failed!(ctx, id, head, overrides \\ %{}) do
    approve!(ctx, id)
    start!(ctx, id)
    cr = open_cr!(ctx, %{"change_id" => id})
    {:ok, _status, cr} = ChangeRequests.report_git_facts(cr, ctx.sk_key, git_facts(head))
    claims = claims(front_matter(head, overrides))
    {:ok, _status, cr} = ChangeRequests.upload_claims(cr, ctx.sk_key, claims)

    digest =
      ctx.sk_conn
      |> post_json(
        cr_path(ctx.project.slug, cr.number, "/scenario-sets"),
        set_body(intent_fm(id))
      )
      |> json_response(201)
      |> get_in(["data", "digest"])

    doc = run_doc(digest, "intent", head, [result("S1"), result("S2", "failed")])

    ctx.sk_conn
    |> post_json("/api/v1/projects/#{ctx.project.slug}/verify-runs", doc)
    |> json_response(201)

    cr = transition!(cr, ctx, :ready)
    assert "should_failed" in Enum.map(ChangeRequests.verdict(cr).reasons, & &1["rule"])
    cr
  end

  describe "the start move and the refused manual moves" do
    test "only Ready for agent starts; a repeated start records nothing", ctx do
      post_json(ctx.sk_conn, cpath(ctx), %{"id" => "start-me", "title" => "T"})
      |> json_response(201)

      push(ctx, "start-me", files("start-me"), 0) |> json_response(201)
      move(ctx, "start-me", %{"to" => "ready_for_human"}) |> json_response(200)

      assert %{
               "errors" => %{
                 "error" => "transition_not_allowed",
                 "from" => "ready_for_human",
                 "to" => "in_progress"
               }
             } = move(ctx, "start-me", %{"to" => "in_progress"}) |> json_response(409)

      ctx.member_sk_conn
      |> post_json(cpath(ctx, "/start-me/state"), %{"to" => "ready_for_agent", "version" => 1})
      |> json_response(200)

      started =
        move(ctx, "start-me", %{"to" => "in_progress", "note" => "claimed by build"})
        |> json_response(200)

      assert %{"state" => "in_progress", "approved_version" => 1} = started["data"]

      assert %{
               "from" => "ready_for_agent",
               "to" => "in_progress",
               "cause" => "person",
               "note" => "claimed by build",
               "change_request_number" => nil,
               "verdict_state" => nil,
               "member" => %{"user_id" => user_id},
               "key_id" => key_id
             } = newest_move(ctx, "start-me")

      assert user_id == ctx.owner.user_id
      assert key_id == ctx.sk_key.id
      count = length(moves(ctx, "start-me"))
      event_count = length(state_events(ctx))

      assert %{"data" => %{"state" => "in_progress"}} =
               move(ctx, "start-me", %{"to" => "in_progress"}) |> json_response(200)

      assert length(moves(ctx, "start-me")) == count

      for to <- ~w(in_review done) do
        assert %{"errors" => %{"error" => "state_derived", "from" => "in_progress", "to" => ^to}} =
                 move(ctx, "start-me", %{"to" => to}) |> json_response(409)
      end

      assert length(state_events(ctx)) == event_count

      for to <- ~w(backlog ready_for_human ready_for_agent) do
        assert %{"errors" => %{"error" => "transition_not_allowed"}} =
                 move(ctx, "start-me", %{"to" => to, "version" => 1}) |> json_response(409)
      end

      assert %{"errors" => %{"error" => "change_locked", "state" => "in_progress"}} =
               push(ctx, "start-me", files("start-me", "x\n"), 1) |> json_response(409)

      assert change(ctx, "start-me").latest_version == 1

      abandoned = move(ctx, "start-me", %{"to" => "abandoned"}) |> json_response(200)
      assert %{"state" => "abandoned", "approved_version" => nil} = abandoned["data"]

      assert %{"data" => %{"state" => "backlog", "approved_version" => nil}} =
               move(ctx, "start-me", %{"to" => "backlog"}) |> json_response(200)
    end

    test "the body rules of a move still apply to the start move", ctx do
      approve!(ctx, "strict")

      for body <- [
            %{"to" => "in_progress", "version" => nil},
            %{"to" => "in_progress", "note" => nil},
            %{"to" => "in_progress", "extra" => 1}
          ] do
        move(ctx, "strict", body) |> json_response(422)
      end

      assert %{"errors" => %{"error" => "version_conflict", "latest_version" => 1}} =
               move(ctx, "strict", %{"to" => "in_progress", "version" => 2}) |> json_response(409)

      assert change(ctx, "strict").state == "ready_for_agent"
    end

    test "Done is final and a move into it or within the derived states is state_derived",
         ctx do
      approve!(ctx, "fixed")

      for {from, to, error} <- [
            {"done", "in_progress", "transition_not_allowed"},
            {"done", "ready_for_agent", "transition_not_allowed"},
            {"done", "abandoned", "transition_not_allowed"},
            {"done", "done", "transition_not_allowed"},
            {"done", "in_review", "transition_not_allowed"},
            {"in_review", "in_progress", "state_derived"},
            {"in_review", "in_review", "state_derived"},
            {"in_review", "done", "state_derived"},
            {"ready_for_agent", "in_review", "state_derived"},
            {"backlog", "done", "state_derived"},
            {"backlog", "in_progress", "transition_not_allowed"},
            {"in_review", "backlog", "transition_not_allowed"}
          ] do
        set_state!(ctx, "fixed", from)

        assert %{"errors" => %{"error" => ^error, "from" => ^from, "to" => ^to}} =
                 move(ctx, "fixed", %{"to" => to, "version" => 1}) |> json_response(409),
               "#{from} -> #{to}"

        assert change(ctx, "fixed").state == from
      end
    end

    test "abandon is refused while a linked change request is draft or open", ctx do
      approve!(ctx, "busy")
      start!(ctx, "busy")
      cr = open_cr!(ctx, %{"change_id" => "busy"})
      _unlinked = open_cr!(ctx, %{"source_branch" => "feat/other"})

      refused = move(ctx, "busy", %{"to" => "abandoned"}) |> json_response(409)

      assert %{
               "error" => "change_request_active",
               "change_requests" => [%{"number" => number, "state" => "draft"}],
               "detail" => detail
             } = refused["errors"]

      assert number == cr.number
      assert detail =~ "##{cr.number}"
      assert change(ctx, "busy").state == "in_progress"

      transition!(cr, ctx, :close)
      assert change(ctx, "busy").state == "ready_for_agent"

      abandoned = move(ctx, "busy", %{"to" => "abandoned"}) |> json_response(200)
      assert %{"state" => "abandoned", "approved_version" => nil} = abandoned["data"]
    end
  end

  describe "a change follows its change requests" do
    test "one change request through its verdicts to Done", ctx do
      approve!(ctx, "flow")
      start!(ctx, "flow")
      cr = open_cr!(ctx, %{"change_id" => "flow"})

      assert change(ctx, "flow").state == "in_progress"
      refute Enum.any?(moves(ctx, "flow"), &(&1["cause"] == "change_request"))

      cr = needs_review!(ctx, cr, sha(1))
      assert verdict_state(cr) == "needs_review"
      assert change(ctx, "flow").state == "in_progress"

      transition!(cr, ctx, :ready)
      assert change(ctx, "flow").state == "in_review"

      assert %{
               "from" => "in_progress",
               "to" => "in_review",
               "cause" => "change_request",
               "change_request_number" => number,
               "verdict_state" => "needs_review",
               "version" => nil,
               "note" => nil,
               "member" => nil,
               "key_id" => nil
             } = newest_move(ctx, "flow")

      assert number == cr.number

      assert %{"errors" => %{"error" => "change_locked", "state" => "in_review"}} =
               push(ctx, "flow", files("flow", "x\n"), 1) |> json_response(409)

      assert %{"errors" => %{"error" => "change_request_active"}} =
               move(ctx, "flow", %{"to" => "abandoned"}) |> json_response(409)

      answer!(ctx, cr, "question", "request_change", %{"note" => "Per key, please"})
      assert verdict_state(cr) == "blocked"
      assert change(ctx, "flow").state == "in_progress"

      assert %{
               "from" => "in_review",
               "to" => "in_progress",
               "cause" => "change_request",
               "verdict_state" => "blocked"
             } = newest_move(ctx, "flow")

      # The proof item first: the question's request_change still blocks,
      # so the change stays in_progress until the choose makes it mergeable.
      answer!(ctx, cr, "unproven_claim", "approve")
      assert verdict_state(cr) == "blocked"
      assert change(ctx, "flow").state == "in_progress"
      answer!(ctx, cr, "question", "choose", %{"option" => "Per key"})
      assert verdict_state(cr) == "mergeable"
      assert change(ctx, "flow").state == "in_review"
      assert %{"to" => "in_review", "verdict_state" => "mergeable"} = newest_move(ctx, "flow")

      merge!(ctx, cr)
      assert %{state: "done", approved_version: 1} = change(ctx, "flow")

      assert %{
               "from" => "in_review",
               "to" => "done",
               "cause" => "change_request",
               "change_request_number" => ^number,
               "verdict_state" => "mergeable"
             } = newest_move(ctx, "flow")

      events = Enum.filter(state_events(ctx), &(&1["data"]["change_id"] == "flow"))

      assert [
               %{"data" => %{"to" => "ready_for_agent", "cause" => "person"}},
               %{"data" => %{"to" => "in_progress", "cause" => "person"} = start},
               %{"data" => %{"to" => "in_review", "verdict_state" => "needs_review"}},
               %{"data" => %{"to" => "in_progress", "verdict_state" => "blocked"}},
               %{"data" => %{"to" => "in_review", "verdict_state" => "mergeable"}},
               %{"data" => %{"to" => "done", "verdict_state" => "mergeable"}}
             ] = events

      assert %{"change_request_number" => nil, "verdict_state" => nil} = start

      assert Enum.map(events, & &1["data"]["from"]) ==
               ~w(backlog ready_for_agent in_progress in_review in_progress in_review)

      for event <- Enum.drop(events, 2) do
        assert %{"number" => nil, "actor" => nil} = event

        assert %{
                 "change_id" => "flow",
                 "cause" => "change_request",
                 "version" => nil,
                 "change_request_number" => ^number
               } = event["data"]
      end

      for to <- ~w(in_progress ready_for_agent abandoned) do
        assert %{"errors" => %{"error" => "transition_not_allowed"}} =
                 move(ctx, "flow", %{"to" => to, "version" => 1}) |> json_response(409)
      end

      assert change(ctx, "flow").state == "done"
    end

    test "closing every change request goes back to Ready for agent; a reopen derives again",
         ctx do
      approve!(ctx, "close-me")
      start!(ctx, "close-me")
      cr = ctx |> open_cr!(%{"change_id" => "close-me"}) |> then(&needs_review!(ctx, &1, sha(2)))
      transition!(cr, ctx, :ready)
      assert change(ctx, "close-me").state == "in_review"

      closed = transition!(cr, ctx, :close)
      assert %{state: "ready_for_agent", approved_version: 1} = change(ctx, "close-me")

      assert %{
               "from" => "in_review",
               "to" => "ready_for_agent",
               "cause" => "change_request",
               "verdict_state" => "needs_review"
             } = move = newest_move(ctx, "close-me")

      assert move["change_request_number"] == cr.number

      transition!(closed, ctx, :reopen)
      assert change(ctx, "close-me").state == "in_review"
    end

    test "a failed Should scenario keeps the change In progress until a person approves it",
         ctx do
      cr = should_failed!(ctx, "shoulds", sha(6))
      assert change(ctx, "shoulds").state == "in_progress"
      refute Enum.any?(moves(ctx, "shoulds"), &(&1["cause"] == "change_request"))

      answer!(ctx, cr, "failed_scenario", "approve")
      assert verdict_state(cr) == "mergeable"
      assert change(ctx, "shoulds").state == "in_review"

      assert %{
               "from" => "in_progress",
               "to" => "in_review",
               "cause" => "change_request",
               "change_request_number" => number,
               "verdict_state" => "mergeable"
             } = newest_move(ctx, "shoulds")

      assert number == cr.number
    end

    test "an approved Should failure stops needing an agent while a person's item stays open",
         ctx do
      question = %{
        "id" => "1",
        "text" => "Per IP or per key?",
        "options" => ["Per IP", "Per key"],
        "recommendation" => "Per key"
      }

      cr = should_failed!(ctx, "asked", sha(7), %{"questions" => [question]})
      assert change(ctx, "asked").state == "in_progress"

      answer!(ctx, cr, "failed_scenario", "approve")
      assert verdict_state(cr) == "needs_review"
      assert change(ctx, "asked").state == "in_review"

      assert %{"to" => "in_review", "verdict_state" => "needs_review"} =
               newest_move(ctx, "asked")
    end

    test "two change requests on one change, and a dependent that does not count", ctx do
      approve!(ctx, "pair")
      start!(ctx, "pair")
      a = ctx |> open_cr!(%{"change_id" => "pair"}) |> then(&needs_review!(ctx, &1, sha(3)))
      transition!(a, ctx, :ready)
      assert change(ctx, "pair").state == "in_review"

      b = open_cr!(ctx, %{"change_id" => "pair", "source_branch" => "feat/b"})
      assert change(ctx, "pair").state == "in_progress"
      assert newest_move(ctx, "pair")["change_request_number"] == b.number
      count = length(moves(ctx, "pair"))

      c = open_cr!(ctx, %{"source_branch" => "feat/c"})

      {:ok, _} =
        ChangeRequests.set_dependencies(c, ctx.sk_key, %{"change_ids" => ["pair"]})

      assert change(ctx, "pair").state == "in_progress"
      assert length(moves(ctx, "pair")) == count

      transition!(b, ctx, :close)
      assert change(ctx, "pair").state == "in_review"

      merged = merge!(ctx, a)
      assert merged.merged_without_mergeable_verdict
      assert change(ctx, "pair").state == "done"

      assert %{"to" => "done", "verdict_state" => "needs_review"} =
               done = newest_move(ctx, "pair")

      assert done["change_request_number"] == a.number

      assert transition!(b, ctx, :reopen).state == "draft"
      assert change(ctx, "pair").state == "done"
    end

    test "only changes in Ready for agent, In progress or In review follow", ctx do
      post_json(ctx.sk_conn, cpath(ctx), %{"id" => "planned", "title" => "T"})
      |> json_response(201)

      cr = linked_before!(ctx, "planned")
      transition!(cr, ctx, :ready)
      assert change(ctx, "planned").state == "backlog"

      ghost = linked_before!(ctx, "ghost")
      ghost |> transition!(ctx, :close) |> transition!(ctx, :reopen)
      refute Repo.get_by(Change, project_id: ctx.project.id, change_id: "ghost")

      approve!(ctx, "alone")
      start!(ctx, "alone")
      _unrelated = open_cr!(ctx, %{"source_branch" => "feat/other"})
      assert change(ctx, "alone").state == "in_progress"
    end

    test "a move a change request makes sets updated_at like any other move", ctx do
      approve!(ctx, "dated")
      start!(ctx, "dated")
      cr = open_cr!(ctx, %{"change_id" => "dated"})
      cr = needs_review!(ctx, cr, sha(1))
      before = change(ctx, "dated").updated_at

      transition!(cr, ctx, :ready)
      moved = change(ctx, "dated")

      assert moved.state == "in_review"
      assert DateTime.after?(moved.updated_at, before)
    end

    test "a recompute of several change requests records the lowest-numbered one", ctx do
      approve!(ctx, "policy")
      start!(ctx, "policy")
      a = ctx |> open_cr!(%{"change_id" => "policy"}) |> then(&needs_review!(ctx, &1, sha(4)))
      transition!(a, ctx, :ready)
      b = ctx |> open_cr!(%{"change_id" => "policy"}) |> then(&needs_review!(ctx, &1, sha(5)))
      transition!(b, ctx, :ready)
      assert change(ctx, "policy").state == "in_review"

      # A policy that requires a workflow neither head has gives both an
      # agent reason in one recompute of the project.
      {:ok, :created, _} =
        ReviewPolicies.write(ctx.project, ctx.owner, ctx.sk_key, %{
          "previous_version" => ReviewPolicies.current(ctx.project).version,
          "policy" => %{
            "format" => "review-policy/1",
            "paths" => [],
            "evidence" => %{"required_workflows" => ["ci"]}
          }
        })

      assert "required_workflow_missing" in Enum.map(
               ChangeRequests.verdict(b).reasons,
               & &1["rule"]
             )

      assert change(ctx, "policy").state == "in_progress"

      assert %{"to" => "in_progress", "cause" => "change_request"} =
               move = newest_move(ctx, "policy")

      assert move["change_request_number"] == a.number
      assert Enum.count(moves(ctx, "policy"), &(&1["cause"] == "change_request")) == 4
    end
  end

  describe "a merge lease" do
    # An open change request for `id`, mergeable at `head` with an intent
    # set a passing run graded there, so a lease on a moved base makes its
    # verdict pending (merge_result_ungraded).
    defp graded!(ctx, id, head) do
      cr = open_cr!(ctx, %{"change_id" => id, "source_branch" => "feat/#{head}"})
      cr = transition!(cr, ctx, :ready)
      {:ok, _status, cr} = ChangeRequests.report_git_facts(cr, ctx.sk_key, git_facts(head))
      claims = claims(front_matter(head, %{"cr" => cr.number}))
      {:ok, _status, cr} = ChangeRequests.upload_claims(cr, ctx.sk_key, claims)

      digest =
        ctx.sk_conn
        |> post_json(
          cr_path(ctx.project.slug, cr.number, "/scenario-sets"),
          set_body(intent_fm(id))
        )
        |> json_response(201)
        |> get_in(["data", "digest"])

      ctx.sk_conn
      |> post_json(
        "/api/v1/projects/#{ctx.project.slug}/verify-runs",
        run_doc(digest, "intent", head, [result("S1"), result("S2")])
      )
      |> json_response(201)

      assert verdict_state(cr) == "mergeable"
      reload(cr)
    end

    defp lease!(ctx, cr, base) do
      {:ok, :created, lease} =
        MergeLeases.acquire(reload(cr), ctx.sk_key, %{"head" => cr.head, "base" => base})

      lease
    end

    defp change_request_moves(ctx, id),
      do: Enum.filter(moves(ctx, id), &(&1["cause"] == "change_request"))

    test "moves the change to In progress and its release moves it back, one move each",
         ctx do
      approve!(ctx, "leased")
      start!(ctx, "leased")
      a = graded!(ctx, "leased", sha(11))
      b = graded!(ctx, "leased", sha(12))
      assert change(ctx, "leased").state == "in_review"
      count = length(change_request_moves(ctx, "leased"))

      lease = lease!(ctx, b, sha(77))
      assert verdict_state(b) == "pending"
      assert change(ctx, "leased").state == "in_progress"

      assert [
               %{
                 "from" => "in_review",
                 "to" => "in_progress",
                 "change_request_number" => number,
                 "verdict_state" => "pending"
               }
               | _
             ] = moved = change_request_moves(ctx, "leased")

      assert number == b.number
      assert length(moved) == count + 1

      :ok = MergeLeases.release(ctx.project, ctx.sk_key, lease.id)
      assert change(ctx, "leased").state == "in_review"

      assert [%{"from" => "in_progress", "to" => "in_review", "verdict_state" => "mergeable"} | _] =
               moved = change_request_moves(ctx, "leased")

      assert length(moved) == count + 2

      # a takes the slot over b's expired lease: one transaction recomputes
      # both, b first, and records one move naming the lower number, a.
      lease = lease!(ctx, b, sha(77))
      assert change(ctx, "leased").state == "in_progress"
      count = length(change_request_moves(ctx, "leased"))

      past = DateTime.add(DateTime.utc_now(), -1, :second)
      Repo.update_all(from(l in Lease, where: l.id == ^lease.id), set: [expires_at: past])

      lease!(ctx, a, sha(0))
      assert verdict_state(a) == "mergeable" and verdict_state(b) == "mergeable"
      assert change(ctx, "leased").state == "in_review"

      assert [%{"to" => "in_review", "change_request_number" => number} | _] =
               moved = change_request_moves(ctx, "leased")

      assert number == a.number
      assert length(moved) == count + 1
    end
  end

  describe "archive pushes" do
    test "an archive push is taken again in a build and once in Done", ctx do
      approve!(ctx, "arch")
      start!(ctx, "arch")
      a = open_cr!(ctx, %{"change_id" => "arch"})
      count = length(moves(ctx, "arch"))

      assert %{"data" => %{"version" => 2, "archived" => true, "state" => "in_progress"}} =
               push(ctx, "arch", archive_files("arch", "one\n"), 1, %{"archive" => true})
               |> json_response(201)

      assert %{"data" => %{"version" => 3, "archived" => true}} =
               push(ctx, "arch", archive_files("arch", "two\n"), 2, %{"archive" => true})
               |> json_response(201)

      assert length(moves(ctx, "arch")) == count

      transition!(a, ctx, :close)

      assert %{state: "ready_for_agent", approved_version: 1, latest_version: 3} =
               change(ctx, "arch")

      assert %{
               "data" => %{
                 "version" => 4,
                 "state" => "ready_for_human",
                 "approved_version" => nil
               }
             } =
               push(ctx, "arch", files("arch", "three\n"), 3) |> json_response(201)

      ctx.member_sk_conn
      |> post_json(cpath(ctx, "/arch/state"), %{"to" => "ready_for_agent", "version" => 4})
      |> json_response(200)

      start!(ctx, "arch")
      b = ctx |> open_cr!(%{"change_id" => "arch"})
      {:ok, _status, b} = ChangeRequests.report_git_facts(b, ctx.sk_key, git_facts(sha(6)))
      merge!(ctx, b)
      assert change(ctx, "arch").state == "done"
      count = length(moves(ctx, "arch"))

      archive = archive_files("arch", "four\n")

      assert %{"data" => %{"version" => 5, "archived" => true, "state" => "done"}} =
               push(ctx, "arch", archive, 4, %{"archive" => true}) |> json_response(201)

      assert length(moves(ctx, "arch")) == count

      for {body, extra} <- [
            {archive_files("arch", "five\n"), %{"archive" => true}},
            {files("arch", "five\n"), %{}}
          ] do
        assert %{"errors" => %{"error" => "change_archived"}} =
                 push(ctx, "arch", body, 5, extra) |> json_response(409)
      end

      assert change(ctx, "arch").latest_version == 5

      assert %{"data" => %{"duplicate" => true, "version" => 5}} =
               push(ctx, "arch", archive, 4, %{"archive" => true}) |> json_response(200)
    end

    test "change request moves are not validated and keep the approval snapshot", ctx do
      alias GoodFlows.ChangeValidationFixture, as: Fixture

      upload = fn specs, commit ->
        ctx.sk_conn
        |> put_json("/api/v1/projects/#{ctx.project.slug}/specs", %{
          "commit" => commit,
          "files" => specs,
          "archived" => []
        })
        |> json_response(201)
      end

      dropped = "The push source is stored as given"

      broken =
        Map.update!(Fixture.specs(), "goodflows/specs/stored-changes/spec.md", fn text ->
          Regex.replace(~r/### Requirement: #{dropped}\n.*?(?=\n### )/s, text, "")
        end)

      assert broken != Fixture.specs()

      upload.(Fixture.specs(), Fixture.commit())
      post_json(ctx.sk_conn, cpath(ctx), %{"id" => "kept", "title" => "T"}) |> json_response(201)

      post_json(
        ctx.sk_conn,
        cpath(ctx, "/kept/versions"),
        Fixture.push_body(Fixture.change("kept"))
      )
      |> json_response(201)

      ctx.member_sk_conn
      |> post_json(cpath(ctx, "/kept/state"), %{"to" => "ready_for_agent", "version" => 1})
      |> json_response(200)

      %Change{approval_snapshot_id: approval} = change(ctx, "kept")
      assert approval
      upload.(broken, "abcdef1")

      invalid =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{ctx.project.slug}/changes/validate", %{
          "files" => Fixture.change("kept")
        })
        |> json_response(200)

      assert Enum.any?(invalid["data"]["errors"], &(&1["message"] =~ dropped))

      cr = ctx |> open_cr!(%{"change_id" => "kept"}) |> then(&needs_review!(ctx, &1, sha(9)))
      assert %{state: "in_progress", approval_snapshot_id: ^approval} = change(ctx, "kept")

      transition!(cr, ctx, :ready)
      assert %{state: "in_review", approval_snapshot_id: ^approval} = change(ctx, "kept")

      closed = transition!(cr, ctx, :close)
      assert %{state: "ready_for_agent", approval_snapshot_id: ^approval} = change(ctx, "kept")

      start!(ctx, "kept")
      assert %{state: "in_progress", approval_snapshot_id: ^approval} = change(ctx, "kept")

      cr = transition!(closed, ctx, :reopen)
      assert %{state: "in_review", approval_snapshot_id: ^approval} = change(ctx, "kept")

      merge!(ctx, cr)

      assert %{state: "done", approved_version: 1, approval_snapshot_id: ^approval} =
               change(ctx, "kept")

      assert Enum.map(moves(ctx, "kept"), & &1["to"]) ==
               ~w(done in_review in_progress ready_for_agent in_review in_progress ready_for_agent backlog)

      stamp =
        "---\nformat: goodflows-verification/1\nchange: kept\n" <>
          "base: 0123456789abcdef0123456789abcdef01234567\ndeltas: {}\nfiles: {}\nopen: []\n---\n"

      archived =
        post_json(
          ctx.sk_conn,
          cpath(ctx, "/kept/versions"),
          Map.put(
            Fixture.push_body(Map.put(Fixture.change("kept"), "verification.md", stamp), 1),
            "archive",
            true
          )
        )
        |> json_response(201)

      assert %{"archived" => true, "state" => "done"} = archived["data"]
      assert %{"valid" => true, "specs_commit" => "5b5e2a6"} = archived["data"]["validation"]
    end

    test "a build archives after its change request merged", ctx do
      approve!(ctx, "late")
      start!(ctx, "late")
      c = open_cr!(ctx, %{"change_id" => "late"})

      assert %{"errors" => %{"error" => "change_locked"}} =
               push(ctx, "late", files("late", "x\n"), 1) |> json_response(409)

      {:ok, _status, c} = ChangeRequests.report_git_facts(c, ctx.sk_key, git_facts(sha(8)))
      merge!(ctx, c)
      assert change(ctx, "late").state == "done"

      assert %{"data" => %{"version" => 2, "archived" => true}} =
               push(ctx, "late", archive_files("late", "x\n"), 1, %{"archive" => true})
               |> json_response(201)
    end
  end

  test "OpenAPI lists the change request fields of a move and the new conflicts" do
    spec = ApiSpec.spec()
    item = spec.components.schemas["StoredChangeTransitionListResponse"].properties.data.items

    for field <- [:change_request_number, :verdict_state],
        do: assert(Map.has_key?(item.properties, field))

    assert "change_request" in item.properties.cause.enum

    errors = spec.components.schemas["StoredChangeConflictResponse"].properties.errors
    assert "state_derived" in errors.properties.error.enum
    assert "change_request_active" in errors.properties.error.enum
    assert Map.has_key?(errors.properties, :change_requests)
  end

  defp set_state!(ctx, id, state) do
    ctx
    |> change(id)
    |> Ecto.Changeset.change(state: state)
    |> Repo.update!()
  end
end
