defmodule GoodFlowsWeb.Api.V1.ProjectArchiveTest do
  # Archiving and unarchiving projects, and what an archived project
  # refuses and keeps answering, through the JSON API.
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import GoodFlows.CacheFixtures
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Caches.ObjectStore.Fake
  alias GoodFlows.Repo
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx do
    project =
      project_fixture(ctx.account, %{
        "slug" => "old-app",
        "visibility" => "public",
        "name" => "Old"
      })

    %{project: project}
  end

  # Every table a project write can add to, change or delete from.
  @tables ~w(recipes project_tags project_webhooks cache_entries api_keys change_requests
             project_events stored_changes releases deployments test_reports workflow_runs
             verify_runs review_policy_versions feature_index_versions merge_leases
             merge_queue_entries)

  defp counts(project) do
    id = Ecto.UUID.dump!(project.id)

    Map.new(@tables, fn table ->
      %{rows: [[n]]} = Repo.query!("SELECT count(*) FROM #{table} WHERE project_id = $1", [id])
      {table, n}
    end)
  end

  defp ppath(suffix \\ ""), do: "/api/v1/projects/old-app#{suffix}"

  defp archive(conn, slug \\ "old-app"),
    do: post_json(conn, "/api/v1/projects/#{slug}/archive", %{})

  defp unarchive(conn, slug \\ "old-app"),
    do: post_json(conn, "/api/v1/projects/#{slug}/unarchive", %{})

  defp archived!(ctx), do: ctx.sk_conn |> archive() |> json_response(200)

  defp project_row(project), do: Repo.get!(GoodFlows.Projects.Project, project.id)

  defp send_json(conn, method, path, body) do
    conn
    |> put_req_header("content-type", "application/json")
    |> dispatch(@endpoint, method, path, Jason.encode!(body))
  end

  defp assert_archived_refusal(conn) do
    body = json_response(conn, 409)
    assert %{"error" => "project_archived", "detail" => detail} = body["errors"]
    assert detail =~ "old-app"
    assert detail =~ "owner or admin"
    assert detail =~ "unarchive"
    body
  end

  describe "archive and unarchive" do
    test "archiving and unarchiving keep the project's content and add no feed event", ctx do
      recipe = ctx.sk_conn |> post_json(ppath("/recipes"), recipe_attrs()) |> json_response(201)
      ctx.sk_conn |> post_json(ppath("/tags"), %{"name" => "bug"}) |> json_response(201)
      create_cr(ctx.sk_conn, "old-app")
      cache_key_fixture(ctx.account, ctx.project)
      entry_fixture(ctx.project)

      shown = ctx.sk_conn |> get(ppath()) |> json_response(200)
      assert shown["data"]["archived_at"] == nil
      before = counts(ctx.project)

      archived = ctx.sk_conn |> archive() |> json_response(200)
      assert_schema(archived, "ProjectResponse", ApiSpec.spec())
      assert {:ok, _at, 0} = DateTime.from_iso8601(archived["data"]["archived_at"])
      assert archived["data"]["visibility"] == "public"
      assert archived["data"]["name"] == "Old"
      assert archived["data"]["public_url"] == nil
      assert archived["data"]["updated_at"] > shown["data"]["updated_at"]
      assert counts(ctx.project) == before

      restored = ctx.sk_conn |> unarchive() |> json_response(200)
      assert restored["data"]["archived_at"] == nil
      assert restored["data"]["visibility"] == "public"
      assert restored["data"]["name"] == "Old"
      assert restored["data"]["public_url"] == "#{@endpoint.url()}/p/#{ctx.account.slug}/old-app"
      assert restored["data"]["updated_at"] > archived["data"]["updated_at"]
      assert counts(ctx.project) == before

      assert Map.drop(restored["data"], ["updated_at"]) ==
               Map.drop(shown["data"], ["updated_at"])

      assert ctx.sk_conn |> get(ppath("/recipes/#{recipe["data"]["id"]}")) |> json_response(200)
    end

    test "repeating archive or unarchive answers 200 and changes nothing", ctx do
      first = archived!(ctx)
      again = ctx.sk_conn |> archive() |> json_response(200)
      assert again == first

      restored = ctx.sk_conn |> unarchive() |> json_response(200)
      assert ctx.sk_conn |> unarchive() |> json_response(200) == restored
      assert restored["data"]["archived_at"] == nil
    end

    test "public keys and plain members get 403, another account 404", ctx do
      assert ctx.pk_conn |> archive() |> json_response(403)
      assert ctx.member_sk_conn |> archive() |> json_response(403)
      assert project_row(ctx.project).archived_at == nil

      assert ctx.other_conn |> archive() |> json_response(404)
      assert project_row(ctx.project).archived_at == nil

      archived!(ctx)
      assert ctx.pk_conn |> unarchive() |> json_response(403)
      assert ctx.member_sk_conn |> unarchive() |> json_response(403)
      assert ctx.other_conn |> unarchive() |> json_response(404)
      assert project_row(ctx.project).archived_at
    end
  end

  describe "an archived project refuses writes" do
    # D40: on routes the endpoint parses, a body that does not parse answers
    # 400 and an unparsed content type 415 before the archived 409; any
    # other body check comes after it.
    test "a body that does not parse answers 400 and an unparsed type 415 before 409", ctx do
      recipe = ctx.sk_conn |> post_json(ppath("/recipes"), recipe_attrs()) |> json_response(201)
      archived!(ctx)
      before = counts(ctx.project)

      for {method, path} <- [
            {"POST", ppath("/recipes")},
            {"PUT", ppath("/recipes/#{recipe["data"]["id"]}")},
            {"PATCH", ppath()}
          ] do
        assert_error_sent(400, fn ->
          ctx.sk_conn
          |> put_req_header("content-type", "application/json")
          |> dispatch(@endpoint, method, path, "{not json")
        end)

        assert ctx.sk_conn
               |> put_req_header("content-type", "text/plain")
               |> dispatch(@endpoint, method, path, "name=New")
               |> json_response(415)

        ctx.sk_conn |> send_json(method, path, %{"name" => ""}) |> assert_archived_refusal()
      end

      assert counts(ctx.project) == before
      assert project_row(ctx.project).name == "Old"
    end

    test "a route that reads its own body answers 409 before parsing it", ctx do
      archived!(ctx)
      before = counts(ctx.project)

      for {method, path} <- [
            {"POST", ppath("/tags")},
            {"POST", ppath("/change-requests")},
            {"PUT", ppath("/review-policy")}
          ],
          {type, body} <- [{"application/json", "{not json"}, {"text/plain", "name=New"}] do
        ctx.sk_conn
        |> put_req_header("content-type", type)
        |> dispatch(@endpoint, method, path, body)
        |> assert_archived_refusal()
      end

      assert counts(ctx.project) == before
    end

    test "a public key still gets 403, not 409", ctx do
      archived!(ctx)
      before = counts(ctx.project)

      assert ctx.pk_conn |> unarchive() |> json_response(403)
      assert ctx.pk_conn |> send_json("PATCH", ppath(), %{"name" => "New"}) |> json_response(403)
      assert ctx.pk_conn |> post_json(ppath("/recipes"), recipe_attrs()) |> json_response(403)

      assert project_row(ctx.project).name == "Old"
      assert project_row(ctx.project).archived_at
      assert counts(ctx.project) == before
    end

    test "a plain member gets 403 on owner-or-admin routes and 409 on the others", ctx do
      archived!(ctx)

      assert ctx.member_sk_conn |> unarchive() |> json_response(403)

      assert ctx.member_sk_conn
             |> send_json("PATCH", ppath(), %{"name" => "New"})
             |> json_response(403)

      assert ctx.member_sk_conn
             |> send_json("PUT", ppath("/review-policy"), %{})
             |> json_response(403)

      ctx.member_sk_conn
      |> post_json(ppath("/recipes"), recipe_attrs())
      |> assert_archived_refusal()

      assert counts(ctx.project)["recipes"] == 0
      assert project_row(ctx.project).archived_at
    end

    test "named writes answer 409 project_archived and change nothing", ctx do
      recipe = ctx.sk_conn |> post_json(ppath("/recipes"), recipe_attrs()) |> json_response(201)
      archived!(ctx)
      before = counts(ctx.project)

      for {method, path, body} <- [
            {"PATCH", ppath(), %{"name" => "New"}},
            {"POST", ppath("/recipes"), recipe_attrs()},
            {"DELETE", ppath("/recipes/#{recipe["data"]["id"]}"), %{}},
            {"POST", ppath("/changes/validate"), %{}},
            {"POST", ppath("/tags"), %{"name" => "bug"}},
            {"POST", ppath("/webhooks"), %{"url" => "https://hooks.example.com/x"}},
            {"POST", ppath("/deployments"), %{"environment" => "production"}},
            {"POST", ppath("/deployments/#{Ecto.UUID.generate()}/status"), %{}},
            {"POST", ppath("/change-requests/1/merged"), %{}}
          ] do
        ctx.sk_conn |> send_json(method, path, body) |> assert_archived_refusal()
      end

      assert counts(ctx.project) == before
      assert project_row(ctx.project).name == "Old"

      ctx.sk_conn |> unarchive() |> json_response(200)
      assert ctx.sk_conn |> post_json(ppath("/recipes"), recipe_attrs()) |> json_response(201)
    end

    # Every write route under /api/v1/projects/:project, read from the
    # router, so a new route that skips the refusal fails here.
    @allowed [
      {"POST", "/api/v1/projects/:project/archive"},
      {"POST", "/api/v1/projects/:project/unarchive"},
      {"DELETE", "/api/v1/projects/:project"},
      {"DELETE", "/api/v1/projects/:project/cache-keys/:id"},
      {"DELETE", "/api/v1/projects/:project/webhooks/:id"},
      {"POST", "/api/v1/projects/:project/webhooks/:id/rotate_secret"}
    ]

    test "every project write route answers 409 project_archived, except the allowed ones",
         ctx do
      # A recipe keeps the delete of the project itself a 409 has_recipes.
      recipe_fixture(ctx.project)
      archived!(ctx)
      {_key, ck} = cache_key_fixture(ctx.account, ctx.project)
      before = counts(ctx.project)

      routes =
        for %{verb: verb, path: "/api/v1/projects/:project" <> _ = path} <-
              GoodFlowsWeb.Router.__routes__(),
            verb in [:post, :put, :patch, :delete],
            do: {verb |> Atom.to_string() |> String.upcase(), path}

      assert length(routes) > 60

      # The accepted ones run last: unarchive would let the others through.
      {accepted, refused} = routes |> Enum.uniq() |> Enum.split_with(&(&1 in @allowed))
      assert length(accepted) == length(@allowed)

      for {method, path} = route <- refused ++ accepted do
        conn = send_json(ctx.sk_conn, method, fill(path), %{})

        if route in @allowed do
          refute conn.status == 409 and
                   match?(
                     %{"errors" => %{"error" => "project_archived"}},
                     json_response(conn, 409)
                   ),
                 "#{method} #{path} refused an allowed write"
        else
          assert conn.status == 409, "#{method} #{path} answered #{conn.status}"
          assert_archived_refusal(conn)
        end
      end

      # Cache writes with a cache key are refused too.
      archived!(ctx)

      for path <- [
            "/api/v1/projects/old-app/caches/entries/#{hex(:k)}",
            "/api/v1/projects/old-app/caches/uploads/#{Ecto.UUID.generate()}/commit"
          ] do
        api_conn(ck)
        |> send_json("POST", path, reservation_body("x"))
        |> assert_archived_refusal()
      end

      assert counts(ctx.project) == before
      assert project_row(ctx.project).archived_at
    end

    test "every project read route keeps answering, never 409 project_archived", ctx do
      archived!(ctx)

      routes =
        for %{verb: :get, path: "/api/v1/projects/:project" <> _ = path} <-
              GoodFlowsWeb.Router.__routes__(),
            do: path

      for path <- Enum.uniq(routes) do
        conn = get(ctx.sk_conn, fill(path))

        refute conn.status == 409 and
                 match?(%{"errors" => %{"error" => "project_archived"}}, json_response(conn, 409)),
               "GET #{path} refused a read"
      end
    end
  end

  # Dummy path parameters: the refusal comes before any lookup.
  defp fill(path) do
    path
    |> String.replace(":project", "old-app")
    |> String.replace(":number", "1")
    |> String.replace(":key", hex(:route))
    |> String.replace(":version", "1.0.0")
    |> String.replace(":name", "deps")
    |> String.replace(":change_id", "some-change")
    |> String.replace(":source", "intent")
    |> String.replace(":head", String.duplicate("a", 40))
    |> String.replace(":n", "1")
    |> String.replace("*path", "a.txt")
    |> then(&Regex.replace(~r/:[a-z_]+/, &1, Ecto.UUID.generate()))
  end

  describe "caches of an archived project" do
    test "a cache key restores but cannot save", ctx do
      {_key, ck} = cache_key_fixture(ctx.account, ctx.project)
      ck_conn = api_conn(ck)
      key = hex(:saved)
      base = ppath("/caches")

      r =
        ck_conn
        |> send_json("POST", "#{base}/entries/#{key}", reservation_body("cached"))
        |> json_response(201)

      :ok = Fake.put(r["data"]["upload_url"], r["data"]["upload_headers"], "cached")
      ck_conn |> post("#{base}/uploads/#{r["data"]["upload_id"]}/commit") |> json_response(200)

      archived!(ctx)

      hit = ck_conn |> get("#{base}/entries/#{key}", %{"scope" => "main"}) |> json_response(200)
      assert hit["data"]["key"] == key

      ck_conn
      |> send_json("POST", "#{base}/entries/#{hex(:new)}", reservation_body("x"))
      |> assert_archived_refusal()

      ctx.sk_conn
      |> delete("#{base}/entries/#{key}", %{"scope" => "main"})
      |> assert_archived_refusal()

      assert ck_conn |> get("#{base}/entries/#{key}", %{"scope" => "main"}) |> json_response(200)
    end

    test "a cache key outside its scope still gets 403", ctx do
      {_key, ck} = cache_key_fixture(ctx.account, ctx.project, %{"scope" => "feat-a"})
      archived!(ctx)

      assert api_conn(ck)
             |> send_json(
               "POST",
               ppath("/caches/entries/#{hex(:k)}"),
               reservation_body("x", %{"scope" => "feat-b"})
             )
             |> json_response(403)

      other = project_fixture(ctx.account, %{"slug" => "other-app"})
      {_key, other_ck} = cache_key_fixture(ctx.account, other)

      assert api_conn(other_ck)
             |> send_json("POST", ppath("/caches/entries/#{hex(:k)}"), reservation_body("x"))
             |> json_response(403)
    end
  end

  describe "credentials of an archived project" do
    test "webhook secrets rotate, webhooks and cache keys delete", ctx do
      hook =
        ctx.sk_conn
        |> post_json(ppath("/webhooks"), %{"url" => "https://hooks.example.com/a?c=1"})
        |> json_response(201)

      {key, ck} = cache_key_fixture(ctx.account, ctx.project)
      archived!(ctx)
      id = hook["data"]["id"]

      rotated =
        ctx.sk_conn
        |> post_json(ppath("/webhooks/#{id}/rotate_secret"), %{})
        |> json_response(200)

      assert rotated["data"]["signing_secret"]
      assert ctx.sk_conn |> delete(ppath("/webhooks/#{id}")) |> response(204)
      assert ctx.sk_conn |> get(ppath("/webhooks")) |> json_response(200) |> Map.get("data") == []

      assert ctx.sk_conn |> delete(ppath("/cache-keys/#{key.id}")) |> response(204)

      assert api_conn(ck)
             |> get(ppath("/caches/entries"), %{"partial" => hex(:p)})
             |> json_response(401)

      assert ctx.sk_conn |> get(ppath()) |> json_response(200) |> get_in(["data", "archived_at"])
    end
  end

  describe "reads of an archived project" do
    test "show, lists and sk_-only reads answer as before", ctx do
      ctx.sk_conn |> post_json(ppath("/recipes"), recipe_attrs()) |> json_response(201)
      %{"number" => number} = create_cr(ctx.sk_conn, "old-app")

      paths = [
        ppath("/recipes"),
        ppath("/changes"),
        ppath("/releases"),
        ppath("/change-requests")
      ]

      before = for path <- paths, do: ctx.sk_conn |> get(path) |> json_response(200)
      archived!(ctx)

      assert ctx.sk_conn |> get(ppath()) |> json_response(200)
      assert ctx.pk_conn |> get(ppath()) |> json_response(200)
      assert for(path <- paths, do: ctx.sk_conn |> get(path) |> json_response(200)) == before

      for path <- [
            cr_path("old-app", number, "/review"),
            cr_path("old-app", number, "/tasks"),
            ppath("/caches"),
            ppath("/cache-keys"),
            ppath("/merge-queue")
          ] do
        assert ctx.sk_conn |> get(path) |> json_response(200), path
      end
    end
  end

  describe "listing" do
    test "lists leave archived projects out; archived=true lists only them", ctx do
      project_fixture(ctx.account, %{"slug" => "alpha"})
      project_fixture(ctx.account, %{"slug" => "beta"})
      ctx.sk_conn |> archive("beta") |> json_response(200)

      slugs = fn query ->
        ctx.sk_conn
        |> get("/api/v1/projects", query)
        |> json_response(200)
        |> Map.fetch!("data")
        |> Enum.map(& &1["slug"])
      end

      assert slugs.(%{}) == ["alpha", "old-app"]
      assert slugs.(%{"archived" => "false"}) == ["alpha", "old-app"]
      assert slugs.(%{"archived" => "true"}) == ["beta"]

      assert ctx.pk_conn |> get("/api/v1/projects", %{"archived" => "true"}) |> json_response(200)
    end

    test "an unreadable archived filter is 422 naming archived", ctx do
      for value <- ["yes", "1", ""] do
        body =
          ctx.sk_conn |> get("/api/v1/projects", %{"archived" => value}) |> json_response(422)

        assert body["errors"]["archived"]
      end
    end
  end

  describe "deleting an archived project" do
    test "follows the delete rule", ctx do
      recipe_fixture(ctx.project)
      archived!(ctx)

      body = ctx.sk_conn |> delete(ppath()) |> json_response(409)
      assert inspect(body) =~ "recipe"
      assert project_row(ctx.project).archived_at

      project_fixture(ctx.account, %{"slug" => "empty-app"})
      ctx.sk_conn |> archive("empty-app") |> json_response(200)
      assert ctx.sk_conn |> delete("/api/v1/projects/empty-app") |> response(204)
      assert ctx.sk_conn |> get("/api/v1/projects/empty-app") |> json_response(404)
    end
  end

  test "an archived project's slug stays taken", ctx do
    archived!(ctx)

    body =
      ctx.sk_conn |> post_json("/api/v1/projects", %{"slug" => "old-app"}) |> json_response(422)

    assert body["errors"]["slug"]

    assert [project] =
             Repo.all(
               from p in GoodFlows.Projects.Project,
                 where: p.account_id == ^ctx.account.id and p.slug == "old-app"
             )

    assert project.archived_at
  end

  test "the OpenAPI document describes archiving" do
    spec = ApiSpec.spec()
    paths = spec.paths

    for action <- ["archive", "unarchive"] do
      operation = paths["/api/v1/projects/{project}/#{action}"].post
      assert operation, action

      for status <- [200, 403, 404, 422],
          do: assert(Map.has_key?(operation.responses, status), "#{action} #{status}")
    end

    project = spec.components.schemas["Project"]
    assert Map.has_key?(project.properties, :archived_at)

    assert Enum.any?(paths["/api/v1/projects"].get.parameters, &(&1.name == :archived))

    encoded = Jason.encode!(spec)
    assert encoded =~ "project_archived"

    for {method, path} <- [
          {:post, "/api/v1/projects/{project}/recipes"},
          {:patch, "/api/v1/projects/{project}"},
          {:post, "/api/v1/projects/{project}/merge-leases/{lease_id}/heartbeat"},
          {:post, "/api/v1/projects/{project}/deployments"}
        ] do
      operation = Map.fetch!(paths[path], method)
      assert operation.responses[409], "#{method} #{path}"
      assert inspect(operation.responses[409], limit: :infinity) =~ "project_archived"
    end

    refute paths["/api/v1/projects/{project}/archive"].post.responses[409]
  end
end
