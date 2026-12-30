defmodule GoodFlowsWeb.Api.V1.ProjectUnarchiveEnqueueTest do
  # An unarchive whose catch-up verdict recompute can't be queued changes
  # nothing and answers 503 (D38, QA scenario 26). Sync: it sets a global
  # application env and stubs PgFlow for the LiveView process too.
  use GoodFlowsWeb.ConnCase, async: false
  use Mimic

  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions
  import Phoenix.LiveViewTest

  alias GoodFlows.ChangeRequests.RecomputeJob
  alias GoodFlows.Projects
  alias GoodFlows.Repo
  alias GoodFlowsWeb.ApiSpec

  setup :set_mimic_global
  setup :verify_on_exit!
  setup :api_setup

  setup ctx do
    # Above the inline limit, unarchiving queues a RecomputeJob.
    Application.put_env(:good_flows, :change_request_inline_recompute_limit, 0)

    on_exit(fn ->
      Application.delete_env(:good_flows, :change_request_inline_recompute_limit)
    end)

    project = project_fixture(ctx.account, %{"slug" => "old-app"})
    create_cr(ctx.sk_conn, "old-app")
    {:ok, archived} = Projects.archive_project(ctx.account, project)
    %{project: archived}
  end

  defp unarchive(conn), do: post_json(conn, "/api/v1/projects/old-app/unarchive", %{})

  defp archived_at(project), do: Repo.get!(GoodFlows.Projects.Project, project.id).archived_at

  test "answers 503 naming the project, leaves it archived, and a retry unarchives it", ctx do
    expect(PgFlow, :enqueue, fn RecomputeJob, _input -> {:error, :down} end)
    archived_at = archived_at(ctx.project)

    conn = unarchive(ctx.sk_conn)
    body = json_response(conn, 503)
    assert_schema(body, "ErrorResponse", ApiSpec.spec())
    assert [_seconds] = get_resp_header(conn, "retry-after")
    assert %{"detail" => detail} = body["errors"]
    assert detail =~ "old-app"
    assert detail =~ "still archived"
    assert detail =~ ~r/retry/i
    refute detail =~ "run could not be queued"

    assert archived_at(ctx.project) == archived_at

    shown = ctx.sk_conn |> get("/api/v1/projects/old-app") |> json_response(200)
    assert shown["data"]["archived_at"]

    expect(PgFlow, :enqueue, fn RecomputeJob, _input -> {:ok, "run"} end)
    restored = ctx.sk_conn |> unarchive() |> json_response(200)
    assert restored["data"]["archived_at"] == nil
  end

  test "the OpenAPI unarchive operation describes the 503", ctx do
    responses =
      ctx.sk_conn
      |> get("/api/v1/openapi")
      |> json_response(200)
      |> get_in(["paths", "/api/v1/projects/{project}/unarchive", "post", "responses"])

    assert %{"description" => description} = responses["503"]
    assert description =~ "still archived"
  end

  describe "the dashboard" do
    setup :register_and_log_in_user

    setup %{account: account, user: user} do
      account_user_fixture(account, user, :admin)
      :ok
    end

    test "Unarchive answers a flash naming the project and leaves it archived", ctx do
      expect(PgFlow, :enqueue, fn RecomputeJob, _input -> {:error, :down} end)

      {:ok, view, _html} =
        live(ctx.conn, "/dashboard/accounts/#{ctx.account.slug}/projects?view=archived")

      html = view |> element("#unarchive-#{ctx.project.id}") |> render_click()

      assert html =~ "Project “old-app” could not be unarchived"
      assert html =~ "still archived"
      assert archived_at(ctx.project)
      assert has_element?(view, "#archived-projects-#{ctx.project.id}")
    end
  end
end
