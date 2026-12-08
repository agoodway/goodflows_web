defmodule GoodFlowsWeb.Api.V1.ChangeRequestLinkTest do
  # A change request links only an approved change
  # (drive-change-state-from-change-requests): the create refusals, which
  # use no number, and the reopen refusal.
  use GoodFlowsWeb.ConnCase, async: true
  use Mimic

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.Repo
  alias GoodFlows.StoredChanges.Change
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx do
    stub(PgFlow, :enqueue, fn ChangeRequests.RecomputeJob, _input ->
      {:ok, Ecto.UUID.generate()}
    end)

    %{project: project_fixture(ctx.account)}
  end

  @source %{"commit" => nil, "branch" => nil, "dirty" => true}

  defp cpath(ctx, suffix \\ ""), do: "/api/v1/projects/#{ctx.project.slug}/changes#{suffix}"

  defp change_md(id),
    do:
      "---\nformat: goodflows-change/2\nid: #{id}\nsize: small\ndoor: two_way\n---\n\n## Why\n\nBecause.\n"

  defp qa_md(id) do
    """
    ---
    format: qa-scenarios/2
    source: intent
    change: "#{id}"
    specs: uncommitted
    review: null
    scenarios:
      - id: 1
        name: "Log in"
        priority: must
    ---

    ### 1. Log in (Must)
    """
  end

  defp create_change!(ctx, id) do
    post_json(ctx.sk_conn, cpath(ctx), %{"id" => id, "title" => "A title"}) |> json_response(201)
  end

  defp push_version!(ctx, id) do
    files = %{"change.md" => change_md(id), "qa-scenarios.md" => qa_md(id)}
    body = %{"files" => files, "source" => @source, "base_version" => 0}
    post_json(ctx.sk_conn, cpath(ctx, "/#{id}/versions"), body) |> json_response(201)
  end

  defp move!(ctx, id, body, conn \\ nil),
    do: (conn || ctx.sk_conn) |> post_json(cpath(ctx, "/#{id}/state"), body) |> json_response(200)

  defp approve!(ctx, id) do
    create_change!(ctx, id)
    push_version!(ctx, id)
    move!(ctx, id, %{"to" => "ready_for_agent", "version" => 1}, ctx.member_sk_conn)
  end

  defp open(ctx, attrs) do
    body = Map.merge(%{"title" => "Build it", "source_branch" => "feat/x"}, attrs)
    post_json(ctx.sk_conn, crs_path(ctx.project.slug), body)
  end

  defp count(ctx), do: Repo.aggregate(where(ChangeRequest, project_id: ^ctx.project.id), :count)
  defp change(ctx, id), do: Repo.get_by!(Change, project_id: ctx.project.id, change_id: id)

  defp spec_response(conn, status) do
    body = json_response(conn, status)

    schema =
      if status == 404,
        do: "ChangeRequestLinkErrorResponse",
        else: "ChangeRequestLinkConflictResponse"

    assert_schema(body, schema, ApiSpec.spec())
    body["errors"]
  end

  test "a change request opens only for an approved change, and a refusal uses no number",
       ctx do
    assert %{"error" => "change_not_found", "detail" => detail} =
             open(ctx, %{"change_id" => "ghost"}) |> spec_response(404)

    assert detail =~ "ghost"
    assert count(ctx) == 0

    create_change!(ctx, "plan-me")

    assert %{"error" => "change_not_approved", "state" => "backlog", "detail" => detail} =
             open(ctx, %{"change_id" => "plan-me"}) |> spec_response(409)

    assert detail =~ "backlog"
    assert detail =~ "ready_for_agent"

    push_version!(ctx, "plan-me")
    move!(ctx, "plan-me", %{"to" => "ready_for_human"})

    assert %{"error" => "change_not_approved", "state" => "ready_for_human"} =
             open(ctx, %{"change_id" => "plan-me"}) |> spec_response(409)

    move!(ctx, "plan-me", %{"to" => "abandoned"})

    assert %{"error" => "change_not_approved", "state" => "abandoned"} =
             open(ctx, %{"change_id" => "plan-me"}) |> spec_response(409)

    assert count(ctx) == 0

    assert %{"data" => %{"number" => 1, "change_id" => nil}} =
             open(ctx, %{}) |> json_response(201)

    move!(ctx, "plan-me", %{"to" => "backlog"})
    move!(ctx, "plan-me", %{"to" => "ready_for_agent", "version" => 1}, ctx.member_sk_conn)

    assert %{
             "data" => %{
               "number" => 2,
               "state" => "draft",
               "change_id" => "plan-me",
               "links" => %{"tickets" => ["GOO-291"]}
             }
           } =
             open(ctx, %{"change_id" => "plan-me", "links" => %{"tickets" => ["GOO-291"]}})
             |> json_response(201)
  end

  test "the body checks come before the change checks", ctx do
    assert %{"errors" => %{"title" => _}} =
             open(ctx, %{"change_id" => "ghost", "title" => ""}) |> json_response(422)

    assert %{"errors" => %{"change_id" => _}} =
             open(ctx, %{"change_id" => "Not_An_Id"}) |> json_response(422)
  end

  test "a change in progress or in review takes more change requests; a done one does not",
       ctx do
    approve!(ctx, "pair")
    move!(ctx, "pair", %{"to" => "in_progress"})

    assert %{"data" => %{"number" => a}} =
             open(ctx, %{"change_id" => "pair"}) |> json_response(201)

    assert %{"data" => %{"number" => _}} =
             open(ctx, %{"change_id" => "pair"}) |> json_response(201)

    ctx.sk_conn
    |> post_json(cr_path(ctx.project.slug, a, "/merged"), %{
      "merged_commit" => sha(9),
      "target_branch" => "main"
    })
    |> json_response(200)

    assert change(ctx, "pair").state == "done"
    before = count(ctx)

    assert %{"error" => "change_done", "detail" => detail} =
             open(ctx, %{"change_id" => "pair"}) |> spec_response(409)

    assert detail =~ "pair"
    assert count(ctx) == before

    assert %{"data" => %{"number" => number}} = open(ctx, %{}) |> json_response(201)
    assert number == before + 1
  end

  describe "reopen" do
    test "is refused while the change is not approved, and changes nothing", ctx do
      approve!(ctx, "close-me")
      move!(ctx, "close-me", %{"to" => "in_progress"})

      %{"data" => %{"number" => n}} =
        open(ctx, %{"change_id" => "close-me"}) |> json_response(201)

      ctx.sk_conn |> post(cr_path(ctx.project.slug, n, "/ready")) |> json_response(200)
      ctx.sk_conn |> post(cr_path(ctx.project.slug, n, "/close")) |> json_response(200)
      assert change(ctx, "close-me").state == "ready_for_agent"

      ctx.sk_conn |> post(cr_path(ctx.project.slug, n, "/reopen")) |> json_response(200)
      assert change(ctx, "close-me").state == "in_progress"

      ctx.sk_conn |> post(cr_path(ctx.project.slug, n, "/close")) |> json_response(200)
      move!(ctx, "close-me", %{"to" => "backlog"})

      assert %{"error" => "change_not_approved", "state" => "backlog", "detail" => detail} =
               ctx.sk_conn
               |> post(cr_path(ctx.project.slug, n, "/reopen"))
               |> spec_response(409)

      assert detail =~ "close-me"

      assert Repo.get_by!(ChangeRequest, project_id: ctx.project.id, number: n).state == "closed"
      assert %{state: "backlog", approved_version: nil} = change(ctx, "close-me")

      for state <- ~w(ready_for_human abandoned) do
        Repo.update_all(where(Change, change_id: "close-me"), set: [state: state])

        assert %{"error" => "change_not_approved", "state" => ^state} =
                 ctx.sk_conn
                 |> post(cr_path(ctx.project.slug, n, "/reopen"))
                 |> spec_response(409)
      end
    end

    test "a change request without a change id reopens as before", ctx do
      %{"data" => %{"number" => n}} = open(ctx, %{}) |> json_response(201)
      ctx.sk_conn |> post(cr_path(ctx.project.slug, n, "/close")) |> json_response(200)

      assert %{"data" => %{"state" => "draft"}} =
               ctx.sk_conn |> post(cr_path(ctx.project.slug, n, "/reopen")) |> json_response(200)
    end
  end

  test "the OpenAPI document describes the create and reopen refusals", %{conn: conn} do
    paths = conn |> get(~p"/api/v1/openapi") |> json_response(200) |> Map.fetch!("paths")
    [create_path] = Enum.filter(Map.keys(paths), &String.ends_with?(&1, "}/change-requests"))
    [reopen_path] = Enum.filter(Map.keys(paths), &String.ends_with?(&1, "/reopen"))

    ref = fn path, status ->
      paths[path]["post"]["responses"][status]["content"]["application/json"]["schema"]["$ref"]
    end

    assert ref.(create_path, "404") =~ "ChangeRequestLinkErrorResponse"
    assert ref.(create_path, "409") =~ "ChangeRequestLinkConflict"
    assert ref.(reopen_path, "409") =~ "ChangeRequestLinkConflict"
  end
end
