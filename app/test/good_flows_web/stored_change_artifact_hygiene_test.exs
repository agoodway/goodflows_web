defmodule GoodFlowsWeb.StoredChangeArtifactHygieneTest do
  # Changes the global Logger level, object store config and artifact cap.
  use GoodFlowsWeb.ConnCase, async: false

  import ExUnit.CaptureLog
  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures, only: [post_json: 3]
  import GoodFlows.SpryFixtures

  alias GoodFlows.Caches.ObjectStore
  alias GoodFlows.Caches.ObjectStore.Fake
  alias GoodFlows.Repo
  alias GoodFlows.StoredChanges.{Change, Version}

  setup :api_setup

  setup ctx, do: %{project: project_fixture(ctx.account)}

  @source %{"commit" => nil, "branch" => nil, "dirty" => true}

  defp changes_path(ctx, suffix \\ ""),
    do: "/api/v1/projects/#{ctx.project.slug}/changes#{suffix}"

  defp sha(bytes), do: :sha256 |> :crypto.hash(bytes) |> Base.encode16(case: :lower)

  defp decl(name, size, digest),
    do: %{
      "path" => "artifacts/#{name}",
      "size" => size,
      "content_type" => "application/octet-stream",
      "sha256" => digest
    }

  defp files(id),
    do: %{"change.md" => "---\nformat: goodflows-change/1\nid: #{id}\nstatus: approved\n---\n"}

  defp push(conn, ctx, id, artifacts) do
    body = %{"files" => files(id), "source" => @source}
    body = if artifacts, do: Map.put(body, "artifacts", artifacts), else: body
    post_json(conn, changes_path(ctx), body)
  end

  defp pushes_count, do: Repo.aggregate(from(p in "stored_change_pushes"), :count)

  defp at_debug(fun) do
    previous = Logger.level()
    Logger.configure(level: :debug)

    try do
      capture_log([level: :debug], fun)
    after
      Logger.configure(level: previous)
    end
  end

  test "push, commit and download at :debug never log a presigned URL", ctx do
    bytes = "screenshot bytes"
    artifact = decl("login.png", byte_size(bytes), sha(bytes))

    log =
      at_debug(fn ->
        pending = ctx.sk_conn |> push(ctx, "add-login", [artifact]) |> json_response(202)
        [upload] = pending["data"]["uploads"]
        assert upload["url"] =~ Fake.signature()
        :ok = Fake.put(upload["url"], upload["headers"], bytes)

        ctx.sk_conn
        |> post_json(changes_path(ctx, "/pushes/#{pending["data"]["push_id"]}/commit"), %{})
        |> json_response(201)

        location =
          ctx.sk_conn
          |> get(changes_path(ctx, "/add-login/versions/1/artifacts/login.png"))
          |> redirected_to(302)

        assert location =~ Fake.signature()
      end)

    assert log =~ "POST /api/v1/projects/#{ctx.project.slug}/changes"
    refute log =~ Fake.signature()
    refute log =~ "fake-object-store.invalid"
  end

  describe "without an object store" do
    setup do
      original = ObjectStore.config()
      Application.put_env(:good_flows, ObjectStore, Keyword.put(original, :bucket, nil))
      on_exit(fn -> Application.put_env(:good_flows, ObjectStore, original) end)
      %{store_config: original}
    end

    test "only a push that declares artifacts is refused", ctx do
      artifact = decl("login.png", 3, sha("png"))

      assert %{"errors" => %{"detail" => detail}} =
               ctx.sk_conn |> push(ctx, "add-login", [artifact]) |> json_response(503)

      assert detail =~ ~r/artifacts/i
      assert detail =~ "push the change without artifacts"
      assert detail =~ "operator to configure"
      assert Repo.aggregate(Change, :count) == 0
      assert pushes_count() == 0

      assert ctx.sk_conn
             |> push(ctx, "add-login", [decl("login.png", 3, "bad")])
             |> json_response(422)

      assert %{"data" => %{"version" => 1}} =
               ctx.sk_conn |> push(ctx, "add-login", nil) |> json_response(201)

      assert %{"data" => %{"version" => 1, "duplicate" => true}} =
               ctx.sk_conn |> push(ctx, "add-login", []) |> json_response(200)
    end

    test "a commit and a download say what to do next", ctx do
      unconfigured = ObjectStore.config()
      Application.put_env(:good_flows, ObjectStore, ctx.store_config)
      bytes = "screenshot bytes"
      stored = decl("login.png", byte_size(bytes), sha(bytes))
      pending = ctx.sk_conn |> push(ctx, "add-login", [stored]) |> json_response(202)
      [upload] = pending["data"]["uploads"]
      :ok = Fake.put(upload["url"], upload["headers"], bytes)
      commit_path = changes_path(ctx, "/pushes/#{pending["data"]["push_id"]}/commit")
      ctx.sk_conn |> post_json(commit_path, %{}) |> json_response(201)

      waiting =
        ctx.sk_conn
        |> push(ctx, "add-logout", [decl("x.png", 3, sha("png"))])
        |> json_response(202)

      Application.put_env(:good_flows, ObjectStore, unconfigured)

      waiting_path = changes_path(ctx, "/pushes/#{waiting["data"]["push_id"]}/commit")
      [waiting_upload] = waiting["data"]["uploads"]
      :ok = Fake.put(waiting_upload["url"], waiting_upload["headers"], "png")

      refused = ctx.sk_conn |> post_json(waiting_path, %{})
      assert %{"errors" => %{"detail" => detail}} = json_response(refused, 503)
      assert get_resp_header(refused, "retry-after") == ["1"]
      assert detail =~ "operator to configure it and commit again"
      assert detail =~ "push the change without artifacts"
      assert Repo.aggregate(Version, :count) == 1
      refute Repo.get_by(Change, change_id: "add-logout")

      download_path = changes_path(ctx, "/add-login/versions/1/artifacts/login.png")

      assert %{"errors" => %{"detail" => detail}} =
               ctx.sk_conn |> get(download_path) |> json_response(503)

      assert detail =~ "not configured"
      assert detail =~ "operator to configure it to download artifacts"

      for path <- [download_path, changes_path(ctx, "/add-login/versions/1/artifacts/none.png")] do
        assert ctx.pk_conn |> get(path) |> json_response(403), path
      end

      Application.put_env(:good_flows, ObjectStore, ctx.store_config)

      assert %{"data" => %{"change_id" => "add-logout", "version" => 1}} =
               ctx.sk_conn |> post_json(waiting_path, %{}) |> json_response(201)
    end
  end

  describe "the storage cap" do
    setup do
      original = Application.get_env(:good_flows, :stored_change_artifact_quota_bytes)
      Application.put_env(:good_flows, :stored_change_artifact_quota_bytes, 10 * 1_048_576)

      on_exit(fn ->
        Application.put_env(:good_flows, :stored_change_artifact_quota_bytes, original)
      end)
    end

    test "refuses a push whose new digests would exceed it", ctx do
      eight = decl("eight.bin", 8 * 1_048_576, sha("eight"))
      three = decl("three.bin", 3 * 1_048_576, sha("three"))

      assert ctx.sk_conn |> push(ctx, "add-eight", [eight]) |> json_response(202)
      assert pushes_count() == 1

      assert %{"errors" => %{"detail" => detail}} =
               ctx.sk_conn |> push(ctx, "add-three", [three]) |> json_response(507)

      assert detail =~ "10485760"
      assert pushes_count() == 1
      assert Repo.aggregate(from(o in "stored_change_objects"), :count) == 1

      assert ctx.sk_conn
             |> push(ctx, "add-again", [%{eight | "path" => "artifacts/same.bin"}])
             |> json_response(202)

      assert Repo.aggregate(Version, :count) == 0
    end

    test "is checked after the object store and before the archived check", ctx do
      eleven = decl("eleven.bin", 11 * 1_048_576, sha("eleven"))
      original = ObjectStore.config()
      Application.put_env(:good_flows, ObjectStore, Keyword.put(original, :bucket, nil))

      try do
        assert ctx.sk_conn |> push(ctx, "add-eleven", [eleven]) |> json_response(503)
      after
        Application.put_env(:good_flows, ObjectStore, original)
      end

      archived =
        String.replace(files("add-done")["change.md"], "status: approved", "status: archived")

      assert ctx.sk_conn
             |> post_json(changes_path(ctx), %{
               "files" => %{"change.md" => archived},
               "source" => @source
             })
             |> json_response(201)

      assert %{"errors" => %{"detail" => detail}} =
               ctx.sk_conn
               |> post_json(changes_path(ctx), %{
                 "files" => %{"change.md" => archived},
                 "source" => @source,
                 "artifacts" => [eleven]
               })
               |> json_response(507)

      assert detail =~ "10485760"
      assert pushes_count() == 0
    end
  end
end
