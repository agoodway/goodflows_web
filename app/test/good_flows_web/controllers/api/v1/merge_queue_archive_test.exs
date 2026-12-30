defmodule GoodFlowsWeb.Api.V1.MergeQueueArchiveTest do
  @moduledoc """
  An archived project's merge queue stands still (merge-coordination,
  D23): neither the sweep, the advance after a lease expiry nor a verdict
  recompute promotes or removes an entry while the project is archived,
  a held lease still expires, and unarchiving gives a `ready` entry a
  fresh claim window and lets the line advance again.
  """
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.MergeFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.{ChangeRequest, Verdict}
  alias GoodFlows.MergeLeases
  alias GoodFlows.MergeLeases.Lease
  alias GoodFlows.MergeQueue
  alias GoodFlows.MergeQueue.Entry
  alias GoodFlows.Projects
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.ReviewPolicies

  @queue_types ~w(merge_queue_ready merge_queue_removed)

  setup :api_setup

  setup ctx do
    project = project_fixture(ctx.account, %{"slug" => "old-app"})
    a = mergeable!(ctx.sk_conn, project.slug, sha(1))
    b = mergeable!(ctx.sk_conn, project.slug, sha(2))
    %{project: project, slug: project.slug, a: a, b: b}
  end

  defp queue_path(slug, number), do: cr_path(slug, number, "/merge-queue")

  defp join!(ctx, number, head) do
    ctx.sk_conn
    |> post_json(queue_path(ctx.slug, number), %{"head" => head, "target_branch" => "main"})
    |> json_response(201)
    |> Map.fetch!("data")
  end

  defp status!(ctx, number),
    do: ctx.sk_conn |> get(queue_path(ctx.slug, number)) |> json_response(200) |> Map.get("data")

  defp list!(ctx),
    do:
      ctx.sk_conn
      |> get("/api/v1/projects/#{ctx.slug}/merge-queue")
      |> json_response(200)
      |> Map.fetch!("data")

  defp events!(ctx, number) do
    ctx.sk_conn
    |> get("/api/v1/projects/#{ctx.slug}/events", %{"change_request" => number})
    |> json_response(200)
    |> Map.fetch!("data")
  end

  defp of_type(events, types), do: Enum.filter(events, &(&1["type"] in List.wrap(types)))

  defp archive!(ctx), do: {:ok, _} = Projects.archive_project(ctx.account, project!(ctx))
  defp unarchive!(ctx), do: {:ok, _} = Projects.unarchive_project(ctx.account, project!(ctx))

  defp project!(ctx) do
    {:ok, project} = Projects.get_project(ctx.account, ctx.slug)
    project
  end

  defp expire_lease!(lease_id) do
    past = DateTime.add(DateTime.utc_now(), -1, :second)
    {1, _} = Repo.update_all(from(l in Lease, where: l.id == ^lease_id), set: [expires_at: past])
  end

  defp backdate_archive!(ctx, seconds) do
    at = DateTime.add(DateTime.utc_now(), -seconds, :second)

    {1, _} =
      Repo.update_all(from(p in Project, where: p.id == ^ctx.project.id), set: [archived_at: at])
  end

  defp expire_turn!(entry_id) do
    past = DateTime.add(DateTime.utc_now(), -1, :second)
    {1, _} = Repo.update_all(from(e in Entry, where: e.id == ^entry_id), set: [claim_by: past])
  end

  defp verdict_computed_at(ctx, number) do
    cr = Repo.get_by!(ChangeRequest, project_id: ctx.project.id, number: number)
    Repo.get!(Verdict, cr.id).computed_at
  end

  # Stores a policy version requiring a workflow without the write's
  # recompute, so the change requests lose eligibility only when
  # something recomputes or checks them.
  defp store_policy_unrecomputed!(ctx) do
    current = ReviewPolicies.current(ctx.project.id)

    %ReviewPolicies.Version{}
    |> ReviewPolicies.Version.changeset(%{
      project_id: ctx.project.id,
      version: current.version + 1,
      previous_version: current.version,
      document: %{"format" => "review-policy/1", "evidence" => %{"required_workflows" => ["ci"]}}
    })
    |> Repo.insert!()
  end

  describe "a lease expiry on an archived project (scenario 19)" do
    test "expires the lease and leaves the waiting entry in line until unarchived", ctx do
      lease = acquire!(ctx.sk_conn, ctx.slug, ctx.a, sha(1), sha(0))
      %{"entry_id" => b_entry, "state" => "waiting"} = join!(ctx, ctx.b, sha(2))
      before = list!(ctx)
      assert [%{"change_request" => b, "position" => 1, "state" => "waiting"}] = before
      assert b == ctx.b

      archive!(ctx)

      assert %{"errors" => %{"error" => "project_archived"}} =
               ctx.sk_conn |> heartbeat(ctx.slug, lease["id"]) |> json_response(409)

      a_computed_at = verdict_computed_at(ctx, ctx.a)
      expire_lease!(lease["id"])
      assert MergeLeases.expire_due() == 1
      MergeQueue.sweep()
      MergeQueue.sweep()

      assert %Lease{state: "expired"} = Repo.get!(Lease, lease["id"])
      assert [_] = ctx |> events!(ctx.a) |> of_type("lease_expired")
      # The expiry's verdict recompute is skipped while archived (D30).
      assert verdict_computed_at(ctx, ctx.a) == a_computed_at

      assert list!(ctx) == before
      assert %Entry{state: "waiting"} = Repo.get!(Entry, b_entry)
      assert ctx |> events!(ctx.b) |> of_type(@queue_types) == []

      unarchive!(ctx)

      assert %{"state" => "ready", "entry_id" => ^b_entry} = status!(ctx, ctx.b)
      assert [ready] = ctx |> events!(ctx.b) |> of_type(@queue_types)
      assert ready["type"] == "merge_queue_ready"
      assert ready["data"]["entry_id"] == b_entry
    end

    test "neither the sweep nor a verdict recompute removes an entry that lost eligibility",
         ctx do
      acquire!(ctx.sk_conn, ctx.slug, ctx.a, sha(1), sha(0))
      %{"entry_id" => b_entry} = join!(ctx, ctx.b, sha(2))
      archive!(ctx)
      store_policy_unrecomputed!(ctx)

      {:ok, _} =
        Repo.transaction(fn ->
          cr = Repo.get_by!(ChangeRequest, project_id: ctx.project.id, number: ctx.b)
          locked = MergeLeases.lock_change_requests([cr.id])
          ChangeRequests.recompute(Map.fetch!(locked, cr.id))
        end)

      MergeQueue.run_scheduled()
      assert %Entry{state: "waiting"} = Repo.get!(Entry, b_entry)

      MergeQueue.sweep()
      assert %Entry{state: "waiting"} = Repo.get!(Entry, b_entry)
      assert ctx |> events!(ctx.b) |> of_type(@queue_types) == []
    end
  end

  describe "the catch-up on unarchive (D39)" do
    test "records the usual verdict and queue events for webhooks, and no archive event",
         ctx do
      ctx.sk_conn
      |> post_json("/api/v1/projects/#{ctx.slug}/webhooks", %{"url" => "http://127.0.0.1:9/hook"})
      |> json_response(201)

      lease = acquire!(ctx.sk_conn, ctx.slug, ctx.a, sha(1), sha(0))
      %{"entry_id" => b_entry, "state" => "waiting"} = join!(ctx, ctx.b, sha(2))
      archive!(ctx)
      expire_lease!(lease["id"])
      assert MergeLeases.expire_due() == 1
      store_policy_unrecomputed!(ctx)
      since = DateTime.utc_now()

      unarchive!(ctx)

      new_events =
        Repo.all(
          from e in GoodFlows.ProjectEvents.Event,
            where: e.project_id == ^ctx.project.id and e.inserted_at > ^since
        )

      # The policy needs a workflow B lacks, so the recompute changes its
      # verdict and the queue advance removes it as ineligible.
      assert Enum.any?(new_events, &(&1.type == "verdict_changed"))

      assert Enum.any?(
               new_events,
               &(&1.type == "merge_queue_removed" and &1.data["entry_id"] == b_entry)
             )

      assert Enum.all?(new_events, &(&1.type in ["verdict_changed" | @queue_types]))

      %{rows: outbox} = Repo.query!("SELECT event_id FROM project_webhook_outbox")
      assert Enum.map(new_events, & &1.id) -- List.flatten(outbox) == []
    end
  end

  describe "a ready entry across an archive (scenario 23)" do
    test "keeps its turn past the claim window and gets a fresh window on unarchive", ctx do
      lease = acquire!(ctx.sk_conn, ctx.slug, ctx.a, sha(1), sha(0))
      %{"entry_id" => b_entry} = join!(ctx, ctx.b, sha(2))
      expire_lease!(lease["id"])
      assert MergeLeases.expire_due() == 1
      assert %{"state" => "ready", "entry_id" => ^b_entry} = status!(ctx, ctx.b)

      archive!(ctx)
      # The turn ends after the archive: archived 2 seconds ago, due 1 second ago.
      backdate_archive!(ctx, 2)
      expire_turn!(b_entry)
      MergeQueue.sweep()
      MergeQueue.sweep()

      assert %{"state" => "ready", "entry_id" => ^b_entry, "position" => 1} = status!(ctx, ctx.b)
      assert [%{"entry_id" => ^b_entry, "state" => "ready"}] = list!(ctx)
      assert %Entry{state: "ready"} = Repo.get!(Entry, b_entry)
      assert ctx |> events!(ctx.b) |> of_type("merge_queue_removed") == []

      unarchived_at = DateTime.utc_now()
      unarchive!(ctx)
      MergeQueue.sweep()

      assert %{"state" => "ready", "entry_id" => ^b_entry, "claim_by" => claim_by} =
               status!(ctx, ctx.b)

      {:ok, claim_by, 0} = DateTime.from_iso8601(claim_by)
      window = DateTime.diff(claim_by, unarchived_at, :millisecond)
      assert window >= MergeQueue.claim_seconds() * 1000 and window < 10_000 + 300_000
      assert ctx |> events!(ctx.b) |> of_type("merge_queue_removed") == []

      assert ctx.sk_conn
             |> post_json(cr_path(ctx.slug, ctx.b, "/merge-lease"), %{
               "head" => sha(2),
               "base" => sha(0),
               "queue_entry" => b_entry
             })
             |> json_response(201)
    end

    test "a turn that had already expired when the project was archived is removed after",
         ctx do
      %{"entry_id" => b_entry, "state" => "ready"} = join!(ctx, ctx.b, sha(2))
      expire_turn!(b_entry)
      archive!(ctx)
      MergeQueue.sweep()
      assert %Entry{state: "ready"} = Repo.get!(Entry, b_entry)
      assert status!(ctx, ctx.b) == nil

      unarchive!(ctx)

      assert %Entry{state: "removed", removal_reason: "claim_expired"} =
               Repo.get!(Entry, b_entry)
    end
  end
end
