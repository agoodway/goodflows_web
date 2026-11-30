defmodule GoodFlowsWeb.Api.V1.RequestedChangesTest do
  @moduledoc """
  A current `request_change` or `reject` answer at the head blocks a
  `needs_review` verdict, and the verdict's review object counts those
  items (change block-verdict-on-requested-changes).
  """
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import ExUnit.CaptureLog
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.GradingFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.ChangeRequests.GitFacts
  alias GoodFlows.ChangeRequests.Verdict
  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Repo

  setup :api_setup

  @question %{
    "id" => "q1",
    "text" => "Keep the old route?",
    "options" => ["keep", "drop"],
    "recommendation" => "keep"
  }

  setup ctx do
    slug = project_fixture(ctx.account).slug
    _ = create_cr(ctx.sk_conn, slug)
    _ = ctx.sk_conn |> post(cr_path(slug, 1, "/ready")) |> json_response(200)
    %{slug: slug}
  end

  # Two review items at `head`: a one_way_door and a question.
  defp two_items!(ctx, head \\ sha(1)), do: two_items_on!(ctx, 1, head)

  defp two_items_on!(ctx, number, head) do
    facts!(ctx.sk_conn, ctx.slug, number, head)

    claims!(ctx.sk_conn, ctx.slug, number, head, %{
      "cr" => number,
      "door" => "one_way",
      "questions" => [@question]
    })

    packet = packet(ctx.sk_conn, ctx.slug, number)
    {item!(packet, "one_way_door"), item!(packet, "question")}
  end

  defp answer!(ctx, item, answer, head \\ sha(1)) do
    body = %{"head" => head, "answer" => answer}

    body =
      case answer do
        "request_change" -> Map.put(body, "note", "add a down migration")
        "reject" -> Map.put(body, "note", "keep it a Must")
        "choose" -> Map.put(body, "option", "keep")
        _approve -> body
      end

    ctx.sk_conn |> answer(ctx.slug, 1, item["id"], body) |> json_response(201)
  end

  defp verdict!(ctx), do: verdict(ctx.sk_conn, ctx.slug, 1)

  defp verdict_changes(ctx, cursor) do
    for %{"type" => "verdict_changed", "data" => data} <-
          events(ctx.sk_conn, ctx.slug, %{"after" => cursor})["data"],
        do: {data["from"], data["to"]}
  end

  defp rules(verdict), do: Enum.map(verdict["reasons"], &{&1["rule"], &1["outcome"]})

  test "a request for changes turns needs_review into blocked with the same reasons", ctx do
    {door, question} = two_items!(ctx)
    before = verdict!(ctx)
    assert before["state"] == "needs_review"

    _ = answer!(ctx, door, "approve")
    assert verdict!(ctx)["state"] == "needs_review"
    cursor = events(ctx.sk_conn, ctx.slug)["next_cursor"]

    _ = answer!(ctx, question, "request_change")

    verdict = verdict!(ctx)
    assert verdict["state"] == "blocked"
    assert verdict["reasons"] == before["reasons"]
    assert Enum.all?(rules(verdict), fn {_rule, outcome} -> outcome == "needs_review" end)
    assert {"needs_review", "blocked"} in verdict_changes(ctx, cursor)
  end

  test "pending verdicts stay pending and still count the request", ctx do
    policy!(ctx.sk_conn, ctx.slug, %{"evidence" => %{"required_workflows" => ["ci"]}})
    {door, _question} = two_items!(ctx)
    assert verdict!(ctx)["state"] == "pending"

    _ = answer!(ctx, door, "request_change")

    verdict = verdict!(ctx)
    assert verdict["state"] == "pending"
    assert verdict["review"]["requested_changes"] == 1
  end

  test "the review object counts requested changes", ctx do
    {door, question} = two_items!(ctx)
    assert verdict!(ctx)["review"] == %{"items" => 2, "cleared" => 0, "requested_changes" => 0}

    _ = answer!(ctx, door, "approve")
    _ = answer!(ctx, question, "request_change")

    assert verdict!(ctx)["review"] == %{"items" => 2, "cleared" => 1, "requested_changes" => 1}

    shown =
      ctx.sk_conn
      |> get(cr_path(ctx.slug, 1))
      |> json_response(200)
      |> get_in(["data", "verdict"])

    assert shown["review"]["requested_changes"] == 1
  end

  test "a stored review without the count reads requested_changes 0", ctx do
    _ = two_items!(ctx)
    Repo.update_all(Verdict, set: [review: %{"items" => 2, "cleared" => 0}])
    assert verdict!(ctx)["review"] == %{"items" => 2, "cleared" => 0, "requested_changes" => 0}

    Repo.update_all(Verdict, set: [review: nil])
    assert verdict!(ctx)["review"] == %{"items" => 0, "cleared" => 0, "requested_changes" => 0}
  end

  test "marking the task done keeps the block; a new head lifts it; the earlier head brings it back",
       ctx do
    {door, _question} = two_items!(ctx)
    _ = answer!(ctx, door, "request_change")
    assert verdict!(ctx)["state"] == "blocked"

    [task] =
      ctx.sk_conn
      |> get(cr_path(ctx.slug, 1, "/tasks"))
      |> json_response(200)
      |> Map.fetch!("data")

    before = Repo.one!(from v in Verdict, select: map(v, [:state, :review, :computed_at]))

    _ =
      ctx.sk_conn |> post(cr_path(ctx.slug, 1, "/tasks/#{task["id"]}/done")) |> json_response(200)

    assert Repo.one!(from v in Verdict, select: map(v, [:state, :review, :computed_at])) == before
    assert verdict!(ctx)["state"] == "blocked"
    cursor = events(ctx.sk_conn, ctx.slug)["next_cursor"]

    _ = two_items!(ctx, sha(2))

    verdict = verdict!(ctx)
    assert verdict["state"] == "needs_review"
    assert verdict["review"]["requested_changes"] == 0
    # The new head's first state is pending until its claims arrive.
    assert [{"blocked", _first} | _] = verdict_changes(ctx, cursor)

    facts!(ctx.sk_conn, ctx.slug, 1, sha(1))

    verdict = verdict!(ctx)
    assert verdict["state"] == "blocked"
    assert verdict["review"]["requested_changes"] == 1
  end

  test "replacing the request with approve lifts the block", ctx do
    {door, question} = two_items!(ctx)
    _ = answer!(ctx, door, "request_change")
    _ = answer!(ctx, question, "choose")
    assert verdict!(ctx)["state"] == "blocked"

    _ = answer!(ctx, door, "approve")

    verdict = verdict!(ctx)
    assert verdict["state"] == "mergeable"
    assert verdict["review"]["requested_changes"] == 0
  end

  describe "weakened diff set" do
    setup ctx do
      policy!(ctx.sk_conn, ctx.slug, %{
        "scenarios" => %{"require_approved_intent" => true, "diff_only" => "weakening"}
      })

      facts!(ctx.sk_conn, ctx.slug, 1, sha(1))
      claims!(ctx.sk_conn, ctx.slug, 1, sha(1), %{"cr" => 1})
      _ = passing_diff!(ctx, [scenario("S1"), scenario("S3"), scenario("S5")])
      _ = passing_diff!(ctx, [scenario("S1"), scenario("S3", "should"), scenario("S5")])
      :ok
    end

    defp passing_diff!(ctx, scenarios, body \\ "# QA scenarios\n") do
      digest =
        ctx.sk_conn
        |> post_json(
          cr_path(ctx.slug, 1, "/scenario-sets"),
          set_body(diff_fm(sha(1), scenarios), body: body)
        )
        |> json_response(201)
        |> get_in(["data", "digest"])

      doc = run_doc(digest, "diff", sha(1), Enum.map(scenarios, &result(&1["id"])))

      _ =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{ctx.slug}/verify-runs", doc)
        |> json_response(201)

      digest
    end

    test "a reject on a weakened diff set item blocks; a new diff version lifts it", ctx do
      weakened = item!(packet(ctx.sk_conn, ctx.slug, 1), "diff_set_weakened")
      assert verdict!(ctx)["state"] == "needs_review"

      _ = answer!(ctx, weakened, "reject")

      verdict = verdict!(ctx)
      assert verdict["state"] == "blocked"
      assert verdict["review"]["requested_changes"] == 1

      _ = passing_diff!(ctx, [scenario("S1"), scenario("S3", "should"), scenario("S5")], "# v3\n")

      verdict = verdict!(ctx)
      assert verdict["state"] == "needs_review"
      assert verdict["review"]["requested_changes"] == 0
    end
  end

  describe "the recompute after deploy" do
    defp cr_id(ctx, slug, number) do
      Repo.one!(
        from c in ChangeRequest,
          join: p in assoc(c, :project),
          where: p.account_id == ^ctx.account.id and p.slug == ^slug and c.number == ^number,
          select: c.id
      )
    end

    defp count_verdict_changed,
      do: Repo.aggregate(from(e in Event, where: e.type == "verdict_changed"), :count)

    defp stored_verdicts,
      do:
        Repo.all(
          from v in Verdict,
            order_by: v.change_request_id,
            select:
              map(v, [
                :state,
                :head,
                :policy_version,
                :reasons,
                :scenarios,
                :coverage,
                :counted_runs,
                :review
              ])
        )

    test "an existing request for changes reads blocked, and a second run changes nothing",
         ctx do
      {door, _question} = two_items!(ctx)
      _ = answer!(ctx, door, "request_change")

      other = project_fixture(ctx.account).slug
      _ = create_cr(ctx.sk_conn, other)
      facts!(ctx.sk_conn, other, 1, sha(7))
      claims!(ctx.sk_conn, other, 1, sha(7), %{"cr" => 1, "door" => "one_way"})
      _ = create_cr(ctx.sk_conn, other)
      _ = ctx.sk_conn |> post(cr_path(other, 2, "/close")) |> json_response(200)

      mine = cr_id(ctx, ctx.slug, 1)
      others = cr_id(ctx, other, 1)
      closed = cr_id(ctx, other, 2)

      # The verdicts as the code before this change stored them.
      Repo.update_all(from(v in Verdict, where: v.change_request_id == ^mine),
        set: [state: "needs_review", review: %{"items" => 2, "cleared" => 0}]
      )

      Repo.update_all(from(v in Verdict, where: v.change_request_id == ^others),
        set: [review: %{"items" => 1, "cleared" => 0}]
      )

      closed_before = Repo.get(Verdict, closed)
      events_before = count_verdict_changed()

      assert :ok = GoodFlows.Release.recompute_active_verdicts()

      verdict = verdict!(ctx)
      assert verdict["state"] == "blocked"
      assert verdict["review"] == %{"items" => 2, "cleared" => 0, "requested_changes" => 1}
      assert verdict(ctx.sk_conn, other, 1)["review"]["requested_changes"] == 0
      assert Repo.get(Verdict, closed) == closed_before

      # One for each active change request: the review object gained a key.
      after_first = count_verdict_changed()
      assert after_first == events_before + 2

      first = stored_verdicts()
      assert GoodFlows.ChangeRequests.recompute_active() == {2, []}
      assert stored_verdicts() == first
      assert count_verdict_changed() == after_first
    end

    test "a change request that fails to recompute is named, and the run goes on", ctx do
      facts!(ctx.sk_conn, ctx.slug, 1, sha(1))
      _ = create_cr(ctx.sk_conn, ctx.slug)
      {door, _question} = two_items_on!(ctx, 2, sha(2))

      _ =
        ctx.sk_conn
        |> answer(ctx.slug, 2, door["id"], %{
          "head" => sha(2),
          "answer" => "request_change",
          "note" => "add a down migration"
        })
        |> json_response(201)

      broken = cr_id(ctx, ctx.slug, 1)
      healthy = cr_id(ctx, ctx.slug, 2)

      Repo.update_all(from(f in GitFacts, where: f.change_request_id == ^broken),
        set: [document: %{}]
      )

      Repo.update_all(from(v in Verdict, where: v.change_request_id == ^healthy),
        set: [state: "needs_review", review: %{"items" => 2, "cleared" => 0}]
      )

      broken_before = Repo.get(Verdict, broken)

      log =
        capture_log(fn ->
          assert GoodFlows.ChangeRequests.recompute_active() == {1, ["#{ctx.slug}#1"]}
        end)

      assert log =~ "change request #1 of project #{ctx.slug}"
      assert log =~ "run bin/recompute_verdicts again"
      assert Repo.get(Verdict, broken) == broken_before
      assert verdict(ctx.sk_conn, ctx.slug, 2)["state"] == "blocked"

      capture_log(fn ->
        error = assert_raise RuntimeError, fn -> GoodFlows.Release.recompute_active_verdicts() end
        assert error.message =~ "#{ctx.slug}#1"
        assert error.message =~ "run bin/recompute_verdicts again"
      end)
    end
  end
end
