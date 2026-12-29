defmodule GoodFlowsWeb.Api.V1.BuiltinSensitivePathsTest do
  @moduledoc """
  Every project's verdict treats the root `goodflows.toml` as a sensitive
  path that needs review, also under a policy written before the built-in
  rule existed, and a merge lease never trusts a verdict stored before it.
  """
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.MergeFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.ChangeRequests.Verdict
  alias GoodFlows.Repo

  setup :api_setup

  setup ctx do
    %{slug: project_fixture(ctx.account).slug}
  end

  defp reasons(verdict), do: Enum.map(verdict["reasons"], &{&1["rule"], &1["subject"]})

  test "a stored policy with unrelated paths still reviews a goodflows.toml rename", ctx do
    policy!(ctx.sk_conn, ctx.slug, %{
      "paths" => [%{"glob" => "app/priv/**", "outcome" => "blocked"}]
    })

    renamed = file("ci/goodflows.toml", status: "renamed", old_path: "goodflows.toml")
    number = mergeable!(ctx.sk_conn, ctx.slug, sha(1), files: [renamed])

    verdict = verdict(ctx.sk_conn, ctx.slug, number)
    assert verdict["state"] == "needs_review"
    assert reasons(verdict) == [{"path_match", ["goodflows.toml", "goodflows.toml"]}]

    item = item!(packet(ctx.sk_conn, ctx.slug, number), "sensitive_path")
    assert item["data"]["glob"] == "goodflows.toml"

    assert [%{"path" => "ci/goodflows.toml", "old_path" => "goodflows.toml"}] =
             item["data"]["files"]
  end

  test "a verdict stored as mergeable before the rule cannot take a merge lease", ctx do
    number = mergeable!(ctx.sk_conn, ctx.slug, sha(1), files: [file("goodflows.toml")])

    # The verdict as the server before this change stored it.
    Repo.update_all(from(v in Verdict, where: v.head == ^sha(1)),
      set: [state: "mergeable", reasons: []]
    )

    assert verdict(ctx.sk_conn, ctx.slug, number)["state"] == "mergeable"

    assert %{"errors" => %{"error" => "not_mergeable", "state" => "needs_review"}} =
             ctx.sk_conn |> acquire(ctx.slug, number, sha(1), sha(0)) |> json_response(409)

    assert verdict(ctx.sk_conn, ctx.slug, number)["state"] == "needs_review"
  end

  test "bin/recompute_verdicts corrects a stale verdict without a lease attempt", ctx do
    number = mergeable!(ctx.sk_conn, ctx.slug, sha(1), files: [file("goodflows.toml")])

    Repo.update_all(from(v in Verdict, where: v.head == ^sha(1)),
      set: [state: "mergeable", reasons: []]
    )

    assert :ok = GoodFlows.Release.recompute_active_verdicts()
    assert verdict(ctx.sk_conn, ctx.slug, number)["state"] == "needs_review"
  end
end
