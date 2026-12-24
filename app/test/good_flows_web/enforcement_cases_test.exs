defmodule GoodFlowsWeb.EnforcementCasesTest do
  @moduledoc """
  Replays every `web` block of the shared enforcement cases
  (`test/support/fixtures/enforcement`, contract v1) through the API: each
  upload with its producer, policy versions, lease acquisition and merge
  reports, then compares the stored verdict's required-workflow reasons
  and `workflow_evidence` with the case.

  A case whose `resolution` is `same` runs twice: once with the commit as
  the change request's head, and once as the commit of a merge resolution
  reported under a held lease, where the rules are the `merge_result_*`
  ones and the evidence is `resolution_workflow_evidence`. In that mode a
  lease step recomputes the verdict instead, because the change request
  already holds the slot, and a merge report is skipped.

  The `old` server step of E22 needs a pre-enforcement server and is left
  to the cross-stack run.
  """
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.MergeFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.Accounts
  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.Repo
  alias GoodFlows.TrustedProducer

  @dir Path.expand("../support/fixtures/enforcement", __DIR__)
  @manifest_path Path.join(@dir, "manifest.json")
  @external_resource @manifest_path
  @manifest @manifest_path |> File.read!() |> Jason.decode!()

  @cases (for entry <- @manifest["cases"] do
            path = Path.join(@dir, entry["file"])
            @external_resource path
            {entry, path |> File.read!() |> Jason.decode!()}
          end)

  @resolution_head sha(4242)
  @base sha(4243)

  setup :api_setup

  test "the manifest digests match the case files" do
    for {entry, _case} <- @cases do
      digest =
        :crypto.hash(:sha256, File.read!(Path.join(@dir, entry["file"])))
        |> Base.encode16(case: :lower)

      assert digest == entry["sha256"], entry["id"]
    end

    assert length(@cases) == 36
  end

  for {_entry, %{"web" => web} = kase} <- @cases,
      mode <- if(web["resolution"] == "same", do: [:head, :resolution], else: [:head]) do
    @kase kase
    @mode mode
    test "#{kase["id"]} #{mode}: #{kase["title"]}", ctx do
      replay(ctx, @kase, @mode)
    end
  end

  defp replay(ctx, kase, mode) do
    world = world(ctx, kase, mode)
    Enum.reduce(kase["web"]["steps"], world, &step(&2, &1))
  end

  defp world(ctx, kase, mode) do
    project = project_fixture(ctx.account)
    other = project_fixture(ctx.account)
    owner = Repo.preload(ctx.sk_key, :account_user).account_user
    {key, token} = trusted_key(owner, project)
    {_other_key, other_token} = trusted_key(owner, other)
    commits = kase["web"]["commits"]

    world = %{
      ctx: ctx,
      kase: kase,
      mode: mode,
      slug: project.slug,
      project_id: project.id,
      other_slug: other.slug,
      key: key,
      conns: %{
        "trusted" => api_conn(token),
        "untrusted" => ctx.sk_conn,
        "other_project" => api_conn(other_token)
      },
      commits: commits,
      policy: nil,
      version: 0,
      crs: %{}
    }

    # Every change request exists before the first policy, under which it
    # is mergeable and can take a lease.
    kase["web"]["steps"]
    |> Enum.flat_map(fn
      %{"expect_verdict" => expect} -> [Map.get(expect, "commit", "head")]
      _step -> []
    end)
    |> Enum.uniq()
    |> Enum.reduce(world, fn name, world -> world |> cr_for(name) |> elem(0) end)
    |> then(fn world -> world |> cr_for("head") |> elem(0) end)
  end

  defp trusted_key(owner, project) do
    GoodFlows.AccountsFixtures.api_key_fixture(owner, %{
      type: :private,
      name: TrustedProducer.name_for(project.id)
    })
  end

  # A change request per commit name: with the commit as its head, or
  # holding a lease with a resolution on the commit. A second resolution
  # change request targets another branch, so it gets its own slot.
  defp cr_for(%{crs: crs} = world, commit_name) do
    case Map.fetch(crs, commit_name) do
      {:ok, number} -> {world, number}
      :error -> create_cr_for(world, commit_name)
    end
  end

  defp create_cr_for(world, commit_name) do
    commit = Map.fetch!(world.commits, commit_name)
    conn = world.ctx.sk_conn
    branch = if commit_name == "head", do: "main", else: "release-" <> commit_name

    number =
      case world.mode do
        :head ->
          mergeable!(conn, world.slug, commit,
            attrs: %{"target_branch" => branch, "source_branch" => "feat/" <> commit_name},
            target: branch
          )

        :resolution ->
          head = if commit_name == "head", do: @resolution_head, else: sha(4300)

          number =
            mergeable!(conn, world.slug, head,
              attrs: %{"target_branch" => branch, "source_branch" => "feat/" <> commit_name},
              target: branch
            )

          lease = acquire!(conn, world.slug, number, head, @base)

          conn
          |> put_json(lease_path(world.slug, lease["id"], "/resolution"), %{
            "commit" => commit,
            "paths" => ["app/lib/x.ex"],
            "patch_id" => sha(4244)
          })
          |> json_response(200)

          number
      end

    {%{world | crs: Map.put(world.crs, commit_name, number)}, number}
  end

  defp step(world, %{"upload" => key, "server" => "old"}) do
    assert world.kase["id"] == "E22", "only E22 needs a pre-enforcement server"
    assert Map.has_key?(document(world, key), "execution")
    world
  end

  defp step(world, %{"upload" => key, "producer" => producer, "expect" => expect}) do
    world = upload(world, key, producer, expect)
    world
  end

  defp step(world, %{"set_policy" => key}), do: ensure_policy(world, key)

  defp step(world, %{"expect_verdict" => expect}) do
    world = ensure_policy(world, expect["policy"])
    {world, number} = cr_for(world, Map.get(expect, "commit", "head"))
    verdict = verdict(world.ctx.sk_conn, world.slug, number)
    label = "#{world.kase["id"]} #{world.mode}"

    assert workflow_reasons(world, verdict) == expected_reasons(world, expect), label

    evidence = evidence(world, verdict)

    for {name, want} <- expect["evidence"] do
      got = Map.fetch!(evidence, name)
      assert Map.take(got, ~w(state run_id detail)) == want, "#{label} #{name}"
    end

    world
  end

  defp step(world, %{"expect_events" => %{"workflow_run_stored" => count}}) do
    stored =
      events(world.ctx.sk_conn, world.slug, %{"limit" => 200})["data"]
      |> Enum.filter(&(&1["type"] == "workflow_run_stored"))

    assert length(stored) == count
    world
  end

  defp step(world, %{"revoke_producer" => _key}) do
    {:ok, _revoked} = Accounts.revoke_api_key(world.key)
    world
  end

  defp step(%{mode: :resolution} = world, %{"acquire_lease" => _}), do: recompute(world)

  defp step(world, %{"acquire_lease" => %{"expect" => expect}}) do
    conn = acquire(world.ctx.sk_conn, world.slug, world.crs["head"], world.commits["head"], @base)
    assert conn.status == expect["http_status"]
    assert json_response(conn, conn.status)["errors"]["error"] == expect["error"]
    world
  end

  defp step(world, %{"concurrently" => steps}) do
    steps
    |> Enum.map(fn step -> Task.async(fn -> concurrent(world, step) end) end)
    |> Task.await_many(30_000)

    world
  end

  defp step(%{mode: :resolution} = world, %{"report_merge" => _}), do: world

  defp step(world, %{"report_merge" => %{"expect" => expect}}) do
    merge =
      world.ctx.sk_conn
      |> merged(world.slug, world.crs["head"], sha(4250))
      |> json_response(200)
      |> get_in(["data", "merge"])

    for {field, value} <- expect, do: assert(merge[field] == value, field)
    world
  end

  defp concurrent(world, %{"upload" => key, "producer" => producer}),
    do: upload(world, key, producer, %{})

  defp concurrent(%{mode: :resolution}, %{"acquire_lease" => _}), do: :skipped

  defp concurrent(world, %{"acquire_lease" => _}) do
    acquire(world.ctx.sk_conn, world.slug, world.crs["head"], world.commits["head"], @base)
  end

  defp recompute(world) do
    for {_name, number} <- world.crs do
      ChangeRequests.recompute(
        Repo.get_by!(ChangeRequest, project_id: world.project_id, number: number)
      )
    end

    world
  end

  defp upload(world, key, producer, expect) do
    slug = if producer == "other_project", do: world.other_slug, else: world.slug

    conn =
      post_json(
        Map.fetch!(world.conns, producer),
        "/api/v1/projects/#{slug}/workflow-runs",
        document(world, key)
      )

    if status = expect["http_status"],
      do: assert(conn.status == status, "#{key}: #{conn.resp_body}")

    if path = expect["error_path"],
      do: assert(Map.has_key?(json_response(conn, 422)["errors"], path), conn.resp_body)

    if Map.has_key?(expect, "duplicate"),
      do: assert(json_response(conn, conn.status)["data"]["duplicate"] == expect["duplicate"])

    world
  end

  defp document(world, key), do: Map.fetch!(world.kase["web"]["documents"], key)

  defp ensure_policy(%{policy: key} = world, key), do: world

  defp ensure_policy(world, key) do
    policy = Map.fetch!(world.kase["web"]["policies"], key)
    settings = Map.delete(policy, "format")
    written = policy!(world.ctx.sk_conn, world.slug, settings, world.version)
    %{world | policy: key, version: written["data"]["version"]}
  end

  defp workflow_reasons(world, verdict) do
    prefix = if world.mode == :head, do: "required_workflow_", else: "merge_result_workflow_"

    for %{"rule" => rule} = reason <- verdict["reasons"],
        String.starts_with?(rule, prefix),
        do: Map.take(reason, ~w(rule outcome subject))
  end

  defp expected_reasons(%{mode: :head}, expect), do: expect["workflow_reasons"]

  defp expected_reasons(%{mode: :resolution}, expect) do
    for reason <- expect["workflow_reasons"],
        do:
          Map.update!(
            reason,
            "rule",
            &String.replace(&1, "required_workflow_", "merge_result_workflow_")
          )
  end

  defp evidence(%{mode: :head}, verdict), do: verdict["inputs"]["workflow_evidence"]

  defp evidence(%{mode: :resolution}, verdict),
    do: verdict["inputs"]["resolution_workflow_evidence"]
end
