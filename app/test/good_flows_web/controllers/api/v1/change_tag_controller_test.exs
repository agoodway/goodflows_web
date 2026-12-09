defmodule GoodFlowsWeb.Api.V1.ChangeTagControllerTest do
  # Creating, listing, renaming, recoloring and deleting a project's tags,
  # the 500-tag limit, key access, and what a delete does to linked changes.
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.ChangeTags.Tag
  alias GoodFlows.Repo
  alias GoodFlows.StoredChanges.Change
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx, do: %{project: project_fixture(ctx.account)}

  defp tpath(ctx, suffix \\ ""), do: "/api/v1/projects/#{ctx.project.slug}/tags#{suffix}"

  defp create(conn, ctx, body), do: post_json(conn, tpath(ctx), body)

  defp patch_json(conn, path, body) do
    conn
    |> put_req_header("content-type", "application/json")
    |> patch(path, Jason.encode!(body))
  end

  defp dispatch_body(conn, :post, path, body), do: post(conn, path, body)
  defp dispatch_body(conn, :patch, path, body), do: patch(conn, path, body)

  defp list(ctx), do: ctx.sk_conn |> get(tpath(ctx)) |> json_response(200) |> Map.fetch!("data")

  defp tag_count(project),
    do: Repo.aggregate(from(t in Tag, where: t.project_id == ^project.id), :count)

  describe "create and list" do
    test "creates tags with a default color and lists them by name ignoring case", ctx do
      first = ctx.sk_conn |> create(ctx, %{"name" => "  Backend "}) |> json_response(201)
      assert_schema(first, "ChangeTagResponse", ApiSpec.spec())
      assert first["data"] == %{"name" => "Backend", "color" => "gray"}

      second = ctx.sk_conn |> create(ctx, %{"name" => "ui", "color" => "blue"})
      assert json_response(second, 201)["data"] == %{"name" => "ui", "color" => "blue"}

      ctx.sk_conn |> create(ctx, %{"name" => "api"}) |> json_response(201)

      listed = ctx.sk_conn |> get(tpath(ctx)) |> json_response(200)
      assert_schema(listed, "ChangeTagListResponse", ApiSpec.spec())
      assert Enum.map(listed["data"], & &1["name"]) == ["api", "Backend", "ui"]
    end

    test "a name another tag has, ignoring case, is 409 tag_exists with that tag", ctx do
      ctx.sk_conn |> create(ctx, %{"name" => "Backend"}) |> json_response(201)

      conflict = ctx.sk_conn |> create(ctx, %{"name" => "backend", "color" => "red"})
      body = json_response(conflict, 409)
      assert_schema(body, "ChangeTagConflictResponse", ApiSpec.spec())

      assert %{"error" => "tag_exists", "name" => "Backend", "color" => "gray"} =
               body["errors"]

      assert [%{"name" => "Backend", "color" => "gray"}] = list(ctx)
    end

    test "refuses invalid names, colors and bodies on the field at fault", ctx do
      for {body, field} <- [
            {%{"name" => "a,b"}, "name"},
            {%{"name" => ".."}, "name"},
            {%{"name" => "."}, "name"},
            {%{"name" => "   "}, "name"},
            {%{"name" => String.duplicate("x", 51)}, "name"},
            {%{"name" => "tab\there"}, "name"},
            {%{"name" => "a\u0085b"}, "name"},
            {%{"name" => "a\u007Fb"}, "name"},
            {%{"name" => 7}, "name"},
            {%{"name" => "ok", "color" => "#ff0000"}, "color"},
            {%{"name" => "ok", "color" => nil}, "color"},
            {%{"color" => "red"}, "name"},
            {%{"name" => "ok", "extra" => 1}, "body"},
            {["ok"], "body"}
          ] do
        errors = ctx.sk_conn |> create(ctx, body) |> json_response(422) |> Map.fetch!("errors")
        assert Map.has_key?(errors, field), "#{inspect(body)}: #{inspect(errors)}"
      end

      assert list(ctx) == []

      # 50 characters after trimming is allowed, as is a dot with letters.
      ctx.sk_conn |> create(ctx, %{"name" => String.duplicate("x", 50)}) |> json_response(201)
      ctx.sk_conn |> create(ctx, %{"name" => ".env"}) |> json_response(201)
    end
  end

  describe "the 500-tag limit" do
    test "the 501st tag is 422 tag_limit, and a known name is still tag_exists", ctx do
      now = DateTime.utc_now()

      Repo.insert_all(
        Tag,
        for n <- 1..500 do
          %{
            id: Ecto.UUID.generate(),
            project_id: ctx.project.id,
            name: "t#{n}",
            color: "gray",
            inserted_at: now,
            updated_at: now
          }
        end
      )

      limit = ctx.sk_conn |> create(ctx, %{"name" => "one-more"}) |> json_response(422)
      assert_schema(limit, "ChangeTagLimitResponse", ApiSpec.spec())
      assert limit["errors"]["error"] == "tag_limit"
      assert tag_count(ctx.project) == 500

      exists = ctx.sk_conn |> create(ctx, %{"name" => "T7"}) |> json_response(409)
      assert exists["errors"]["error"] == "tag_exists"

      # The body is checked before the limit.
      invalid = ctx.sk_conn |> create(ctx, %{"name" => "a,b"}) |> json_response(422)
      assert invalid["errors"]["name"]
    end
  end

  describe "rename and recolor" do
    setup ctx do
      ctx.sk_conn |> create(ctx, %{"name" => "Backend"}) |> json_response(201)
      ctx.sk_conn |> create(ctx, %{"name" => "ui", "color" => "blue"}) |> json_response(201)
      :ok
    end

    test "renames and recolors a tag named in any case", ctx do
      renamed =
        ctx.sk_conn
        |> patch_json(tpath(ctx, "/BACKEND"), %{"name" => "api", "color" => "green"})
        |> json_response(200)

      assert_schema(renamed, "ChangeTagResponse", ApiSpec.spec())
      assert renamed["data"] == %{"name" => "api", "color" => "green"}

      conflict =
        ctx.sk_conn |> patch_json(tpath(ctx, "/api"), %{"name" => "UI"}) |> json_response(409)

      assert %{"error" => "tag_exists", "name" => "ui", "color" => "blue"} = conflict["errors"]

      assert list(ctx) == [
               %{"name" => "api", "color" => "green"},
               %{"name" => "ui", "color" => "blue"}
             ]

      # Changing only the case of its own name is allowed.
      assert ctx.sk_conn |> patch_json(tpath(ctx, "/ui"), %{"name" => "UI"}) |> json_response(200)
    end

    test "a name with a space is addressed percent-encoded", ctx do
      ctx.sk_conn |> create(ctx, %{"name" => "needs review"}) |> json_response(201)

      recolored =
        ctx.sk_conn
        |> patch_json(tpath(ctx, "/needs%20review"), %{"color" => "pink"})
        |> json_response(200)

      assert recolored["data"] == %{"name" => "needs review", "color" => "pink"}

      ctx.sk_conn |> create(ctx, %{"name" => "ci/cd"}) |> json_response(201)
      assert ctx.sk_conn |> delete(tpath(ctx, "/CI%2FCD")) |> response(204)
      refute Enum.any?(list(ctx), &(&1["name"] == "ci/cd"))
    end

    test "an edit that changes nothing answers 200 and writes nothing", ctx do
      before = Repo.get_by!(Tag, project_id: ctx.project.id, name: "ui")

      same =
        ctx.sk_conn
        |> patch_json(tpath(ctx, "/ui"), %{"name" => "ui", "color" => "blue"})
        |> json_response(200)

      assert same["data"] == %{"name" => "ui", "color" => "blue"}
      assert Repo.get!(Tag, before.id).updated_at == before.updated_at
    end

    test "refuses invalid bodies and unknown names", ctx do
      for body <- [%{}, %{"color" => "#fff"}, %{"name" => "a,b"}, %{"name" => ".."}, %{"x" => 1}] do
        assert ctx.sk_conn |> patch_json(tpath(ctx, "/ui"), body) |> json_response(422)
      end

      missing =
        ctx.sk_conn
        |> patch_json(tpath(ctx, "/no-such"), %{"color" => "red"})
        |> json_response(404)

      assert missing["errors"]["detail"] =~ ~s("no-such")
      assert missing["errors"]["detail"] =~ "GET /api/v1/projects/:project/tags"

      assert list(ctx) == [
               %{"name" => "Backend", "color" => "gray"},
               %{"name" => "ui", "color" => "blue"}
             ]
    end
  end

  describe "strict JSON bodies" do
    setup ctx do
      ctx.sk_conn |> create(ctx, %{"name" => "ui"}) |> json_response(201)
      :ok
    end

    test "create and rename refuse oversized, non-JSON, encoded and malformed bodies", ctx do
      huge = Jason.encode!(%{"name" => "big", "color" => String.duplicate("x", 70_000)})
      valid = Jason.encode!(%{"name" => "fresh"})

      for {method, path} <- [{:post, tpath(ctx)}, {:patch, tpath(ctx, "/ui")}] do
        send_body = fn conn, type, body ->
          conn |> put_req_header("content-type", type) |> dispatch_body(method, path, body)
        end

        assert send_body.(ctx.sk_conn, "application/json", huge) |> json_response(413)
        assert send_body.(ctx.sk_conn, "text/plain", valid) |> json_response(415)

        assert ctx.sk_conn
               |> put_req_header("content-encoding", "gzip")
               |> send_body.("application/json", valid)
               |> json_response(415)

        assert send_body.(ctx.sk_conn, "application/json", "{") |> json_response(400)
      end

      assert list(ctx) == [%{"name" => "ui", "color" => "gray"}]
    end
  end

  describe "rename decision order" do
    setup ctx do
      for name <- ~w(ui Backend),
          do: ctx.sk_conn |> create(ctx, %{"name" => name}) |> json_response(201)

      :ok
    end

    test "403, then 404, then 422, then 409 tag_exists", ctx do
      bad = %{"name" => "Backend", "color" => "#fff"}

      assert ctx.pk_conn |> patch_json(tpath(ctx, "/no-such"), bad) |> json_response(403)
      assert ctx.sk_conn |> patch_json(tpath(ctx, "/no-such"), bad) |> json_response(404)
      assert ctx.sk_conn |> patch_json(tpath(ctx, "/ui"), bad) |> json_response(422)

      assert %{"errors" => %{"error" => "tag_exists"}} =
               ctx.sk_conn
               |> patch_json(tpath(ctx, "/ui"), %{"name" => "backend"})
               |> json_response(409)

      assert list(ctx) == [
               %{"name" => "Backend", "color" => "gray"},
               %{"name" => "ui", "color" => "gray"}
             ]
    end
  end

  describe "delete" do
    test "removes the tag from every linked change and deletes it", ctx do
      ctx.sk_conn |> create(ctx, %{"name" => "api"}) |> json_response(201)
      ctx.sk_conn |> create(ctx, %{"name" => "ui"}) |> json_response(201)

      for id <- ~w(add-login add-logout) do
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{ctx.project.slug}/changes", %{"id" => id, "title" => id})
        |> json_response(201)
      end

      tags =
        Map.new(
          Repo.all(from t in Tag, where: t.project_id == ^ctx.project.id),
          &{&1.name, &1.id}
        )

      changes = Repo.all(from c in Change, where: c.project_id == ^ctx.project.id, select: c.id)

      Repo.insert_all(
        "stored_change_tags",
        for change <- changes, name <- ~w(api ui) do
          %{stored_change_id: Ecto.UUID.dump!(change), tag_id: Ecto.UUID.dump!(tags[name])}
        end
      )

      assert ctx.sk_conn |> delete(tpath(ctx, "/API")) |> response(204)

      assert list(ctx) == [%{"name" => "ui", "color" => "gray"}]

      links =
        Repo.all(
          from l in "stored_change_tags",
            where: l.stored_change_id in type(^changes, {:array, :binary_id}),
            select: {type(l.stored_change_id, :binary_id), type(l.tag_id, :binary_id)}
        )

      assert Enum.sort(links) == Enum.sort(for change <- changes, do: {change, tags["ui"]})
      assert length(changes) == 2

      missing = ctx.sk_conn |> delete(tpath(ctx, "/no-such")) |> json_response(404)
      assert missing["errors"]["detail"] =~ ~s("no-such")
      assert missing["errors"]["detail"] =~ "GET /api/v1/projects/:project/tags"
      assert ctx.sk_conn |> delete(tpath(ctx, "/api")) |> json_response(404)
    end

    test "deleting a project deletes its tags", ctx do
      other = project_fixture(ctx.account)

      ctx.sk_conn
      |> post_json("/api/v1/projects/#{other.slug}/tags", %{"name" => "temp"})
      |> json_response(201)

      assert tag_count(other) == 1

      assert ctx.sk_conn |> delete("/api/v1/projects/#{other.slug}") |> response(204)
      assert tag_count(other) == 0
    end
  end

  describe "key access" do
    setup ctx do
      ctx.sk_conn |> create(ctx, %{"name" => "frontend"}) |> json_response(201)
      :ok
    end

    test "public keys list tags but every write is 403 and changes nothing", ctx do
      assert ctx.pk_conn |> get(tpath(ctx)) |> json_response(200) == %{"data" => list(ctx)}

      assert ctx.pk_conn |> create(ctx, %{"name" => "x"}) |> json_response(403)

      assert ctx.pk_conn
             |> patch_json(tpath(ctx, "/frontend"), %{"color" => "red"})
             |> json_response(403)

      assert ctx.pk_conn |> delete(tpath(ctx, "/frontend")) |> json_response(403)

      # A public create is 403 before its body is checked.
      assert ctx.pk_conn |> create(ctx, %{"name" => "a,b"}) |> json_response(403)

      assert list(ctx) == [%{"name" => "frontend", "color" => "gray"}]
    end

    test "any private key of the account writes, and another account's keys see 404", ctx do
      assert ctx.member_sk_conn |> create(ctx, %{"name" => "member-made"}) |> json_response(201)
      assert ctx.other_conn |> get(tpath(ctx)) |> json_response(404)
      assert ctx.other_conn |> create(ctx, %{"name" => "x"}) |> json_response(404)
    end
  end
end
