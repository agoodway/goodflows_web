defmodule GoodFlowsWeb.Api.V1.MergeQueueEventsTest do
  @moduledoc """
  The project-events side of the merge line: `merge_queue_ready` when a
  turn starts and `merge_queue_removed` when an entry leaves without
  acquiring, their `data`, their place among the feed's types and their
  webhook delivery.
  """
  # Not async: the webhook dispatcher and its delivery tasks use the
  # shared sandbox connection.
  use GoodFlowsWeb.ConnCase, async: false

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.MergeFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.MergeQueue
  alias GoodFlows.MergeQueue.Entry
  alias GoodFlows.Repo
  alias GoodFlows.WebhookReceiver
  alias GoodFlows.Webhooks.Dispatcher
  alias GoodFlowsWeb.ApiSpec

  @queue_types ~w(merge_queue_ready merge_queue_removed)

  setup :api_setup

  setup ctx do
    project = project_fixture(ctx.account)
    on_exit(fn -> Application.put_env(:good_flows, :webhooks_allow_loopback, true) end)
    start_supervised!({Dispatcher, interval_ms: 20, name: nil})

    a = mergeable!(ctx.sk_conn, project.slug, sha(1))
    b = mergeable!(ctx.sk_conn, project.slug, sha(2))
    c = mergeable!(ctx.sk_conn, project.slug, sha(3))

    %{project: project, slug: project.slug, a: a, b: b, c: c, receiver: WebhookReceiver.start!()}
  end

  defp queue_path(slug, number), do: cr_path(slug, number, "/merge-queue")

  defp join!(ctx, number, head, status \\ 201) do
    ctx.sk_conn
    |> post_json(queue_path(ctx.slug, number), %{"head" => head, "target_branch" => "main"})
    |> json_response(status)
    |> Map.fetch!("data")
  end

  defp status!(ctx, number),
    do: ctx.sk_conn |> get(queue_path(ctx.slug, number)) |> json_response(200) |> Map.get("data")

  defp leave!(ctx, number),
    do: ctx.sk_conn |> delete(queue_path(ctx.slug, number)) |> json_response(200)

  # The change request's events as the sk_ feed shows them, checked
  # against the OpenAPI document.
  defp feed!(ctx, number) do
    body =
      ctx.sk_conn
      |> get("/api/v1/projects/#{ctx.slug}/events", %{"change_request" => number})
      |> json_response(200)

    assert_schema(body, "ProjectEventListResponse", ApiSpec.spec())
    body["data"]
  end

  defp queue_events!(ctx, number),
    do: ctx |> feed!(number) |> Enum.filter(&(&1["type"] in @queue_types))

  defp of_type(events, type), do: Enum.filter(events, &(&1["type"] == type))

  defp hook!(ctx, number) do
    ctx.sk_conn
    |> post_json("/api/v1/projects/#{ctx.slug}/webhooks", %{
      "url" => ctx.receiver.url,
      "change_request" => number,
      "types" => @queue_types
    })
    |> json_response(201)
  end

  defp delivered!(%{receiver: %{ref: ref}}) do
    assert_receive {:webhook_request, ^ref, request}, 3_000
    Jason.decode!(request.body)["event"]
  end

  defp expire_turn!(entry_id) do
    at = DateTime.add(DateTime.utc_now(), -1, :second)
    {1, _} = Repo.update_all(from(e in Entry, where: e.id == ^entry_id), set: [claim_by: at])
    at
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

  describe "event types (scenario 2)" do
    test "webhooks accept the queue types and the document lists them", ctx do
      hook!(ctx, ctx.b)

      enum = ApiSpec.spec().components.schemas["ProjectEvent"].properties.type.enum
      assert Enum.all?(@queue_types, &(&1 in enum))
      assert Enum.all?(@queue_types, &(&1 in GoodFlows.ProjectEvents.types()))
    end
  end

  describe "merge_queue_ready (scenario 2)" do
    test "a promotion records one ready event matching the status and delivers it", ctx do
      lease = acquire!(ctx.sk_conn, ctx.slug, ctx.a, sha(1), sha(0))
      join!(ctx, ctx.b, sha(2))
      join!(ctx, ctx.c, sha(3))
      hook!(ctx, ctx.b)
      assert queue_events!(ctx, ctx.b) == []

      assert ctx.sk_conn |> release(ctx.slug, lease["id"]) |> response(204)

      status = status!(ctx, ctx.b)
      assert %{"state" => "ready"} = status

      assert [ready] = queue_events!(ctx, ctx.b)
      assert ready["type"] == "merge_queue_ready"
      assert ready["number"] == ctx.b
      assert ready["actor"] == nil

      assert ready["data"] == %{
               "entry_id" => status["entry_id"],
               "head" => sha(2),
               "target_branch" => "main",
               "claim_by" => status["claim_by"]
             }

      assert queue_events!(ctx, ctx.c) == []
      assert delivered!(ctx)["id"] == ready["id"]

      won =
        ctx.sk_conn
        |> post_json(cr_path(ctx.slug, ctx.b, "/merge-lease"), %{
          "head" => sha(2),
          "base" => sha(0),
          "queue_entry" => status["entry_id"]
        })
        |> json_response(201)

      assert won["data"]["id"]
      assert ctx |> queue_events!(ctx.b) |> of_type("merge_queue_removed") == []
    end

    test "a join on a free slot records the ready event with the join's entry and deadline",
         ctx do
      ready = join!(ctx, ctx.b, sha(2))
      assert join!(ctx, ctx.b, sha(2), 200) == ready

      assert [event] = queue_events!(ctx, ctx.b)
      assert event["type"] == "merge_queue_ready"
      assert event["data"]["entry_id"] == ready["entry_id"]
      assert event["data"]["claim_by"] == ready["claim_by"]
    end
  end

  describe "merge_queue_removed (scenario 3)" do
    test "a missed turn is removed once and the next ready event follows", ctx do
      %{"entry_id" => b_entry} = join!(ctx, ctx.b, sha(2))
      join!(ctx, ctx.c, sha(3))
      hook!(ctx, ctx.b)
      expire_turn!(b_entry)

      MergeQueue.sweep()
      MergeQueue.sweep()

      assert [removed] = ctx |> queue_events!(ctx.b) |> of_type("merge_queue_removed")
      assert removed["number"] == ctx.b
      assert removed["actor"] == nil

      assert removed["data"] == %{
               "entry_id" => b_entry,
               "head" => sha(2),
               "target_branch" => "main",
               "reason" => "claim_expired"
             }

      assert delivered!(ctx)["id"] == removed["id"]

      assert [c_ready] = queue_events!(ctx, ctx.c)
      assert c_ready["type"] == "merge_queue_ready"
      assert c_ready["id"] > removed["id"]

      %{"entry_id" => rejoined} = join!(ctx, ctx.b, sha(2))
      assert rejoined != b_entry
      facts!(ctx.sk_conn, ctx.slug, ctx.b, sha(20))

      assert [_expired, head_changed] =
               ctx |> queue_events!(ctx.b) |> of_type("merge_queue_removed")

      assert head_changed["data"] == %{
               "entry_id" => rejoined,
               "head" => sha(2),
               "target_branch" => "main",
               "reason" => "head_changed"
             }

      assert %{"channel" => "cli", "key_id" => key_id} = head_changed["actor"]
      assert key_id == ctx.sk_key.id
    end

    test "an expired turn removed by a later action records claim_expired", ctx do
      d = mergeable!(ctx.sk_conn, ctx.slug, sha(4))
      e = mergeable!(ctx.sk_conn, ctx.slug, sha(5))
      heads = %{ctx.b => sha(2), ctx.c => sha(3), d => sha(4), e => sha(5)}

      entries =
        for number <- [ctx.b, ctx.c, d, e],
            into: %{},
            do: {number, join!(ctx, number, heads[number])["entry_id"]}

      # Each later action finds its change request's turn already
      # expired; the removal frees the line, so the next one is ready.
      actions = [
        {ctx.b, fn -> leave!(ctx, ctx.b) end},
        {ctx.c,
         fn -> ctx.sk_conn |> post(cr_path(ctx.slug, ctx.c, "/close")) |> json_response(200) end},
        {d, fn -> facts!(ctx.sk_conn, ctx.slug, d, sha(40)) end},
        {e,
         fn ->
           store_policy_unrecomputed!(ctx, %{"required_workflows" => ["ci"]})

           assert %{"errors" => %{"error" => "not_mergeable"}} =
                    ctx.sk_conn
                    |> post_json(queue_path(ctx.slug, e), %{
                      "head" => sha(5),
                      "target_branch" => "main"
                    })
                    |> json_response(409)
         end}
      ]

      for {number, action} <- actions do
        assert %{"state" => "ready", "entry_id" => entry_id} = status!(ctx, number)
        assert entry_id == entries[number]
        expire_turn!(entry_id)
        action.()

        assert %Entry{state: "removed", removal_reason: "claim_expired"} =
                 Repo.get!(Entry, entry_id)

        assert [removed] = ctx |> queue_events!(number) |> of_type("merge_queue_removed")

        assert removed["data"] == %{
                 "entry_id" => entry_id,
                 "head" => heads[number],
                 "target_branch" => "main",
                 "reason" => "claim_expired"
               }
      end
    end

    test "the sweep removes an entry that lost eligibility without a recompute", ctx do
      acquire!(ctx.sk_conn, ctx.slug, ctx.a, sha(1), sha(0))
      %{"entry_id" => b_entry} = join!(ctx, ctx.b, sha(2))
      %{"entry_id" => c_entry} = join!(ctx, ctx.c, sha(3))

      store_policy_unrecomputed!(ctx, %{"required_workflows" => ["ci"]})
      assert %Entry{state: "waiting"} = Repo.get!(Entry, b_entry)

      MergeQueue.sweep()

      for {number, entry_id} <- [{ctx.b, b_entry}, {ctx.c, c_entry}] do
        assert %Entry{state: "removed", removal_reason: "ineligible"} =
                 Repo.get!(Entry, entry_id)

        assert [removed] = ctx |> queue_events!(number) |> of_type("merge_queue_removed")
        assert removed["data"]["reason"] == "ineligible"
      end
    end

    test "leaving twice records one left removal", ctx do
      acquire!(ctx.sk_conn, ctx.slug, ctx.a, sha(1), sha(0))
      %{"entry_id" => entry_id} = join!(ctx, ctx.b, sha(2))

      leave!(ctx, ctx.b)
      leave!(ctx, ctx.b)

      assert [%{"type" => "merge_queue_removed", "data" => data, "actor" => actor}] =
               queue_events!(ctx, ctx.b)

      assert data["entry_id"] == entry_id and data["reason"] == "left"
      assert actor["channel"] == "cli"
    end

    test "a merge records merged even when the merge's recompute is not mergeable", ctx do
      acquire!(ctx.sk_conn, ctx.slug, ctx.a, sha(1), sha(0))
      %{"entry_id" => entry_id} = join!(ctx, ctx.b, sha(2))

      # A policy no recompute has applied yet, so B is still in line when
      # the merge's own recompute finds it pending.
      current = GoodFlows.ReviewPolicies.current(ctx.project.id)

      %GoodFlows.ReviewPolicies.Version{}
      |> GoodFlows.ReviewPolicies.Version.changeset(%{
        project_id: ctx.project.id,
        version: current.version + 1,
        previous_version: current.version,
        document: %{
          "format" => "review-policy/1",
          "evidence" => %{"required_workflows" => ["ci"]}
        }
      })
      |> Repo.insert!()

      merged = ctx.sk_conn |> merged(ctx.slug, ctx.b, sha(101)) |> json_response(200)
      assert merged["data"]["merge"]["merged_without_mergeable_verdict"] == true

      assert [%{"data" => data, "actor" => actor}] =
               ctx |> queue_events!(ctx.b) |> of_type("merge_queue_removed")

      assert data["entry_id"] == entry_id and data["reason"] == "merged"
      assert actor["key_id"] == ctx.sk_key.id
    end

    test "close, merge, draft, retarget and lost eligibility each record their reason", ctx do
      d = mergeable!(ctx.sk_conn, ctx.slug, sha(4))
      e = mergeable!(ctx.sk_conn, ctx.slug, sha(5))
      f = mergeable!(ctx.sk_conn, ctx.slug, sha(6))
      lease = acquire!(ctx.sk_conn, ctx.slug, ctx.a, sha(1), sha(0))

      heads = %{ctx.b => sha(2), ctx.c => sha(3), d => sha(4), e => sha(5), f => sha(6)}

      entries =
        for number <- [ctx.b, ctx.c, d, e, f],
            into: %{},
            do: {number, join!(ctx, number, heads[number])["entry_id"]}

      _ = ctx.sk_conn |> post(cr_path(ctx.slug, ctx.c, "/draft")) |> json_response(200)
      _ = ctx.sk_conn |> post(cr_path(ctx.slug, d, "/close")) |> json_response(200)
      _ = ctx.sk_conn |> retarget(ctx.slug, e, "release/2") |> json_response(200)

      _ =
        ctx.sk_conn
        |> merged(ctx.slug, ctx.a, sha(100), %{"lease_id" => lease["id"]})
        |> json_response(200)

      _ = ctx.sk_conn |> merged(ctx.slug, ctx.b, sha(101)) |> json_response(200)

      policy!(ctx.sk_conn, ctx.slug, %{"evidence" => %{"required_workflows" => ["ci"]}})
      MergeQueue.sweep()

      expected = %{
        ctx.b => "merged",
        ctx.c => "ineligible",
        d => "closed",
        e => "retargeted",
        f => "ineligible"
      }

      for {number, reason} <- expected do
        assert [removed] = ctx |> queue_events!(number) |> of_type("merge_queue_removed")

        assert removed["data"] == %{
                 "entry_id" => entries[number],
                 "head" => heads[number],
                 "target_branch" => "main",
                 "reason" => reason
               }
      end
    end
  end
end
