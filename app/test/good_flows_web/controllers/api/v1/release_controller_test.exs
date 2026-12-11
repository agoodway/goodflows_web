defmodule GoodFlowsWeb.Api.V1.ReleaseControllerTest do
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query, only: [from: 2]
  import GoodFlows.ChangeRequestFixtures, only: [post_json: 3]
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Caches.Keys
  alias GoodFlows.Caches.ObjectStore
  alias GoodFlows.Caches.ObjectStore.Fake
  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Releases.{Release, ReleaseFile, Sweep}
  alias GoodFlows.Repo
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx do
    %{
      project:
        project_fixture(ctx.account, %{"slug" => "rel-#{System.unique_integer([:positive])}"})
    }
  end

  @commit String.duplicate("a", 40)
  @commit2 String.duplicate("b", 64)

  defp rpath(ctx, suffix \\ ""), do: "/api/v1/projects/#{ctx.project.slug}/releases" <> suffix

  defp file(name, bytes, type \\ "application/gzip") do
    %{
      "name" => name,
      "size" => byte_size(bytes),
      "sha256" => :sha256 |> :crypto.hash(bytes) |> Base.encode16(case: :lower),
      "content_type" => type
    }
  end

  defp body(version, files, opts \\ []) do
    %{"version" => version, "commit" => Keyword.get(opts, :commit, @commit), "files" => files}
    |> then(&if(notes = opts[:notes], do: Map.put(&1, "notes", notes), else: &1))
  end

  defp upload(uploads, name, bytes) do
    upload = Enum.find(uploads, &(&1["name"] == name))
    :ok = Fake.put(upload["upload_url"], upload["upload_headers"], bytes)
  end

  defp events(ctx, type) do
    Repo.all(
      from e in Event,
        where: e.project_id == ^ctx.project.id and e.type == ^type,
        order_by: e.id
    )
  end

  describe "scenario 1: create, upload, publish and download" do
    test "a draft with uploads becomes published and its file downloads", ctx do
      bytes = :crypto.strong_rand_bytes(1024)

      created =
        ctx.sk_conn
        |> post_json(rpath(ctx), body("1.0.0", [file("app.tar.gz", bytes)], notes: "# Hello"))
        |> json_response(201)

      assert_schema(created, "ReleaseResponse", ApiSpec.spec())
      data = created["data"]
      assert %{"status" => "draft", "version" => "1.0.0", "notes" => "# Hello"} = data
      assert [%{"name" => "app.tar.gz"} = up] = data["uploads"]
      assert up["upload_url"] =~ Fake.signature()
      assert up["upload_headers"]["content-length"] == "1024"
      assert up["upload_url_expires_at"]

      upload(data["uploads"], "app.tar.gz", bytes)

      published =
        ctx.sk_conn |> post_json(rpath(ctx, "/1.0.0/publish"), %{}) |> json_response(200)

      assert_schema(published, "ReleaseResponse", ApiSpec.spec())
      assert %{"status" => "published", "published_at" => at} = published["data"]
      assert at

      conn = ctx.sk_conn |> get(rpath(ctx, "/1.0.0/files/app.tar.gz"))
      assert conn.status == 302
      [location] = get_resp_header(conn, "location")
      assert location =~ Fake.signature()
      object_key = location |> URI.parse() |> Map.fetch!(:path) |> String.trim_leading("/")
      sha = :sha256 |> :crypto.hash(bytes) |> Base.encode16(case: :lower)
      assert ObjectStore.check(object_key, 1024, sha) == :ok

      assert [event] = events(ctx, "release_published")
      assert event.change_request_number == nil
      assert event.data == %{"version" => "1.0.0", "commit" => @commit, "file_count" => 1}
      assert event.actor_key_id == ctx.sk_key.id
      assert event.actor_channel == "cli"

      # publishing again returns it and records no second event
      again = ctx.sk_conn |> post_json(rpath(ctx, "/1.0.0/publish"), %{}) |> json_response(200)
      assert again["data"]["status"] == "published"
      assert length(events(ctx, "release_published")) == 1
    end

    test "a draft reports when it expires, a published release null", ctx do
      bytes = "abc"

      created =
        ctx.sk_conn
        |> post_json(rpath(ctx), body("1.2.0", [file("a.bin", bytes)]))
        |> json_response(201)

      {:ok, expires_at, 0} = DateTime.from_iso8601(created["data"]["expires_at"])
      hours = DateTime.diff(expires_at, DateTime.utc_now(), :second) / 3600
      assert hours > 23.9 and hours <= 24

      shown = ctx.pk_conn |> get(rpath(ctx, "/1.2.0")) |> json_response(200)
      assert shown["data"]["expires_at"] == created["data"]["expires_at"]

      upload(created["data"]["uploads"], "a.bin", bytes)

      published =
        ctx.sk_conn |> post_json(rpath(ctx, "/1.2.0/publish"), %{}) |> json_response(200)

      assert published["data"]["expires_at"] == nil

      assert (ctx.pk_conn
              |> get(rpath(ctx, "/1.2.0"))
              |> json_response(200))["data"]["expires_at"] == nil
    end

    test "publish answers 503 with retry-after while the store is unreachable", ctx do
      bytes = "abc"

      created =
        ctx.sk_conn
        |> post_json(rpath(ctx), body("1.3.0", [file("a.bin", bytes)]))
        |> json_response(201)

      upload(created["data"]["uploads"], "a.bin", bytes)
      Fake.fail(:head, "releases/")

      try do
        conn = ctx.sk_conn |> post_json(rpath(ctx, "/1.3.0/publish"), %{})
        assert json_response(conn, 503)
        assert get_resp_header(conn, "retry-after") != []
      after
        Fake.heal(:head, "releases/")
      end

      assert (ctx.pk_conn |> get(rpath(ctx, "/1.3.0")) |> json_response(200))["data"]["status"] ==
               "draft"
    end
  end

  describe "scenario 2: publish refuses a missing or wrong file" do
    test "422 names the missing file, the release stays a draft", ctx do
      a = "aaaa"
      b = "bbbbbb"

      created =
        ctx.sk_conn
        |> post_json(rpath(ctx), body("1.1.0", [file("a.bin", a), file("b.bin", b)]))
        |> json_response(201)

      upload(created["data"]["uploads"], "a.bin", a)

      assert %{"errors" => %{"files" => [message]}} =
               ctx.sk_conn |> post_json(rpath(ctx, "/1.1.0/publish"), %{}) |> json_response(422)

      assert message =~ "b.bin"
      refute message =~ "a.bin"

      assert ctx.sk_conn
             |> get(rpath(ctx, "/1.1.0"))
             |> json_response(200)
             |> get_in(["data", "status"]) ==
               "draft"

      assert ctx.sk_conn |> get(rpath(ctx, "/1.1.0/files/a.bin")) |> json_response(404)
      assert events(ctx, "release_published") == []

      upload(created["data"]["uploads"], "b.bin", b)

      assert %{"data" => %{"status" => "published"}} =
               ctx.sk_conn |> post_json(rpath(ctx, "/1.1.0/publish"), %{}) |> json_response(200)
    end

    test "422 names a file whose object differs in size or SHA-256, the release stays a draft",
         ctx do
      a = "aaaa"
      b = "bbbbbb"

      ctx.sk_conn
      |> post_json(rpath(ctx), body("1.3.0", [file("a.bin", a), file("b.bin", b)]))
      |> json_response(201)

      keys =
        Map.new(
          Repo.all(
            from f in ReleaseFile,
              join: r in assoc(f, :release),
              where: r.project_id == ^ctx.project.id and r.version == "1.3.0",
              select: {f.name, f.object_key}
          )
        )

      checksum = fn bytes -> :sha256 |> :crypto.hash(bytes) |> Base.encode64() end
      # a.bin has the declared SHA-256 but a different size, b.bin the
      # declared size but different bytes.
      :ok = Fake.put_object(keys["a.bin"], byte_size(a) + 1, checksum.(a))
      :ok = Fake.put_object(keys["b.bin"], byte_size(b), checksum.("other!"))

      assert %{"errors" => %{"files" => [message]}} =
               ctx.sk_conn |> post_json(rpath(ctx, "/1.3.0/publish"), %{}) |> json_response(422)

      assert message =~ "a.bin"
      assert message =~ "b.bin"

      assert ctx.sk_conn
             |> get(rpath(ctx, "/1.3.0"))
             |> json_response(200)
             |> get_in(["data", "status"]) == "draft"

      assert events(ctx, "release_published") == []

      :ok = Fake.put_object(keys["a.bin"], byte_size(a), checksum.(a))
      :ok = Fake.put_object(keys["b.bin"], byte_size(b), checksum.(b))

      assert %{"data" => %{"status" => "published"}} =
               ctx.sk_conn |> post_json(rpath(ctx, "/1.3.0/publish"), %{}) |> json_response(200)
    end

    test "an unreachable store is 503 and an unknown draft 404", ctx do
      created =
        ctx.sk_conn
        |> post_json(rpath(ctx), body("1.2.0", [file("a.bin", "x")]))
        |> json_response(201)

      assert created["data"]["status"] == "draft"
      prefix = "releases/#{ctx.project.id}/"
      Fake.fail(:head, prefix)
      on_exit(fn -> Fake.heal(:head, prefix) end)

      conn = ctx.sk_conn |> post_json(rpath(ctx, "/1.2.0/publish"), %{})
      assert json_response(conn, 503)
      refute conn.resp_body =~ Fake.signature()

      assert ctx.sk_conn |> post_json(rpath(ctx, "/9.9.9/publish"), %{}) |> json_response(404)
    end
  end

  describe "scenario 3: retrying a create and reusing a version" do
    test "same body is 200 with fresh uploads, different body 409, published 200 no uploads",
         ctx do
      bytes = "hello"
      doc = body("2.0.0", [file("x.bin", bytes)], notes: "n")
      first = ctx.sk_conn |> post_json(rpath(ctx), doc) |> json_response(201)
      again = ctx.sk_conn |> post_json(rpath(ctx), doc) |> json_response(200)
      assert again["data"]["status"] == "draft"
      assert [%{"name" => "x.bin", "upload_url" => _}] = again["data"]["uploads"]
      assert again["data"]["inserted_at"] == first["data"]["inserted_at"]

      assert Repo.aggregate(
               from(r in Release,
                 where: r.project_id == ^ctx.project.id and r.version == "2.0.0"
               ),
               :count
             ) == 1

      assert ctx.sk_conn
             |> post_json(rpath(ctx), %{doc | "commit" => @commit2})
             |> json_response(409)

      assert ctx.sk_conn |> post_json(rpath(ctx), Map.delete(doc, "notes")) |> json_response(409)

      assert ctx.sk_conn
             |> get(rpath(ctx, "/2.0.0"))
             |> json_response(200)
             |> get_in(["data", "commit"]) ==
               @commit

      upload(again["data"]["uploads"], "x.bin", bytes)
      ctx.sk_conn |> post_json(rpath(ctx, "/2.0.0/publish"), %{}) |> json_response(200)

      assert %{"data" => %{"status" => "published", "uploads" => []}} =
               ctx.sk_conn |> post_json(rpath(ctx), doc) |> json_response(200)
    end
  end

  describe "scenario 4: invalid release bodies are refused" do
    test "latest is reserved in any letter case only as a complete version", ctx do
      for version <- ~w(latest LATEST Latest lAtEsT) do
        assert %{"errors" => %{"version" => [_]}} =
                 ctx.sk_conn |> post_json(rpath(ctx), body(version, [])) |> json_response(422)
      end

      refute Repo.exists?(from r in Release, where: r.project_id == ^ctx.project.id)

      doc = body("Latest-1", [file("latest", "x")])

      assert %{"data" => %{"version" => "Latest-1"}} =
               ctx.sk_conn |> post_json(rpath(ctx), doc) |> json_response(201)
    end

    test "each invalid field is 422 naming it and stores nothing", ctx do
      bad = [
        {body("../x", []), "version"},
        {body(String.duplicate("1", 129), []), "version"},
        {body("1.0", [], commit: String.duplicate("a", 39)), "commit"},
        {body("1.0", [], commit: String.duplicate("A", 40)), "commit"},
        {body("1.0", [Map.put(file("a.bin", "x"), "size", 5_368_709_121)]), "files[0].size"},
        {body("1.0", [Map.put(file("a.bin", "x"), "size", 0)]), "files[0].size"},
        {body("1.0", [Map.put(file("a.bin", "x"), "name", "../a")]), "files[0].name"},
        {body("1.0", [Map.put(file("a.bin", "x"), "sha256", "x")]), "files[0].sha256"},
        {body("1.0", [Map.put(file("a.bin", "x"), "content_type", "nope")]),
         "files[0].content_type"},
        {body("1.0", [], notes: String.duplicate("n", 102_401)), "notes"},
        {body("1.0", for(i <- 1..101, do: file("f#{i}", "x"))), "files"}
      ]

      for {doc, field} <- bad do
        errors = ctx.sk_conn |> post_json(rpath(ctx), doc) |> json_response(422)
        assert Map.has_key?(errors["errors"], field), "#{field}: #{inspect(errors)}"
      end

      assert %{"errors" => %{"files" => [message]}} =
               ctx.sk_conn
               |> post_json(rpath(ctx), body("1.0", [file("a.bin", "x"), file("a.bin", "y")]))
               |> json_response(422)

      assert message =~ "a.bin"

      assert Repo.aggregate(from(r in Release, where: r.project_id == ^ctx.project.id), :count) ==
               0

      assert ctx.sk_conn |> post_json(rpath(ctx), "{") |> json_response(400)
    end

    test "an absent files list is the same as [], and null files is 422", ctx do
      doc = Map.delete(body("5.0.0", []), "files")

      created = ctx.sk_conn |> post_json(rpath(ctx), doc) |> json_response(201)
      assert %{"status" => "draft", "uploads" => [], "files" => []} = created["data"]

      # a retry with files [] is the same body
      assert ctx.sk_conn |> post_json(rpath(ctx), body("5.0.0", [])) |> json_response(200)

      assert %{"errors" => %{"files" => _}} =
               ctx.sk_conn
               |> post_json(rpath(ctx), Map.put(body("5.0.1", []), "files", nil))
               |> json_response(422)

      assert %{"errors" => %{"files" => _}} =
               ctx.sk_conn
               |> post_json(rpath(ctx), Map.put(body("5.0.1", []), "files", "a.bin"))
               |> json_response(422)

      assert ctx.sk_conn |> get(rpath(ctx, "/5.0.1")) |> json_response(404)
    end

    test "a release with no files is created without uploads and publishes", ctx do
      assert %{"data" => %{"status" => "draft", "uploads" => [], "file_count" => 0}} =
               ctx.sk_conn |> post_json(rpath(ctx), body("5.0.0", [])) |> json_response(201)

      assert %{"data" => %{"status" => "published"}} =
               ctx.sk_conn |> post_json(rpath(ctx, "/5.0.0/publish"), %{}) |> json_response(200)
    end

    test "a version with + and a file name with + work in paths", ctx do
      bytes = "plus"

      created =
        ctx.sk_conn
        |> post_json(rpath(ctx), body("1.0.0+build.7", [file("a+b.bin", bytes)]))
        |> json_response(201)

      upload(created["data"]["uploads"], "a+b.bin", bytes)

      assert %{"data" => %{"version" => "1.0.0+build.7"}} =
               ctx.sk_conn
               |> post_json(rpath(ctx, "/1.0.0+build.7/publish"), %{})
               |> json_response(200)

      assert ctx.pk_conn |> get(rpath(ctx, "/1.0.0+build.7/files/a+b.bin")) |> Map.get(:status) ==
               302
    end

    test "the maximum size 5,368,709,120 is accepted", ctx do
      doc = body("big", [Map.put(file("a.bin", "x"), "size", 5_368_709_120)])
      assert ctx.sk_conn |> post_json(rpath(ctx), doc) |> json_response(201)
    end
  end

  describe "scenario 5: keys and accounts on release routes" do
    test "pk_ writes are 403, reads pass; no key 401; other account 404; ck_ 403", ctx do
      bytes = "pk bytes"

      created =
        ctx.sk_conn
        |> post_json(rpath(ctx), body("1.0.0", [file("app.bin", bytes)]))
        |> json_response(201)

      upload(created["data"]["uploads"], "app.bin", bytes)
      ctx.sk_conn |> post_json(rpath(ctx, "/1.0.0/publish"), %{}) |> json_response(200)

      assert ctx.pk_conn |> post_json(rpath(ctx), body("1.0.1", [])) |> json_response(403)
      assert ctx.pk_conn |> post_json(rpath(ctx, "/1.0.0/publish"), %{}) |> json_response(403)
      assert ctx.pk_conn |> delete(rpath(ctx, "/1.0.0")) |> json_response(403)

      assert Repo.aggregate(from(r in Release, where: r.project_id == ^ctx.project.id), :count) ==
               1

      assert ctx.pk_conn |> get(rpath(ctx)) |> json_response(200)
      assert ctx.pk_conn |> get(rpath(ctx, "/1.0.0")) |> json_response(200)
      assert ctx.pk_conn |> get(rpath(ctx, "/1.0.0/files/app.bin")) |> Map.get(:status) == 302

      assert build_conn()
             |> put_req_header("accept", "application/json")
             |> get(rpath(ctx))
             |> json_response(401)

      assert ctx.other_conn |> get(rpath(ctx)) |> json_response(404)

      owner = Repo.preload(ctx.sk_key, :account_user).account_user

      {revoked_key, revoked_sk} =
        GoodFlows.AccountsFixtures.api_key_fixture(owner, %{type: :private})

      assert api_conn(revoked_sk) |> get(rpath(ctx, "/1.0.0")) |> json_response(200)
      {:ok, _revoked} = GoodFlows.Accounts.revoke_api_key(revoked_key)

      for conn <- [
            api_conn(revoked_sk) |> get(rpath(ctx, "/1.0.0")),
            api_conn(revoked_sk) |> post_json(rpath(ctx), body("1.0.3", []))
          ] do
        assert json_response(conn, 401)
      end

      {:ok, {_key, ck}} = Keys.mint(owner, ctx.project, %{"access" => "read_write"})

      for conn <- [
            api_conn(ck) |> get(rpath(ctx)),
            api_conn(ck) |> get(rpath(ctx, "/1.0.0")),
            api_conn(ck) |> get(rpath(ctx, "/1.0.0/files/app.bin")),
            api_conn(ck) |> post_json(rpath(ctx), body("1.0.2", [])),
            api_conn(ck) |> delete(rpath(ctx, "/1.0.0"))
          ] do
        assert json_response(conn, 403)
      end
    end
  end

  describe "scenario 6: list, filter and show" do
    test "newest first, drafts included, filters, paging, show and 404s", ctx do
      bytes = "z"

      for {version, commit} <- [{"1.0.0", @commit}, {"1.1.0", @commit2}, {"2.0.0", @commit2}] do
        created =
          ctx.sk_conn
          |> post_json(
            rpath(ctx),
            body(version, [file("f.bin", bytes)], commit: commit, notes: "# #{version}")
          )
          |> json_response(201)

        if version != "2.0.0" do
          upload(created["data"]["uploads"], "f.bin", bytes)
          ctx.sk_conn |> post_json(rpath(ctx, "/#{version}/publish"), %{}) |> json_response(200)
        end
      end

      list = ctx.pk_conn |> get(rpath(ctx)) |> json_response(200)
      assert_schema(list, "ReleaseListResponse", ApiSpec.spec())
      assert Enum.map(list["data"], & &1["version"]) == ~w(2.0.0 1.1.0 1.0.0)
      assert Enum.map(list["data"], & &1["status"]) == ~w(draft published published)
      assert Enum.all?(list["data"], &(&1["file_count"] == 1))

      for row <- list["data"],
          do:
            assert(
              Enum.sort(Map.keys(row)) ==
                ~w(commit file_count inserted_at published_at status version)
            )

      published = ctx.pk_conn |> get(rpath(ctx) <> "?status=published") |> json_response(200)
      assert Enum.map(published["data"], & &1["version"]) == ~w(1.1.0 1.0.0)

      by_commit = ctx.pk_conn |> get(rpath(ctx) <> "?commit=#{@commit}") |> json_response(200)
      assert Enum.map(by_commit["data"], & &1["version"]) == ~w(1.0.0)

      assert %{"errors" => %{"status" => [status_message]}} =
               ctx.pk_conn |> get(rpath(ctx) <> "?status=nope") |> json_response(422)

      assert status_message =~ "draft or published"

      assert %{"errors" => %{"commit" => [commit_message]}} =
               ctx.pk_conn |> get(rpath(ctx) <> "?commit=abc123") |> json_response(422)

      assert commit_message =~ "40 or 64 lowercase hex"

      page1 = ctx.pk_conn |> get(rpath(ctx) <> "?limit=1") |> json_response(200)
      assert [%{"version" => "2.0.0"}] = page1["data"]

      page2 =
        ctx.pk_conn
        |> get(rpath(ctx) <> "?limit=1&cursor=#{page1["next_cursor"]}")
        |> json_response(200)

      assert [%{"version" => "1.1.0"}] = page2["data"]

      assert %{"errors" => %{"cursor" => [cursor_message]}} =
               ctx.pk_conn |> get(rpath(ctx) <> "?cursor=garbage") |> json_response(422)

      assert cursor_message =~ "pass the next_cursor of the previous page"

      shown = ctx.pk_conn |> get(rpath(ctx, "/1.0.0")) |> json_response(200)
      assert_schema(shown, "ReleaseResponse", ApiSpec.spec())
      assert shown["data"]["notes"] == "# 1.0.0"

      assert [
               %{
                 "name" => "f.bin",
                 "size" => 1,
                 "sha256" => _,
                 "content_type" => "application/gzip"
               }
             ] =
               shown["data"]["files"]

      refute inspect(shown) =~ Fake.signature()

      assert ctx.pk_conn |> get(rpath(ctx, "/nope")) |> json_response(404)
      assert ctx.pk_conn |> get(rpath(ctx, "/1.0.0/files/missing.bin")) |> json_response(404)
      assert ctx.pk_conn |> get(rpath(ctx, "/2.0.0/files/f.bin")) |> json_response(404)
      assert ctx.pk_conn |> get(rpath(ctx, "/nope/files/f.bin")) |> json_response(404)
    end
  end

  describe "scenario 7: expired drafts disappear and are swept" do
    test "an expired draft is absent everywhere, swept with its objects, and re-creatable", ctx do
      bytes = "expiring"

      created =
        ctx.sk_conn
        |> post_json(rpath(ctx), body("3.0.0", [file("e.bin", bytes)]))
        |> json_response(201)

      upload(created["data"]["uploads"], "e.bin", bytes)

      [object_key] =
        Repo.all(
          from f in ReleaseFile,
            select: f.object_key,
            join: r in assoc(f, :release),
            where: r.project_id == ^ctx.project.id
        )

      past = DateTime.add(DateTime.utc_now(), -60, :second)

      Repo.update_all(from(r in Release, where: r.project_id == ^ctx.project.id),
        set: [expires_at: past]
      )

      Repo.update_all(ReleaseFile, set: [upload_expires_at: past])

      assert ctx.sk_conn |> get(rpath(ctx, "/3.0.0")) |> json_response(404)
      assert ctx.sk_conn |> post_json(rpath(ctx, "/3.0.0/publish"), %{}) |> json_response(404)
      assert ctx.sk_conn |> get(rpath(ctx)) |> json_response(200) |> Map.get("data") == []

      assert %{releases_expired: n} = Sweep.run()
      assert n >= 1

      assert Repo.aggregate(from(r in Release, where: r.project_id == ^ctx.project.id), :count) ==
               0

      assert %{rows: [[1]]} =
               Repo.query!(
                 "SELECT count(*)::int FROM cache_object_deletions WHERE object_key = $1",
                 [
                   object_key
                 ]
               )

      assert ctx.sk_conn
             |> post_json(rpath(ctx), body("3.0.0", [], commit: @commit2))
             |> json_response(201)
    end

    test "creating over an expired draft deletes it and creates the version again", ctx do
      ctx.sk_conn
      |> post_json(rpath(ctx), body("3.1.0", [file("e.bin", "e")]))
      |> json_response(201)

      Repo.update_all(from(r in Release, where: r.project_id == ^ctx.project.id),
        set: [expires_at: DateTime.add(DateTime.utc_now(), -1, :second)]
      )

      assert %{"data" => %{"commit" => @commit2}} =
               ctx.sk_conn
               |> post_json(rpath(ctx), body("3.1.0", [file("e.bin", "e")], commit: @commit2))
               |> json_response(201)
    end
  end

  describe "scenario 8: delete a release" do
    test "204 deletes the release and queues its objects; unknown 404", ctx do
      created =
        ctx.sk_conn
        |> post_json(rpath(ctx), body("2.0.0", [file("x.bin", "x")]))
        |> json_response(201)

      assert created["data"]["status"] == "draft"

      [object_key] =
        Repo.all(
          from f in ReleaseFile,
            select: f.object_key,
            join: r in assoc(f, :release),
            where: r.project_id == ^ctx.project.id
        )

      assert ctx.sk_conn |> delete(rpath(ctx, "/2.0.0")) |> response(204)
      assert ctx.sk_conn |> get(rpath(ctx, "/2.0.0")) |> json_response(404)

      assert Repo.aggregate(from(f in ReleaseFile, where: f.object_key == ^object_key), :count) ==
               0

      assert %{rows: [[1]]} =
               Repo.query!(
                 "SELECT count(*)::int FROM cache_object_deletions WHERE object_key = $1",
                 [
                   object_key
                 ]
               )

      assert ctx.sk_conn |> delete(rpath(ctx, "/nope")) |> json_response(404)
      assert events(ctx, "release_published") == []
    end
  end

  describe "deleting an expired draft" do
    test "an expired draft the sweep has not deleted yet is deleted with 204", ctx do
      ctx.sk_conn
      |> post_json(rpath(ctx), body("4.0.0", [file("d.bin", "d")]))
      |> json_response(201)

      [object_key] =
        Repo.all(
          from f in ReleaseFile,
            select: f.object_key,
            join: r in assoc(f, :release),
            where: r.project_id == ^ctx.project.id
        )

      Repo.update_all(from(r in Release, where: r.project_id == ^ctx.project.id),
        set: [expires_at: DateTime.add(DateTime.utc_now(), -60, :second)]
      )

      assert ctx.sk_conn |> delete(rpath(ctx, "/4.0.0")) |> response(204)

      assert Repo.aggregate(from(r in Release, where: r.project_id == ^ctx.project.id), :count) ==
               0

      assert %{rows: [[1]]} =
               Repo.query!(
                 "SELECT count(*)::int FROM cache_object_deletions WHERE object_key = $1",
                 [object_key]
               )

      assert ctx.sk_conn |> delete(rpath(ctx, "/4.0.0")) |> json_response(404)
    end
  end

  describe "scenario 13: a release blocks project deletion" do
    test "409 while a draft release exists, 204 after it is deleted", ctx do
      project_path = "/api/v1/projects/#{ctx.project.slug}"
      ctx.sk_conn |> post_json(rpath(ctx), body("0.1.0", [])) |> json_response(201)

      assert %{"errors" => %{"detail" => detail}} =
               ctx.sk_conn |> delete(project_path) |> json_response(409)

      assert detail =~ "releases"
      assert ctx.sk_conn |> get(rpath(ctx, "/0.1.0")) |> json_response(200)

      assert ctx.sk_conn |> delete(rpath(ctx, "/0.1.0")) |> response(204)
      assert ctx.sk_conn |> delete(project_path) |> response(204)
      assert ctx.sk_conn |> get(project_path) |> json_response(404)
    end
  end
end
