defmodule GoodFlowsWeb.ReviewPolicyLiveAdvisoryTest do
  # Swaps the global producer binding, so it cannot run beside other tests.
  use GoodFlowsWeb.ConnCase, async: false

  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.ReviewPolicies

  setup :register_and_log_in_user

  setup %{user: user} do
    previous = Application.get_env(:good_flows, :workflow_run_producer)

    Application.put_env(
      :good_flows,
      :workflow_run_producer,
      GoodFlows.WorkflowRuns.Producer.Unbound
    )

    on_exit(fn -> Application.put_env(:good_flows, :workflow_run_producer, previous) end)

    account = account_fixture()
    account_user_fixture(account, user, :member)
    admin = account_user_fixture(account, user_fixture(), :admin)
    {key, _token} = api_key_fixture(admin, %{type: :private})
    project = project_fixture(account, %{slug: "web"})
    %{account: account, admin: admin, key: key, project: project}
  end

  defp policy_path(ctx),
    do: "/dashboard/accounts/#{ctx.account.slug}/projects/web/review-policy"

  test "without producer verification, strict job floors are marked advisory", ctx do
    {:ok, view, _html} = live(ctx.conn, policy_path(ctx))
    refute has_element?(view, "#strict-advisory-notice")

    {:ok, :created, _version} =
      ReviewPolicies.write(ctx.project, ctx.admin, ctx.key, %{
        "previous_version" => 0,
        "policy" => %{
          "format" => "review-policy/1",
          "evidence" => %{
            "required_workflows" => ["backend"],
            "required_jobs" => %{"backend" => ["test"]}
          }
        }
      })

    {:ok, view, _html} = live(ctx.conn, policy_path(ctx))

    assert has_element?(view, "#strict-advisory-notice", "advisory on this server")
    assert has_element?(view, "#strict-advisory-notice", "cannot authorize a merge")
    assert has_element?(view, "#required-jobs-backend", "test")
  end
end
