defmodule GoodFlowsWeb.Api.V1.DeploymentControllerTest do
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query, only: [from: 2]
  import GoodFlows.ChangeRequestFixtures, only: [post_json: 3]
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Caches.Keys
  alias GoodFlows.Deployments.Deployment
  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Releases.Release
  alias GoodFlows.Repo
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx do
    %{
      project:
        project_fixture(ctx.account, %{"slug" => "dep-#{System.unique_integer([:positive])}"})
    }
  end

  @commit String.duplicate("c", 40)
  @long_commit String.duplicate("d", 64)

  defp ppath(ctx, suffix), do: "/api/v1/projects/#{ctx.project.slug}" <> suffix

  defp release(ctx, version, opts \\ []) do
    ctx.sk_conn
    |> post_json(ppath(ctx, "/releases"), %{
      "version" => version,
      "commit" => Keyword.get(opts, :commit, @commit),
      "files" => []
    })
    |> json_response(201)

    if Keyword.get(opts, :publish, true) do
      ctx.sk_conn
      |> post_json(ppath(ctx, "/releases/#{version}/publish"), %{})
      |> json_response(200)
    end
  end

  defp deploy(ctx, version, environment, extra \\ %{}) do
    ctx.sk_conn
    |> post_json(
      ppath(ctx, "/deployments"),
      Map.merge(%{"version" => version, "environment" => environment}, extra)
    )
  end

  defp finish(ctx, id, status),
    do: post_json(ctx.sk_conn, ppath(ctx, "/deployments/#{id}/status"), %{"status" => status})

  defp events(ctx, type) do
    Repo.all(
      from e in Event,
        where: e.project_id == ^ctx.project.id and e.type == ^type,
        order_by: e.id
    )
  end

  defp environments(ctx),
    do: ctx.sk_conn |> get(ppath(ctx, "/environments")) |> json_response(200)

  describe "scenario 9: deploy a release and finish the deployment" do
    test "start, finish once, idempotent retry, 409, 422, 404 and the list", ctx do
      release(ctx, "1.0.0")
      release(ctx, "2.0.0", commit: @long_commit)

      started =
        ctx
        |> deploy("1.0.0", "production", %{"url" => "https://app.example.com"})
        |> json_response(201)

      assert_schema(started, "DeploymentResponse", ApiSpec.spec())

      assert %{
               "id" => id,
               "status" => "in_progress",
               "started_at" => started_at,
               "finished_at" => nil,
               "version" => "1.0.0",
               "commit" => @commit,
               "environment" => "production",
               "url" => "https://app.example.com"
             } = started["data"]

      assert started_at

      finished = ctx |> finish(id, "succeeded") |> json_response(200)
      assert_schema(finished, "DeploymentResponse", ApiSpec.spec())

      assert %{"status" => "succeeded", "finished_at" => finished_at, "commit" => @commit} =
               finished["data"]

      assert finished_at

      assert ctx |> finish(id, "succeeded") |> json_response(200) == finished
      assert length(events(ctx, "deployment_status_changed")) == 2

      assert %{"errors" => %{"detail" => detail}} =
               ctx |> finish(id, "failed") |> json_response(409)

      assert detail =~ "succeeded"
      assert length(events(ctx, "deployment_status_changed")) == 2

      other = ctx |> deploy("2.0.0", "staging") |> json_response(201)
      assert other["data"]["commit"] == @long_commit

      assert %{"errors" => %{"status" => [_]}} =
               ctx |> finish(other["data"]["id"], "done") |> json_response(422)

      assert %{"errors" => %{"status" => [_]}} =
               ctx |> finish(other["data"]["id"], "in_progress") |> json_response(422)

      failed = ctx |> finish(other["data"]["id"], "failed") |> json_response(200)
      assert %{"status" => "failed", "commit" => @long_commit} = failed["data"]

      assert ctx |> finish(Ecto.UUID.generate(), "succeeded") |> json_response(404)
      assert ctx |> finish("not-a-uuid", "succeeded") |> json_response(404)

      listed =
        ctx.sk_conn
        |> get(ppath(ctx, "/deployments?environment=production"))
        |> json_response(200)

      assert_schema(listed, "DeploymentListResponse", ApiSpec.spec())

      assert [
               %{
                 "id" => ^id,
                 "version" => "1.0.0",
                 "commit" => @commit,
                 "environment" => "production",
                 "status" => "succeeded",
                 "url" => "https://app.example.com",
                 "started_at" => ^started_at,
                 "finished_at" => ^finished_at
               }
             ] = listed["data"]

      assert list(ctx) == [failed["data"], finished["data"]]
    end

    test "list is newest first, paged, and filters by environment, version and status", ctx do
      release(ctx, "1.0.0")
      release(ctx, "2.0.0")
      a = ctx |> deploy("1.0.0", "production") |> json_response(201)
      b = ctx |> deploy("2.0.0", "staging") |> json_response(201)
      c = ctx |> deploy("2.0.0", "production") |> json_response(201)
      ctx |> finish(a["data"]["id"], "failed") |> json_response(200)

      ids = fn query ->
        ctx.sk_conn
        |> get(ppath(ctx, "/deployments" <> query))
        |> json_response(200)
        |> Map.fetch!("data")
        |> Enum.map(& &1["id"])
      end

      [a, b, c] = Enum.map([a, b, c], & &1["data"]["id"])
      assert ids.("") == [c, b, a]
      assert ids.("?version=2.0.0") == [c, b]
      assert ids.("?status=failed") == [a]
      assert ids.("?status=in_progress&environment=production") == [c]

      first = ctx.sk_conn |> get(ppath(ctx, "/deployments?limit=2")) |> json_response(200)
      assert Enum.map(first["data"], & &1["id"]) == [c, b]
      assert cursor = first["next_cursor"]

      second =
        ctx.sk_conn
        |> get(ppath(ctx, "/deployments?limit=2&cursor=#{cursor}"))
        |> json_response(200)

      assert Enum.map(second["data"], & &1["id"]) == [a]
      assert second["next_cursor"] == nil

      assert %{"errors" => %{"status" => [status_message]}} =
               ctx.sk_conn |> get(ppath(ctx, "/deployments?status=done")) |> json_response(422)

      assert status_message =~ "in_progress, succeeded or failed"
      assert ctx.sk_conn |> get(ppath(ctx, "/deployments?limit=0")) |> json_response(422)

      assert %{"errors" => %{"cursor" => [cursor_message]}} =
               ctx.sk_conn |> get(ppath(ctx, "/deployments?cursor=zz")) |> json_response(422)

      assert cursor_message =~ "pass the next_cursor of the previous page"
    end
  end

  defp start_body(extra) do
    Map.merge(
      %{
        "version" => "1.0.0",
        "environment" => "production",
        "url" => "https://app.example.com",
        "external_id" => "deploy:1"
      },
      extra
    )
  end

  defp start(ctx, body), do: post_json(ctx.sk_conn, ppath(ctx, "/deployments"), body)

  defp list(ctx, query \\ "") do
    ctx.sk_conn
    |> get(ppath(ctx, "/deployments" <> query))
    |> json_response(200)
    |> Map.fetch!("data")
  end

  describe "repeating a start with an external_id" do
    test "answers 200 with the stored deployment, finished or not, and one event", ctx do
      release(ctx, "1.0.0")
      external_id = String.duplicate("a1", 32) <> ":1"
      body = start_body(%{"external_id" => external_id})

      first = ctx |> start(body) |> json_response(201)
      assert_schema(first, "DeploymentResponse", ApiSpec.spec())

      assert %{
               "external_id" => ^external_id,
               "status" => "in_progress",
               "commit" => @commit
             } = first["data"]

      assert ctx |> start(body) |> json_response(200) == first

      owner = Repo.preload(ctx.sk_key, :account_user).account_user
      {_key, sk} = GoodFlows.AccountsFixtures.api_key_fixture(owner, %{type: :private})
      other_key = %{ctx | sk_conn: api_conn(sk)}
      assert other_key |> start(body) |> json_response(200) == first

      stored = Repo.get!(Deployment, first["data"]["id"])
      assert stored.api_key_id == ctx.sk_key.id
      assert list(ctx) == [first["data"]]
      assert [event] = events(ctx, "deployment_status_changed")
      refute Map.has_key?(event.data, "external_id")

      finished = ctx |> finish(first["data"]["id"], "succeeded") |> json_response(200)
      assert finished["data"]["external_id"] == external_id
      assert ctx |> start(body) |> json_response(200) == finished
      assert length(events(ctx, "deployment_status_changed")) == 2
    end

    test "another external_id, or another project, starts another deployment", ctx do
      release(ctx, "1.0.0")
      first = ctx |> start(start_body(%{})) |> json_response(201)
      second = ctx |> start(start_body(%{"external_id" => "deploy:2"})) |> json_response(201)

      other = %{ctx | project: project_fixture(ctx.account, %{"slug" => "dep-other"})}
      release(other, "1.0.0")
      third = other |> start(start_body(%{})) |> json_response(201)

      ids = Enum.map([first, second, third], & &1["data"]["id"])
      assert Enum.uniq(ids) == ids

      assert ctx |> start(start_body(%{})) |> json_response(200) == first
      assert other |> start(start_body(%{})) |> json_response(200) == third
    end

    test "the same external_id in another environment starts its own deployment", ctx do
      release(ctx, "1.0.0")
      staging_body = start_body(%{"environment" => "staging"})
      production = ctx |> start(start_body(%{})) |> json_response(201)
      staging = ctx |> start(staging_body) |> json_response(201)

      assert %{"environment" => "production", "id" => production_id} = production["data"]
      assert %{"environment" => "staging", "id" => staging_id} = staging["data"]
      assert production_id != staging_id

      assert ctx |> start(start_body(%{})) |> json_response(200) == production
      assert ctx |> start(staging_body) |> json_response(200) == staging

      assert %{"errors" => %{"deployment_id" => ^staging_id, "fields" => ["url"]}} =
               ctx |> start(Map.delete(staging_body, "url")) |> json_response(409)

      assert list(ctx) == [staging["data"], production["data"]]

      assert for(e <- events(ctx, "deployment_status_changed"), do: e.data["deployment_id"]) ==
               [production_id, staging_id]
    end

    test "another version or url is 409 and changes nothing", ctx do
      release(ctx, "1.0.0")
      release(ctx, "2.0.0")
      first = ctx |> start(start_body(%{})) |> json_response(201)
      id = first["data"]["id"]

      for {change, fields} <- [
            {%{"version" => "2.0.0"}, ["version"]},
            {%{"url" => "https://other.example.com"}, ["url"]},
            {%{"url" => nil}, ["url"]},
            {%{"version" => "2.0.0", "url" => nil}, ["version", "url"]}
          ] do
        conflict = ctx |> start(start_body(change)) |> json_response(409)
        assert_schema(conflict, "DeploymentConflictResponse", ApiSpec.spec())

        assert %{
                 "error" => "external_id_conflict",
                 "deployment_id" => ^id,
                 "fields" => ^fields,
                 "detail" => detail
               } = conflict["errors"]

        assert detail =~ id
        for field <- fields, do: assert(detail =~ field)
      end

      omitted = Map.delete(start_body(%{}), "url")
      assert %{"errors" => %{"fields" => ["url"]}} = ctx |> start(omitted) |> json_response(409)

      assert list(ctx) == [first["data"]]
      assert length(events(ctx, "deployment_status_changed")) == 1
    end

    test "an invalid body or unpublished version is 422, not 409", ctx do
      release(ctx, "1.0.0")
      ctx |> start(start_body(%{})) |> json_response(201)

      for {field, value} <- [{"version", "9.9.9"}, {"environment", ""}, {"url", "ftp://x"}] do
        assert %{"errors" => %{^field => [_]}} =
                 ctx |> start(start_body(%{field => value})) |> json_response(422)
      end

      too_deep = String.duplicate("[", 9) <> String.duplicate("]", 9)

      assert ctx |> start(too_deep) |> json_response(422) ==
               %{
                 "errors" => %{
                   "body" => [
                     "is nested deeper than the limit of 8 levels of objects and arrays; send a flatter document"
                   ]
                 }
               }
    end

    test "an omitted url equals null", ctx do
      release(ctx, "1.0.0")
      body = Map.delete(start_body(%{}), "url")
      first = ctx |> start(body) |> json_response(201)

      assert ctx |> start(Map.put(body, "url", nil)) |> json_response(200) == first

      assert %{"errors" => %{"fields" => ["url"]}} =
               ctx |> start(start_body(%{})) |> json_response(409)
    end
  end

  describe "external_id limits" do
    test "1 to 128 bytes of the allowed characters, case-sensitive", ctx do
      release(ctx, "1.0.0")

      for valid <- [String.duplicate("a", 128), "7", "case:a", "case:A", "a._:-Z9"] do
        started = ctx |> start(start_body(%{"external_id" => valid})) |> json_response(201)
        assert started["data"]["external_id"] == valid
      end

      for invalid <- [String.duplicate("a", 129), "", ":a", "a+b", "a b", "a\n", "é", 7, ["a"]] do
        assert %{"errors" => %{"external_id" => [_]}} =
                 ctx |> start(start_body(%{"external_id" => invalid})) |> json_response(422)
      end

      assert length(list(ctx)) == 5
    end

    test "starts without an external_id, or with null, each store a deployment", ctx do
      release(ctx, "1.0.0")
      body = Map.delete(start_body(%{}), "external_id")

      started =
        for body <- [body, body, Map.put(body, "external_id", nil)] do
          response = ctx |> start(body) |> json_response(201)
          assert_schema(response, "DeploymentResponse", ApiSpec.spec())
          assert {:ok, nil} = Map.fetch(response["data"], "external_id")
          response["data"]
        end

      assert started |> Enum.uniq_by(& &1["id"]) |> length() == 3
      assert Enum.reverse(list(ctx)) == started

      finished = ctx |> finish(hd(started)["id"], "failed") |> json_response(200)
      assert {:ok, nil} = Map.fetch(finished["data"], "external_id")
    end
  end

  describe "the external_id filter" do
    test "finds exactly the deployment with that external_id", ctx do
      release(ctx, "1.0.0")

      for id <- ["find:1", "find:2", nil],
          do: ctx |> start(start_body(%{"external_id" => id})) |> json_response(201)

      assert [%{"external_id" => "find:1"} = found] = list(ctx, "?external_id=find:1")
      assert list(ctx, "?external_id=find:1&environment=production") == [found]
      assert list(ctx, "?external_id=find:1&environment=staging") == []
      assert list(ctx, "?external_id=find:3") == []
      assert list(ctx, "?external_id=FIND:1") == []

      assert ctx.pk_conn
             |> get(ppath(ctx, "/deployments?external_id=find:1"))
             |> json_response(200)
             |> Map.fetch!("data") == [found]
    end

    test "finds one deployment per environment, or one with environment", ctx do
      release(ctx, "1.0.0")

      [production, staging] =
        for name <- ["production", "staging"] do
          body = start_body(%{"environment" => name})
          (ctx |> start(body) |> json_response(201))["data"]
        end

      ctx |> start(start_body(%{"external_id" => "deploy:2"})) |> json_response(201)

      assert list(ctx, "?external_id=deploy:1") == [staging, production]
      assert list(ctx, "?external_id=deploy:1&environment=production") == [production]
      assert list(ctx, "?external_id=deploy:1&environment=staging") == [staging]
    end

    test "a malformed value is 422", ctx do
      for value <- ["a%20b", "", "a+b", "a%0A", String.duplicate("a", 129)] do
        assert %{"errors" => %{"external_id" => [_]}} =
                 ctx.sk_conn
                 |> get(ppath(ctx, "/deployments?external_id=#{value}"))
                 |> json_response(422)
      end
    end
  end

  describe "scenario 10: environments show only succeeded deployments" do
    test "in_progress and failed deployments never become current", ctx do
      release(ctx, "1.0.0")
      release(ctx, "1.1.0", commit: @long_commit)

      prod = ctx |> deploy("1.0.0", "production") |> json_response(201)
      ctx |> finish(prod["data"]["id"], "succeeded") |> json_response(200)
      newer = ctx |> deploy("1.1.0", "production") |> json_response(201)
      staging = ctx |> deploy("1.0.0", "staging") |> json_response(201)
      ctx |> finish(staging["data"]["id"], "failed") |> json_response(200)

      body = environments(ctx)
      assert_schema(body, "EnvironmentListResponse", ApiSpec.spec())

      assert [
               %{"name" => "production", "current" => current},
               %{"name" => "staging", "current" => nil}
             ] = body["data"]

      assert %{"version" => "1.0.0", "commit" => @commit} = current
      assert current["deployment_id"] == prod["data"]["id"]

      done = ctx |> finish(newer["data"]["id"], "succeeded") |> json_response(200)

      assert [%{"name" => "production", "current" => current}, %{"name" => "staging"}] =
               environments(ctx)["data"]

      assert current == %{
               "version" => "1.1.0",
               "commit" => @long_commit,
               "deployment_id" => newer["data"]["id"],
               "deployed_at" => done["data"]["finished_at"]
             }
    end

    test "current is the succeeded deployment that finished last (D18)", ctx do
      release(ctx, "1.0.0")
      release(ctx, "2.0.0", commit: @long_commit)
      first = ctx |> deploy("1.0.0", "production") |> json_response(201)
      second = ctx |> deploy("2.0.0", "production") |> json_response(201)
      ctx |> finish(second["data"]["id"], "succeeded") |> json_response(200)

      assert [%{"current" => %{"version" => "2.0.0", "commit" => @long_commit}}] =
               environments(ctx)["data"]

      ctx |> finish(first["data"]["id"], "succeeded") |> json_response(200)

      assert [%{"current" => %{"version" => "1.0.0", "commit" => @commit} = current}] =
               environments(ctx)["data"]

      assert current["deployment_id"] == first["data"]["id"]
    end

    test "a project with no deployments has no environments", ctx do
      assert environments(ctx) == %{"data" => []}
    end
  end

  describe "scenario 11: keys and bad input on deployment routes" do
    test "pk_ writes 403, reads 200; ck_ 403; no key 401; other account 404", ctx do
      release(ctx, "1.0.0")
      started = ctx |> deploy("1.0.0", "production") |> json_response(201)
      id = started["data"]["id"]

      assert ctx.pk_conn
             |> post_json(ppath(ctx, "/deployments"), %{
               "version" => "1.0.0",
               "environment" => "qa"
             })
             |> json_response(403)

      assert ctx.pk_conn
             |> post_json(ppath(ctx, "/deployments/#{id}/status"), %{"status" => "failed"})
             |> json_response(403)

      assert ctx.pk_conn |> get(ppath(ctx, "/deployments")) |> json_response(200)
      assert ctx.pk_conn |> get(ppath(ctx, "/environments")) |> json_response(200)

      assert build_conn()
             |> put_req_header("accept", "application/json")
             |> get(ppath(ctx, "/deployments"))
             |> json_response(401)

      for path <- ["/deployments", "/environments"] do
        assert ctx.other_conn |> get(ppath(ctx, path)) |> json_response(404)
      end

      assert ctx.other_conn
             |> post_json(ppath(ctx, "/deployments/#{id}/status"), %{"status" => "failed"})
             |> json_response(404)

      owner = Repo.preload(ctx.sk_key, :account_user).account_user

      {revoked_key, revoked_sk} =
        GoodFlows.AccountsFixtures.api_key_fixture(owner, %{type: :private})

      assert api_conn(revoked_sk) |> get(ppath(ctx, "/deployments")) |> json_response(200)
      {:ok, _revoked} = GoodFlows.Accounts.revoke_api_key(revoked_key)
      assert api_conn(revoked_sk) |> get(ppath(ctx, "/deployments")) |> json_response(401)

      {:ok, {_key, ck}} = Keys.mint(owner, ctx.project, %{"access" => "read_write"})

      for conn <- [
            api_conn(ck) |> get(ppath(ctx, "/deployments")),
            api_conn(ck) |> get(ppath(ctx, "/environments")),
            api_conn(ck)
            |> post_json(ppath(ctx, "/deployments"), %{
              "version" => "1.0.0",
              "environment" => "qa"
            }),
            api_conn(ck)
            |> post_json(ppath(ctx, "/deployments/#{id}/status"), %{"status" => "failed"})
          ] do
        assert json_response(conn, 403)
      end

      assert ctx.sk_conn |> get(ppath(ctx, "/deployments")) |> json_response(200)

      assert [%{"status" => "in_progress"}] =
               ctx.sk_conn
               |> get(ppath(ctx, "/deployments"))
               |> json_response(200)
               |> Map.fetch!("data")
    end

    test "a start answers 401, then 403, then the project's 422 or 404, then its body", ctx do
      release(ctx, "1.0.0")
      no_key = put_req_header(build_conn(), "accept", "application/json")
      unknown = "/api/v1/projects/no-such-project/deployments"
      invalid = "/api/v1/projects/Not%20A%20Slug/deployments"

      for path <- [ppath(ctx, "/deployments"), unknown, invalid] do
        refused = post_json(no_key, path, "{")
        assert json_response(refused, 401)
        assert get_resp_header(refused, "www-authenticate") == ["Bearer"]
        assert ctx.pk_conn |> post_json(path, "{") |> json_response(403)
      end

      assert ctx.other_conn |> post_json(ppath(ctx, "/deployments"), "{") |> json_response(404)
      assert ctx.sk_conn |> post_json(unknown, "{") |> json_response(404)

      assert %{"errors" => %{"project" => [_]}} =
               ctx.sk_conn |> post_json(invalid, "{") |> json_response(422)

      assert ctx.sk_conn |> post_json(ppath(ctx, "/deployments"), "{") |> json_response(400)
      assert list(ctx) == []
    end

    test "a draft or unknown version, bad environment and bad url are 422", ctx do
      release(ctx, "1.0.0")
      release(ctx, "5.0.0", publish: false)

      for version <- ["5.0.0", "9.9.9", 7] do
        assert %{"errors" => %{"version" => [_]}} =
                 ctx |> deploy(version, "production") |> json_response(422)
      end

      for env <- ["", "   ", "a\nb", String.duplicate("e", 65), 3] do
        assert %{"errors" => %{"environment" => [_]}} =
                 ctx |> deploy("1.0.0", env) |> json_response(422)
      end

      long = "https://example.com/" <> String.duplicate("a", 2_049 - 20)
      assert byte_size(long) == 2_049

      for url <- ["ftp://x", "https://", "not a url", long, 5] do
        assert %{"errors" => %{"url" => [_]}} =
                 ctx |> deploy("1.0.0", "production", %{"url" => url}) |> json_response(422)
      end

      ok = "https://example.com/" <> String.duplicate("a", 2_048 - 20)

      assert ctx |> deploy("1.0.0", "production", %{"url" => ok}) |> json_response(201)

      assert ctx
             |> deploy("1.0.0", "production", %{"url" => "http://x.test"})
             |> json_response(201)

      assert %{"errors" => %{"body" => [_]}} =
               ctx |> deploy("1.0.0", "production", %{"extra" => 1}) |> json_response(422)

      assert length(events(ctx, "deployment_status_changed")) == 2
    end

    test "a release that a deployment names cannot be deleted", ctx do
      release(ctx, "1.0.0")
      ctx |> deploy("1.0.0", "production") |> json_response(201)

      assert %{"errors" => %{"detail" => detail}} =
               ctx.sk_conn |> delete(ppath(ctx, "/releases/1.0.0")) |> json_response(409)

      assert detail =~ "Deployments"
      assert detail =~ "Publish a new version instead"
      assert ctx.sk_conn |> get(ppath(ctx, "/releases/1.0.0")) |> json_response(200)
      assert Repo.get_by(Release, project_id: ctx.project.id, version: "1.0.0")
    end
  end

  describe "scenario 12: deployment events reach the feed" do
    test "start and finish record deployment_status_changed with number null", ctx do
      ctx.sk_conn
      |> post_json(ppath(ctx, "/webhooks"), %{
        "url" => "http://127.0.0.1:9/hook",
        "types" => ["release_published", "deployment_status_changed"]
      })
      |> json_response(201)

      release(ctx, "4.0.0")
      started = ctx |> deploy("4.0.0", "qa") |> json_response(201)
      id = started["data"]["id"]
      ctx |> finish(id, "succeeded") |> json_response(200)

      assert [start, done] = events(ctx, "deployment_status_changed")

      assert start.data == %{
               "deployment_id" => id,
               "version" => "4.0.0",
               "environment" => "qa",
               "from" => nil,
               "to" => "in_progress"
             }

      assert done.data == %{
               "deployment_id" => id,
               "version" => "4.0.0",
               "environment" => "qa",
               "from" => "in_progress",
               "to" => "succeeded"
             }

      for event <- [start, done] do
        assert event.change_request_number == nil
        assert event.actor_key_id == ctx.sk_key.id
        assert event.actor_channel == "cli"
      end

      [published] = events(ctx, "release_published")

      %{rows: outbox} =
        Repo.query!("SELECT event_id FROM project_webhook_outbox ORDER BY event_id")

      assert Enum.sort([published.id, start.id, done.id]) --
               List.flatten(outbox) == []

      feed = ctx.sk_conn |> get(ppath(ctx, "/events")) |> json_response(200)

      assert ["release_published", "deployment_status_changed", "deployment_status_changed"] =
               feed["data"]
               |> Enum.map(& &1["type"])
               |> Enum.filter(&(&1 in ~w(release_published deployment_status_changed)))
    end
  end

  describe "scenario 13: deployments block project deletion" do
    test "409 while a deployment exists, and nothing is deleted", ctx do
      release(ctx, "1.0.0")
      ctx |> deploy("1.0.0", "production") |> json_response(201)

      assert %{"errors" => %{"detail" => detail}} =
               ctx.sk_conn |> delete(ppath(ctx, "")) |> json_response(409)

      assert detail =~ "deployments are kept as history"
      assert ctx.sk_conn |> get(ppath(ctx, "")) |> json_response(200)

      assert [_] =
               ctx.sk_conn
               |> get(ppath(ctx, "/deployments"))
               |> json_response(200)
               |> Map.fetch!("data")
    end
  end
end
