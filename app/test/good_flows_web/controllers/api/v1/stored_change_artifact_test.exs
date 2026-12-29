defmodule GoodFlowsWeb.Api.V1.StoredChangeArtifactTest do
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures, only: [post_json: 3]
  import GoodFlows.SpryFixtures
  import GoodFlows.StoredChangeFixtures, only: [push_stored_change: 4, change_id: 1]
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Caches
  alias GoodFlows.Caches.ObjectStore
  alias GoodFlows.Caches.ObjectStore.Fake
  alias GoodFlows.Repo
  alias GoodFlows.StoredChanges.{Change, Version}
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx, do: %{project: project_fixture(ctx.account)}

  @source %{"commit" => String.duplicate("a", 40), "branch" => "feat/login", "dirty" => false}
  @png "PNG bytes of the login screen"
  @mp4 "MP4 bytes of the login bug"

  defp changes_path(ctx, suffix),
    do: "/api/v1/projects/#{ctx.project.slug}/changes#{suffix}"

  defp sha(bytes), do: :sha256 |> :crypto.hash(bytes) |> Base.encode16(case: :lower)

  defp decl(path, bytes, type \\ "image/png"),
    do: %{
      "path" => path,
      "size" => byte_size(bytes),
      "content_type" => type,
      "sha256" => sha(bytes)
    }

  defp both,
    do: [decl("artifacts/login.png", @png), decl("artifacts/bug/repro.mp4", @mp4, "video/mp4")]

  defp change_md(id), do: GoodFlows.StoredChangeFixtures.change_md(id)

  defp qa_md(change, body) do
    """
    ---
    format: qa-scenarios/2
    source: intent
    change: "#{change}"
    specs: uncommitted
    review: null
    scenarios:
      - id: 1
        name: "Log in"
        priority: must
    ---

    # QA

    ## Scenarios

    ### 1. Log in (Must)

    #{body}
    """
  end

  defp files(id \\ "add-login"),
    do: %{"change.md" => change_md(id), "qa-scenarios.md" => qa_md(id, "")}

  defp push(conn, ctx, files, artifacts, base \\ nil) do
    body = %{"files" => files, "source" => @source, "artifacts" => artifacts}
    push_body(conn, ctx, if(base, do: Map.put(body, "base_version", base), else: body))
  end

  # Creates the change when the project lacks it, then pushes against its
  # latest version; a body without a well-formed id goes to add-login.
  defp push_body(conn, ctx, body),
    do: push_stored_change(conn, ctx.project.slug, body, id: change_id(body) || "add-login")

  defp commit(conn, ctx, push_id),
    do: post_json(conn, changes_path(ctx, "/pushes/#{push_id}/commit"), %{})

  defp upload(pending, bytes) do
    digest = sha(bytes)
    upload = Enum.find(pending["data"]["uploads"], &(&1["sha256"] == digest))
    assert upload, "no upload for #{digest}"
    :ok = Fake.put(upload["url"], upload["headers"], bytes)
  end

  # Pushes `artifacts` with their bytes, uploads every missing one and commits.
  defp store(conn, ctx, files, artifacts_with_bytes) do
    pending =
      conn |> push(ctx, files, Enum.map(artifacts_with_bytes, &elem(&1, 0))) |> json_response(202)

    for {_decl, bytes} <- artifacts_with_bytes,
        Enum.any?(pending["data"]["uploads"], &(&1["sha256"] == sha(bytes))),
        do: upload(pending, bytes)

    conn |> commit(ctx, pending["data"]["push_id"]) |> json_response(201)
  end

  defp store_both(ctx, id \\ "add-login") do
    store(ctx.sk_conn, ctx, files(id), [
      {decl("artifacts/login.png", @png), @png},
      {decl("artifacts/bug/repro.mp4", @mp4, "video/mp4"), @mp4}
    ])
  end

  defp versions_count, do: Repo.aggregate(Version, :count)

  defp object_key(location),
    do: location |> URI.parse() |> Map.fetch!(:path) |> String.trim_leading("/")

  defp download(conn, ctx, change_id, n, path),
    do: get(conn, changes_path(ctx, "/#{change_id}/versions/#{n}/artifacts/#{path}"))

  defp error_text(errors),
    do: errors |> Enum.map_join("\n", fn {k, v} -> "#{k}: #{inspect(v)}" end)

  describe "a push with new artifacts" do
    test "is pending until every upload is committed, and a repeated commit answers the same",
         ctx do
      pending = ctx.sk_conn |> push(ctx, files(), both()) |> json_response(202)
      assert_schema(pending, "StoredChangePendingPushResponse", ApiSpec.spec())

      assert %{"push_id" => push_id, "expires_at" => expires_at, "uploads" => uploads} =
               pending["data"]

      assert {:ok, _at, 0} = DateTime.from_iso8601(expires_at)

      assert uploads |> Enum.map(&{&1["sha256"], &1["paths"]}) |> Enum.sort() ==
               Enum.sort([
                 {sha(@png), ["artifacts/login.png"]},
                 {sha(@mp4), ["artifacts/bug/repro.mp4"]}
               ])

      png = Enum.find(uploads, &(&1["sha256"] == sha(@png)))
      assert png["headers"]["content-type"] == "image/png"
      assert png["headers"]["content-length"] == Integer.to_string(byte_size(@png))
      assert png["url"] =~ Fake.signature()

      assert %{"data" => %{"version" => nil}} =
               ctx.sk_conn |> get(changes_path(ctx, "/add-login")) |> json_response(200)

      assert versions_count() == 0

      upload(pending, @png)
      upload(pending, @mp4)

      created = ctx.sk_conn |> commit(ctx, push_id) |> json_response(201)
      assert_schema(created, "StoredChangePushResponse", ApiSpec.spec())

      assert %{"version" => 1, "duplicate" => false, "replaced_version" => nil} =
               created["data"]

      shown = ctx.sk_conn |> get(changes_path(ctx, "/add-login/versions/1")) |> json_response(200)
      assert_schema(shown, "StoredChangeVersionResponse", ApiSpec.spec())

      assert shown["data"]["artifacts"] == [
               %{
                 "path" => "artifacts/bug/repro.mp4",
                 "size" => byte_size(@mp4),
                 "content_type" => "video/mp4",
                 "sha256" => sha(@mp4)
               },
               %{
                 "path" => "artifacts/login.png",
                 "size" => byte_size(@png),
                 "content_type" => "image/png",
                 "sha256" => sha(@png)
               }
             ]

      latest = ctx.sk_conn |> get(changes_path(ctx, "/add-login")) |> json_response(200)
      assert_schema(latest, "StoredChangeResponse", ApiSpec.spec())
      assert length(latest["data"]["artifacts"]) == 2

      assert ctx.sk_conn |> commit(ctx, push_id) |> json_response(201) == created
      assert versions_count() == 1
    end

    test "a commit before every upload is 409 and the push stays committable", ctx do
      pending = ctx.sk_conn |> push(ctx, files(), both()) |> json_response(202)
      push_id = pending["data"]["push_id"]
      upload(pending, @png)

      refused = ctx.sk_conn |> commit(ctx, push_id) |> json_response(409)
      assert_schema(refused, "StoredChangeUploadsMissingResponse", ApiSpec.spec())

      assert %{
               "errors" => %{
                 "error" => "uploads_missing",
                 "paths" => ["artifacts/bug/repro.mp4"],
                 "detail" => detail
               }
             } = refused

      assert detail =~ "artifacts/bug/repro.mp4"
      assert versions_count() == 0

      again = ctx.sk_conn |> push(ctx, files(), both()) |> json_response(202)
      assert again["data"]["push_id"] == push_id

      assert [%{"sha256" => mp4, "paths" => ["artifacts/bug/repro.mp4"]}] =
               again["data"]["uploads"]

      assert mp4 == sha(@mp4)

      assert ctx.member_sk_conn |> commit(ctx, push_id) |> json_response(404)
      assert ctx.pk_conn |> commit(ctx, push_id) |> json_response(403)
      assert versions_count() == 0

      Repo.update_all(from(p in "stored_change_pushes"),
        set: [expires_at: DateTime.add(DateTime.utc_now(), -1, :second)]
      )

      upload(again, @mp4)
      assert ctx.sk_conn |> commit(ctx, push_id) |> json_response(404)
      assert ctx.sk_conn |> commit(ctx, Ecto.UUID.generate()) |> json_response(404)
      assert ctx.sk_conn |> commit(ctx, "not-a-uuid") |> json_response(404)
      assert versions_count() == 0
    end

    test "sending the body again once nothing is missing answers as a stored push", ctx do
      pending = ctx.sk_conn |> push(ctx, files(), both()) |> json_response(202)
      upload(pending, @png)
      upload(pending, @mp4)
      assert versions_count() == 0

      created = ctx.sk_conn |> push(ctx, files(), both()) |> json_response(201)
      assert_schema(created, "StoredChangePushResponse", ApiSpec.spec())

      assert %{"version" => 1, "duplicate" => false, "replaced_version" => nil} =
               created["data"]

      refute Map.has_key?(created["data"], "uploads")
      assert versions_count() == 1

      shown = ctx.sk_conn |> get(changes_path(ctx, "/add-login/versions/1")) |> json_response(200)
      assert length(shown["data"]["artifacts"]) == 2
    end

    test "a commit after a resend stored the push answers as the resend did", ctx do
      pending = ctx.sk_conn |> push(ctx, files(), both()) |> json_response(202)
      upload(pending, @png)
      upload(pending, @mp4)

      resent = ctx.sk_conn |> push(ctx, files(), both()) |> json_response(201)
      assert %{"version" => 1, "duplicate" => false} = resent["data"]

      other = %{"change.md" => change_md("add-login") <> "\nMore.\n"}

      assert %{"data" => %{"version" => 2}} =
               ctx.sk_conn |> push(ctx, other, both()) |> json_response(201)

      committed =
        ctx.sk_conn |> commit(ctx, pending["data"]["push_id"]) |> json_response(201)

      assert committed == resent
      assert versions_count() == 2
    end

    test "a commit after a resend matched a stored version answers as the resend did", ctx do
      pending = ctx.sk_conn |> push(ctx, files(), both()) |> json_response(202)
      theirs = ctx.member_sk_conn |> push(ctx, files(), both()) |> json_response(202)
      upload(theirs, @png)
      upload(theirs, @mp4)

      assert %{"data" => %{"version" => 1}} =
               ctx.member_sk_conn |> commit(ctx, theirs["data"]["push_id"]) |> json_response(201)

      resent = ctx.sk_conn |> push(ctx, files(), both(), 0) |> json_response(200)
      assert %{"version" => 1, "duplicate" => true} = resent["data"]

      other = %{"change.md" => change_md("add-login") <> "\nMore.\n"}

      assert %{"data" => %{"version" => 2}} =
               ctx.sk_conn |> push(ctx, other, both()) |> json_response(201)

      committed =
        ctx.sk_conn |> commit(ctx, pending["data"]["push_id"]) |> json_response(200)

      assert committed == resent
      assert versions_count() == 2
    end

    test "scenario 20: a repeated commit answers with its version and the change's current state",
         ctx do
      qa = Map.put(files("shot-two"), "qa-scenarios.md", qa_md("shot-two", ""))

      assert %{"data" => %{"version" => 1}} =
               ctx.sk_conn
               |> push_body(ctx, %{"files" => qa, "source" => @source})
               |> json_response(201)

      shot = decl("artifacts/shot.png", @png)
      next = Map.put(qa, "change.md", change_md("shot-two") <> "\nMore.\n")

      pending =
        ctx.sk_conn
        |> push_body(ctx, %{
          "files" => next,
          "source" => @source,
          "artifacts" => [shot],
          "base_version" => 1
        })
        |> json_response(202)

      assert [_one] = pending["data"]["uploads"]
      upload(pending, @png)
      push_id = pending["data"]["push_id"]

      first = ctx.sk_conn |> commit(ctx, push_id) |> json_response(201)

      assert %{
               "version" => 2,
               "replaced_version" => 1,
               "state" => "backlog",
               "approved_version" => nil
             } = first["data"]

      assert ctx.sk_conn
             |> post_json(changes_path(ctx, "/shot-two/state"), %{
               "to" => "ready_for_human",
               "version" => 2
             })
             |> json_response(200)

      again = ctx.sk_conn |> commit(ctx, push_id) |> json_response(201)
      assert_schema(again, "StoredChangePushResponse", ApiSpec.spec())

      assert %{
               "version" => 2,
               "replaced_version" => 1,
               "duplicate" => false,
               "state" => "ready_for_human",
               "approved_version" => nil
             } = again["data"]

      # The gated move stored a fresh validation of version 2.
      assert Map.delete(again["data"], "validation") ==
               first["data"] |> Map.put("state", "ready_for_human") |> Map.delete("validation")

      assert ctx.sk_conn
             |> get(changes_path(ctx, "/shot-two/versions"))
             |> json_response(200)
             |> Map.fetch!("data")
             |> Enum.map(& &1["version"])
             |> Enum.sort() == [1, 2]
    end

    test "a commit after a resend stored the push carries the change's current state", ctx do
      pending = ctx.sk_conn |> push(ctx, files(), both()) |> json_response(202)
      upload(pending, @png)
      upload(pending, @mp4)

      resent = ctx.sk_conn |> push(ctx, files(), both()) |> json_response(201)
      assert %{"version" => 1, "replaced_version" => nil, "state" => "backlog"} = resent["data"]

      assert ctx.sk_conn
             |> post_json(changes_path(ctx, "/add-login/state"), %{"to" => "ready_for_human"})
             |> json_response(200)

      committed = ctx.sk_conn |> commit(ctx, pending["data"]["push_id"]) |> json_response(201)
      # The gated move stored a fresh validation of version 1.
      assert Map.delete(committed["data"], "validation") ==
               resent["data"] |> Map.put("state", "ready_for_human") |> Map.delete("validation")

      assert versions_count() == 1
    end

    test "a commit after the change was archived is 409 and ends the push", ctx do
      approved = Map.put(files(), "qa-scenarios.md", qa_md("add-login", ""))

      ctx.sk_conn
      |> push_body(ctx, %{"files" => approved, "source" => @source})
      |> json_response(201)

      pending = ctx.sk_conn |> push(ctx, files(), both()) |> json_response(202)
      push_id = pending["data"]["push_id"]
      Repo.update_all(Change, set: [state: "in_review", approved_version: 1])

      archive =
        Map.put(
          approved,
          "verification.md",
          GoodFlows.StoredChangeFixtures.verification_md("add-login")
        )

      assert %{"data" => %{"version" => 2, "archived" => true}} =
               ctx.sk_conn
               |> push_body(ctx, %{"files" => archive, "source" => @source, "archive" => true})
               |> json_response(201)

      upload(pending, @png)
      upload(pending, @mp4)
      Repo.update_all(Change, set: [state: "done"])

      refused = ctx.sk_conn |> commit(ctx, push_id) |> json_response(409)
      assert_schema(refused, "StoredChangeConflictResponse", ApiSpec.spec())
      assert %{"errors" => %{"error" => "change_archived", "detail" => detail}} = refused
      assert detail =~ "add-login"

      assert ctx.sk_conn |> commit(ctx, push_id) |> json_response(404)
      assert versions_count() == 2
    end

    test "a commit after a newer push is 409 version_conflict and ends the push", ctx do
      ctx.sk_conn |> push(ctx, files("with-shot"), []) |> json_response(201)

      pending =
        ctx.sk_conn
        |> push(ctx, files("with-shot"), [decl("artifacts/shot.png", @png)], 1)
        |> json_response(202)

      assert [_one] = pending["data"]["uploads"]
      push_id = pending["data"]["push_id"]

      edited = %{"change.md" => change_md("with-shot") <> "\nEdited.\n"}

      assert %{"data" => %{"version" => 2}} =
               ctx.sk_conn |> push(ctx, edited, [], 1) |> json_response(201)

      upload(pending, @png)
      refused = ctx.sk_conn |> commit(ctx, push_id) |> json_response(409)
      assert_schema(refused, "StoredChangeConflictResponse", ApiSpec.spec())
      assert %{"errors" => %{"error" => "version_conflict", "latest_version" => 2}} = refused

      assert refused["errors"]["files"] == [
               %{"path" => "change.md", "text" => edited["change.md"]}
             ]

      assert ctx.sk_conn |> commit(ctx, push_id) |> json_response(404)
      assert versions_count() == 2
    end

    test "a commit after the change was locked is 409 change_locked and ends the push", ctx do
      ctx.sk_conn |> push(ctx, files(), []) |> json_response(201)
      pending = ctx.sk_conn |> push(ctx, files(), both(), 1) |> json_response(202)
      Repo.update_all(Change, set: [state: "in_progress"])
      upload(pending, @png)
      upload(pending, @mp4)

      refused = ctx.sk_conn |> commit(ctx, pending["data"]["push_id"]) |> json_response(409)
      assert %{"errors" => %{"error" => "change_locked", "state" => "in_progress"}} = refused
      assert ctx.sk_conn |> commit(ctx, pending["data"]["push_id"]) |> json_response(404)
      assert versions_count() == 1
    end

    test "a pending archive push committed after its change left the build is " <>
           "409 archive_not_allowed and ends the push",
         ctx do
      approved = Map.put(files(), "qa-scenarios.md", qa_md("add-login", ""))
      ctx.sk_conn |> push(ctx, approved, []) |> json_response(201)
      Repo.update_all(Change, set: [state: "in_review", approved_version: 1])

      archive =
        Map.put(
          approved,
          "verification.md",
          GoodFlows.StoredChangeFixtures.verification_md("add-login")
        )

      pending =
        ctx.sk_conn
        |> push_body(ctx, %{
          "files" => archive,
          "source" => @source,
          "archive" => true,
          "base_version" => 1,
          "artifacts" => both()
        })
        |> json_response(202)

      Repo.update_all(Change, set: [state: "backlog", approved_version: nil])
      upload(pending, @png)
      upload(pending, @mp4)

      refused = ctx.sk_conn |> commit(ctx, pending["data"]["push_id"]) |> json_response(409)
      assert %{"errors" => %{"error" => "archive_not_allowed", "state" => "backlog"}} = refused
      assert ctx.sk_conn |> commit(ctx, pending["data"]["push_id"]) |> json_response(404)
      assert versions_count() == 1
    end

    test "a pending archive push whose qa-scenarios.md no longer matches the approval " <>
           "is 422 at commit and stays pending",
         ctx do
      first = Map.put(files(), "qa-scenarios.md", qa_md("add-login", "First."))
      second = Map.put(files(), "qa-scenarios.md", qa_md("add-login", "Second."))
      ctx.sk_conn |> push(ctx, first, []) |> json_response(201)
      ctx.sk_conn |> push(ctx, second, [], 1) |> json_response(201)
      Repo.update_all(Change, set: [state: "in_review", approved_version: 2])

      pending =
        ctx.sk_conn
        |> push_body(ctx, %{
          "files" =>
            Map.put(
              second,
              "verification.md",
              GoodFlows.StoredChangeFixtures.verification_md("add-login")
            ),
          "source" => @source,
          "archive" => true,
          "base_version" => 2,
          "artifacts" => both()
        })
        |> json_response(202)

      push_id = pending["data"]["push_id"]
      Repo.update_all(Change, set: [approved_version: 1])
      upload(pending, @png)
      upload(pending, @mp4)

      refused = ctx.sk_conn |> commit(ctx, push_id) |> json_response(422)
      assert Map.has_key?(refused["errors"], "files.qa-scenarios.md")
      assert versions_count() == 2

      Repo.update_all(Change, set: [approved_version: 2])

      assert %{"data" => %{"version" => 3, "archived" => true, "state" => "in_review"}} =
               ctx.sk_conn |> commit(ctx, push_id) |> json_response(201)
    end

    test "a commit after an approving move sends the change back to ready_for_human", ctx do
      approved = Map.put(files(), "qa-scenarios.md", qa_md("add-login", ""))
      ctx.sk_conn |> push(ctx, approved, []) |> json_response(201)
      pending = ctx.sk_conn |> push(ctx, files(), both(), 1) |> json_response(202)

      assert %{"data" => %{"state" => "ready_for_agent", "approved_version" => 1}} =
               ctx.sk_conn
               |> post_json(changes_path(ctx, "/add-login/state"), %{
                 "to" => "ready_for_agent",
                 "version" => 1
               })
               |> json_response(200)

      upload(pending, @png)
      upload(pending, @mp4)

      assert %{"data" => %{"version" => 2, "state" => "ready_for_human"} = data} =
               ctx.sk_conn |> commit(ctx, pending["data"]["push_id"]) |> json_response(201)

      assert data["approved_version"] == nil

      moves =
        ctx.sk_conn |> get(changes_path(ctx, "/add-login/transitions")) |> json_response(200)

      assert %{"from" => "ready_for_agent", "to" => "ready_for_human", "cause" => "push"} =
               hd(moves["data"])

      assert hd(moves["data"])["version"] == 2
    end

    test "a store that cannot answer a commit is 503 with retry-after", ctx do
      pending = ctx.sk_conn |> push(ctx, files(), both()) |> json_response(202)
      prefix = "stored-changes/#{ctx.project.id}/"
      Fake.fail(:head, prefix)
      on_exit(fn -> Fake.heal(:head, prefix) end)

      conn = ctx.sk_conn |> commit(ctx, pending["data"]["push_id"])
      assert json_response(conn, 503)
      assert get_resp_header(conn, "retry-after") == ["1"]
      refute conn.resp_body =~ Fake.signature()
      assert versions_count() == 0
    end
  end

  describe "stored digests" do
    test "skip the upload, refuse a different size and keep the stored content type", ctx do
      store_both(ctx)

      created =
        ctx.sk_conn
        |> push(ctx, files("add-logout"), [decl("artifacts/login.png", @png)])
        |> json_response(201)

      assert %{"version" => 1, "change_id" => "add-logout"} = created["data"]

      bad_size = %{decl("artifacts/login.png", @png) | "size" => byte_size(@png) + 1}

      refused =
        ctx.sk_conn |> push(ctx, files("add-other"), [bad_size]) |> json_response(422)

      assert_schema(refused, "StoredChangeArtifactSizeMismatchResponse", ApiSpec.spec())

      assert %{
               "errors" => %{
                 "error" => "artifact_size_mismatch",
                 "sha256" => digest,
                 "size" => size,
                 "detail" => _
               }
             } = refused

      assert {digest, size} == {sha(@png), byte_size(@png)}
      assert %Change{latest_version: nil} = Repo.get_by(Change, change_id: "add-other")

      as_bin = decl("artifacts/shot.bin", @png, "application/octet-stream")

      assert %{"data" => %{"version" => 2}} =
               ctx.sk_conn |> push(ctx, files("add-logout"), [as_bin]) |> json_response(201)

      shown =
        ctx.sk_conn |> get(changes_path(ctx, "/add-logout/versions/2")) |> json_response(200)

      assert [%{"path" => "artifacts/shot.bin", "content_type" => "image/png"}] =
               shown["data"]["artifacts"]

      conn = download(ctx.sk_conn, ctx, "add-logout", 2, "shot.bin")
      key = conn |> redirected_to(302) |> object_key()
      assert Fake.signed_headers(key)["content-type"] == "image/png"
    end

    test "a digest nothing uses any more is not stored, even before the sweep", ctx do
      store_both(ctx)
      ctx.sk_conn |> delete(changes_path(ctx, "/add-login")) |> response(204)

      [old_key] =
        Repo.all(
          from o in "stored_change_objects", where: o.sha256 == ^sha(@png), select: o.object_key
        )

      pending =
        ctx.sk_conn
        |> push(ctx, files(), [decl("artifacts/login.png", @png)])
        |> json_response(202)

      assert [%{"sha256" => digest}] = pending["data"]["uploads"]
      assert digest == sha(@png)
      upload(pending, @png)
      assert ctx.sk_conn |> commit(ctx, pending["data"]["push_id"]) |> json_response(201)

      ctx.sk_conn |> delete(changes_path(ctx, "/add-login")) |> response(204)
      as_text = decl("artifacts/login.txt", @png, "text/plain")

      pending =
        ctx.sk_conn
        |> push(ctx, files(), [%{as_text | "size" => byte_size(@png) + 1}])
        |> json_response(202)

      assert [%{"headers" => %{"content-length" => length}}] = pending["data"]["uploads"]
      assert length == Integer.to_string(byte_size(@png) + 1)

      Repo.update_all(from(p in "stored_change_pushes", where: p.status == "pending"),
        set: [expires_at: DateTime.add(DateTime.utc_now(), -1, :second)]
      )

      pending = ctx.sk_conn |> push(ctx, files(), [as_text]) |> json_response(202)
      assert [%{"headers" => %{"content-type" => "text/plain"}}] = pending["data"]["uploads"]
      upload(pending, @png)
      assert ctx.sk_conn |> commit(ctx, pending["data"]["push_id"]) |> json_response(201)

      key =
        ctx.sk_conn
        |> download(ctx, "add-login", 1, "login.txt")
        |> redirected_to(302)
        |> object_key()

      refute key == old_key
      assert Fake.signed_headers(key)["content-type"] == "text/plain"
      assert Repo.exists?(from d in "cache_object_deletions", where: d.object_key == ^old_key)
    end

    test "a digest nothing uses takes another content type on a new key", ctx do
      store_both(ctx)
      ctx.sk_conn |> delete(changes_path(ctx, "/add-login")) |> response(204)

      [old_key] =
        Repo.all(
          from o in "stored_change_objects", where: o.sha256 == ^sha(@png), select: o.object_key
        )

      as_text = decl("artifacts/login.txt", @png, "text/plain")
      pending = ctx.sk_conn |> push(ctx, files(), [as_text]) |> json_response(202)
      assert [%{"headers" => %{"content-type" => "text/plain"}}] = pending["data"]["uploads"]
      upload(pending, @png)
      assert ctx.sk_conn |> commit(ctx, pending["data"]["push_id"]) |> json_response(201)

      key =
        ctx.sk_conn
        |> download(ctx, "add-login", 1, "login.txt")
        |> redirected_to(302)
        |> object_key()

      refute key == old_key
      assert Fake.signed_headers(key)["content-type"] == "text/plain"
      assert Repo.exists?(from d in "cache_object_deletions", where: d.object_key == ^old_key)
    end

    test "an upload through a URL its deleted change left valid is not served with a new type",
         ctx do
      assert %{"data" => %{"version" => 1}} =
               ctx.sk_conn |> push(ctx, files(), []) |> json_response(201)

      old =
        ctx.sk_conn
        |> push(ctx, files(), [decl("artifacts/login.png", @png)])
        |> json_response(202)

      [%{"url" => old_url}] = old["data"]["uploads"]
      old_key = object_key(old_url)
      ctx.sk_conn |> delete(changes_path(ctx, "/add-login")) |> response(204)

      as_text = decl("artifacts/login.txt", @png, "text/plain")
      pending = ctx.sk_conn |> push(ctx, files(), [as_text]) |> json_response(202)

      assert [%{"url" => url, "headers" => %{"content-type" => "text/plain"}}] =
               pending["data"]["uploads"]

      refute object_key(url) == old_key
      assert Repo.exists?(from d in "cache_object_deletions", where: d.object_key == ^old_key)

      # The old client's URL is still valid: its bytes land under the old key.
      checksum = :sha256 |> :crypto.hash(@png) |> Base.encode64()
      :ok = Fake.put_object(old_key, byte_size(@png), checksum)

      assert %{"errors" => %{"error" => "uploads_missing"}} =
               ctx.sk_conn |> commit(ctx, pending["data"]["push_id"]) |> json_response(409)

      upload(pending, @png)
      assert ctx.sk_conn |> commit(ctx, pending["data"]["push_id"]) |> json_response(201)

      key =
        ctx.sk_conn
        |> download(ctx, "add-login", 1, "login.txt")
        |> redirected_to(302)
        |> object_key()

      assert key == object_key(url)
      assert Fake.signed_headers(key)["content-type"] == "text/plain"
    end

    test "an identical push compares artifact digests", ctx do
      store_both(ctx)

      assert %{"data" => %{"duplicate" => true, "version" => 1}} =
               ctx.sk_conn |> push(ctx, files(), both()) |> json_response(200)

      new_png = "PNG bytes of the new login screen"

      assert %{"data" => %{"version" => 2, "replaced_version" => 1}} =
               store(ctx.sk_conn, ctx, files(), [
                 {decl("artifacts/login.png", new_png), new_png},
                 {decl("artifacts/bug/repro.mp4", @mp4, "video/mp4"), @mp4}
               ])

      renamed = [decl("artifacts/login-v2.png", new_png), decl("artifacts/bug/repro.mp4", @mp4)]

      assert %{"data" => %{"version" => 3}} =
               ctx.sk_conn |> push(ctx, files(), renamed) |> json_response(201)

      assert %{"data" => %{"version" => 4}} =
               ctx.sk_conn |> push(ctx, files(), []) |> json_response(201)
    end
  end

  describe "stored changes with artifacts" do
    defp change_pushed_events(ctx) do
      ctx.sk_conn
      |> get("/api/v1/projects/#{ctx.project.slug}/events")
      |> json_response(200)
      |> Map.fetch!("data")
      |> Enum.filter(&(&1["type"] == "change_pushed"))
    end

    defp pushes_count, do: Repo.aggregate(from(p in "stored_change_pushes"), :count)

    test "a committed push stores links but its response has no links key", ctx do
      text =
        "---\nformat: goodflows-change/2\nid: add-login\n" <>
          "links: {tickets: [GOO-291], threads: [\"https://ampcode.com/threads/T-1\"]}\n---\n"

      png = {decl("artifacts/login.png", @png), @png}
      created = store(ctx.sk_conn, ctx, %{"change.md" => text}, [png])
      refute Map.has_key?(created["data"], "links")

      shown = ctx.sk_conn |> get(changes_path(ctx, "/add-login")) |> json_response(200)

      assert shown["data"]["links"] == %{
               "tickets" => ["GOO-291"],
               "threads" => ["https://ampcode.com/threads/T-1"]
             }
    end

    test "a committed push stores its files byte for byte and its source as given", ctx do
      text =
        "---\nformat: goodflows-change/2\nid: add-login\n---\r\n\té 😀\u2028 \n"

      pushed = %{"change.md" => text, "specs/login/spec.md" => "  trailing  \r\n\r\n"}
      nulls = %{"commit" => nil, "branch" => nil, "dirty" => true}

      pending =
        ctx.sk_conn
        |> push_body(ctx, %{
          "files" => pushed,
          "source" => nulls,
          "artifacts" => [decl("artifacts/login.png", @png)]
        })
        |> json_response(202)

      upload(pending, @png)
      created = ctx.sk_conn |> commit(ctx, pending["data"]["push_id"]) |> json_response(201)

      assert %{
               "change_id" => "add-login",
               "version" => 1,
               "replaced_version" => nil,
               "duplicate" => false,
               "source" => ^nulls
             } = created["data"]

      shown = ctx.sk_conn |> get(changes_path(ctx, "/add-login/versions/1")) |> json_response(200)
      assert Map.new(shown["data"]["files"], &{&1["path"], &1["text"]}) == pushed
      assert shown["data"]["source"] == nulls

      stored = Repo.get_by!(Version, version: 1)
      assert {stored.commit, stored.branch, stored.dirty} == {nil, nil, true}
      assert [%{"data" => %{"version" => 1}}] = change_pushed_events(ctx)

      second = %{pushed | "specs/login/spec.md" => "changed\n"}

      assert %{"data" => %{"version" => 2, "replaced_version" => 1, "source" => @source}} =
               store(ctx.sk_conn, ctx, second, [{decl("artifacts/login.png", @mp4), @mp4}])
    end

    test "an identical push stores no version and records no event", ctx do
      store_both(ctx)
      other_source = %{@source | "commit" => String.duplicate("b", 40)}
      reordered = both() |> Enum.reverse() |> Enum.map(&%{&1 | "content_type" => "text/plain"})

      for artifacts <- [both(), reordered] do
        duplicate =
          ctx.sk_conn
          |> push_body(ctx, %{
            "files" => files(),
            "source" => other_source,
            "artifacts" => artifacts
          })
          |> json_response(200)

        assert_schema(duplicate, "StoredChangePushResponse", ApiSpec.spec())

        assert %{
                 "duplicate" => true,
                 "version" => 1,
                 "replaced_version" => 1,
                 "source" => @source
               } = duplicate["data"]
      end

      assert versions_count() == 1
      assert pushes_count() == 1
      assert length(change_pushed_events(ctx)) == 1
    end

    test "a pending push identical to the latest version when it commits stores no version",
         ctx do
      new_png = "PNG bytes of the new login screen"
      artifacts = [decl("artifacts/login.png", new_png)]
      other_source = %{@source | "commit" => String.duplicate("b", 40)}

      first = ctx.sk_conn |> push(ctx, files(), artifacts) |> json_response(202)

      second =
        ctx.sk_conn
        |> push_body(ctx, %{
          "files" => files(),
          "source" => other_source,
          "artifacts" => artifacts
        })
        |> json_response(202)

      refute second["data"]["push_id"] == first["data"]["push_id"]
      upload(first, new_png)

      assert %{"data" => %{"version" => 1}} =
               ctx.sk_conn |> commit(ctx, first["data"]["push_id"]) |> json_response(201)

      duplicate = ctx.sk_conn |> commit(ctx, second["data"]["push_id"]) |> json_response(200)

      assert %{
               "duplicate" => true,
               "version" => 1,
               "replaced_version" => 1,
               "source" => @source
             } = duplicate["data"]

      assert ctx.sk_conn |> commit(ctx, second["data"]["push_id"]) |> json_response(200) ==
               duplicate

      assert versions_count() == 1
      assert length(change_pushed_events(ctx)) == 1
    end

    test "a push without artifacts keeps the digest of its files alone", ctx do
      text_files = Map.put(files(), "specs/login/spec.md", "## ADDED Requirements\n")

      assert %{"data" => %{"version" => 1}} =
               ctx.sk_conn
               |> push_body(ctx, %{"files" => text_files, "source" => @source})
               |> json_response(201)

      # The digest versions stored before artifacts existed carry.
      files_digest =
        :crypto.hash(
          :sha256,
          text_files
          |> Enum.sort()
          |> Enum.map(fn {path, text} ->
            [<<byte_size(path)::64>>, path, <<byte_size(text)::64>>, text]
          end)
        )

      assert Repo.get_by!(Version, version: 1).digest == files_digest

      assert %{"data" => %{"duplicate" => true, "version" => 1}} =
               ctx.sk_conn |> push(ctx, text_files, []) |> json_response(200)
    end

    test "artifacts is the only new top-level key, and the source is still checked", ctx do
      artifacts = [decl("artifacts/login.png", @png)]
      body = %{"files" => files(), "source" => @source, "artifacts" => artifacts}

      for bad <- [
            Map.put(body, "id", "add-login"),
            Map.put(body, "artifact", artifacts),
            Map.delete(body, "source"),
            %{body | "source" => Map.put(@source, "remote", "origin")},
            %{body | "source" => %{@source | "commit" => "XYZ"}},
            %{body | "source" => %{@source | "dirty" => "no"}}
          ] do
        assert ctx.sk_conn |> push_body(ctx, bad) |> json_response(422),
               inspect(bad)
      end

      assert pushes_count() == 0
      assert Repo.aggregate(from(o in "stored_change_objects"), :count) == 0
      assert versions_count() == 0

      assert ctx.sk_conn |> push_body(ctx, body) |> json_response(202)
    end
  end

  describe "declarations" do
    test "paths equal ignoring case are refused, naming both", ctx do
      body = [decl("artifacts/Shot.png", @png), decl("artifacts/shot.png", @mp4)]

      errors =
        ctx.sk_conn |> push(ctx, files(), body) |> json_response(422) |> Map.fetch!("errors")

      text = error_text(errors)
      assert text =~ "artifacts/Shot.png"
      assert text =~ "artifacts/shot.png"

      same = [decl("artifacts/shot.png", @png), decl("artifacts/shot.png", @mp4)]
      assert ctx.sk_conn |> push(ctx, files(), same) |> json_response(422)
      assert versions_count() == 0
    end

    test "each bad entry is refused, naming the artifact", ctx do
      good = decl("artifacts/login.png", @png)

      for {name, entry} <- [
            {"assets/login.png", decl("assets/login.png", @png)},
            {"artifacts/.hidden", decl("artifacts/.hidden", @png)},
            {"artifacts/a//b.png", decl("artifacts/a//b.png", @png)},
            {"artifacts/", decl("artifacts/", @png)},
            {"artifacts/" <> String.duplicate("a", 40),
             decl("artifacts/" <> String.duplicate("a", 503), @png)},
            {"artifacts/login.png", %{good | "size" => 52_428_801}},
            {"artifacts/login.png", %{good | "size" => 0}},
            {"artifacts/login.png", %{good | "sha256" => String.duplicate("a", 63)}},
            {"artifacts/login.png", %{good | "sha256" => String.duplicate("A", 64)}},
            {"artifacts/login.png", %{good | "content_type" => "png"}},
            {"artifacts/login.png",
             %{good | "content_type" => "image/" <> String.duplicate("p", 250)}},
            {"artifacts/login.png", Map.put(good, "url", "https://example.com")},
            {"artifacts/login.png", Map.delete(good, "size")}
          ] do
        errors =
          ctx.sk_conn |> push(ctx, files(), [entry]) |> json_response(422) |> Map.fetch!("errors")

        assert error_text(errors) =~ name, inspect({entry, errors})
      end

      many = for i <- 1..201, do: decl("artifacts/shot-#{i}.png", "bytes #{i}")

      assert %{"errors" => %{"artifacts" => [message]}} =
               ctx.sk_conn |> push(ctx, files(), many) |> json_response(422)

      assert message =~ "200"

      for bad <- [nil, %{}, "artifacts/login.png", [1]] do
        assert ctx.sk_conn |> push(ctx, files(), bad) |> json_response(422), inspect(bad)
      end

      assert versions_count() == 0
      assert Repo.aggregate(from(p in "stored_change_pushes"), :count) == 0
    end

    test "a push declaring 201 artifacts is refused, naming the 200 limit", ctx do
      many = for i <- 1..201, do: decl("artifacts/a#{i}.txt", "bytes #{i}", "text/plain")

      assert %{"errors" => %{"artifacts" => [message]}} =
               ctx.sk_conn |> push(ctx, files(), many) |> json_response(422)

      assert message =~ "must declare at most 200 artifacts"
      assert versions_count() == 0
      assert Repo.aggregate(from(p in "stored_change_pushes"), :count) == 0
    end

    test "artifacts do not count toward the text file limit", ctx do
      text_files =
        Enum.reduce(1..98, files(), fn i, acc -> Map.put(acc, "specs/cap-#{i}/spec.md", "x") end)

      assert map_size(text_files) == 100
      artifacts = for i <- 1..200, do: decl("artifacts/shots/shot-#{i}.png", "bytes #{i}")

      pending = ctx.sk_conn |> push(ctx, text_files, artifacts) |> json_response(202)
      assert length(pending["data"]["uploads"]) == 200
    end

    test "one digest declared twice with different sizes is refused, naming both", ctx do
      twice = [decl("artifacts/a.png", @png), %{decl("artifacts/b.png", @png) | "size" => 1}]

      errors =
        ctx.sk_conn |> push(ctx, files(), twice) |> json_response(422) |> Map.fetch!("errors")

      text = error_text(errors)
      assert text =~ "artifacts/a.png"
      assert text =~ "artifacts/b.png"
      refute Map.has_key?(errors, "error")
      refute text =~ "artifact_size_mismatch"
      assert versions_count() == 0
      assert Repo.aggregate(from(p in "stored_change_pushes"), :count) == 0
      assert Repo.aggregate(from(o in "stored_change_objects"), :count) == 0
    end
  end

  describe "citations" do
    defp cited(body, artifacts, ctx) do
      files = Map.put(files(), "qa-scenarios.md", qa_md("add-login", body))
      push(ctx.sk_conn, ctx, files, artifacts)
    end

    test "must name a declared artifact with its digest", ctx do
      other = sha("other bytes")
      declared = [decl("artifacts/login.png", @png)]

      for {body, named} <- [
            {"Expect: matches artifacts/login.png#sha256=#{other}.",
             "artifacts/login.png#sha256=#{other}"},
            {"```\nartifacts/login.png#sha256=#{String.duplicate("a", 63)}\n```",
             "artifacts/login.png#sha256=#{String.duplicate("a", 63)}"},
            {"See (artifacts/missing.png#sha256=#{sha(@png)})",
             "artifacts/missing.png#sha256=#{sha(@png)}"},
            {"See artifacts/Bad_/.x#sha256=#{sha(@png)}", "artifacts/Bad_/.x#sha256="}
          ] do
        errors = body |> cited(declared, ctx) |> json_response(422) |> Map.fetch!("errors")
        assert Map.has_key?(errors, "files.qa-scenarios.md"), inspect(errors)
        assert error_text(errors) =~ named, inspect({body, errors})
      end

      assert versions_count() == 0
      assert Repo.aggregate(from(p in "stored_change_pushes"), :count) == 0

      ok =
        "Expect: the page matches `artifacts/login.png#sha256=#{sha(@png)}`; see artifacts/login.png."

      assert ok |> cited(declared, ctx) |> json_response(202)
    end
  end

  describe "downloads" do
    test "redirect sk_ keys, are 404 for unknown paths and 403 for pk_ keys", ctx do
      store_both(ctx)

      conn = download(ctx.sk_conn, ctx, "add-login", 1, "bug/repro.mp4")
      location = redirected_to(conn, 302)
      assert location =~ Fake.signature()
      expected = sha(@mp4) |> Base.decode16!(case: :lower) |> Base.encode64()
      assert {:ok, %{checksum_sha256: ^expected}} = ObjectStore.head(object_key(location))

      for path <- ["none.png", "login.png/x", "artifacts/login.png"] do
        assert download(ctx.sk_conn, ctx, "add-login", 1, path) |> json_response(404), path
      end

      assert download(ctx.sk_conn, ctx, "add-login", 2, "login.png") |> json_response(404)
      assert download(ctx.sk_conn, ctx, "nope", 1, "login.png") |> json_response(404)

      for path <- ["bug/repro.mp4", "none.png"] do
        assert download(ctx.pk_conn, ctx, "add-login", 1, path) |> json_response(403), path
      end
    end
  end

  describe "cleanup" do
    test "deletes an object only once no version uses it", ctx do
      store_both(ctx)

      ctx.sk_conn
      |> push(ctx, files("add-logout"), [decl("artifacts/login.png", @png)])
      |> json_response(201)

      ctx.sk_conn |> delete(changes_path(ctx, "/add-logout")) |> response(204)
      GoodFlows.StoredChanges.Sweep.run()
      expire_queue()
      GoodFlows.Caches.Sweep.run()

      key =
        ctx.sk_conn
        |> download(ctx, "add-login", 1, "login.png")
        |> redirected_to(302)
        |> object_key()

      assert Fake.exists?(key)

      ctx.sk_conn |> delete(changes_path(ctx, "/add-login")) |> response(204)
      GoodFlows.StoredChanges.Sweep.run()
      expire_queue()
      GoodFlows.Caches.Sweep.run()
      refute Fake.exists?(key)
    end

    test "keeps the objects of a pending push and deletes them once it expires", ctx do
      pending = ctx.sk_conn |> push(ctx, files(), both()) |> json_response(202)
      upload(pending, @png)
      GoodFlows.StoredChanges.Sweep.run()
      expire_queue()
      GoodFlows.Caches.Sweep.run()

      [key] =
        Repo.all(
          from o in "stored_change_objects", where: o.sha256 == ^sha(@png), select: o.object_key
        )

      assert Fake.exists?(key)

      Repo.update_all(from(p in "stored_change_pushes"),
        set: [expires_at: DateTime.add(DateTime.utc_now(), -1, :second)]
      )

      GoodFlows.StoredChanges.Sweep.run()
      expire_queue()
      GoodFlows.Caches.Sweep.run()
      refute Fake.exists?(key)
      assert Repo.aggregate(from(p in "stored_change_pushes"), :count) == 0
    end

    test "deletes an object uploaded after its pending push expired", ctx do
      signed_at = DateTime.utc_now()

      pending =
        ctx.sk_conn
        |> push(ctx, files(), [decl("artifacts/login.png", @png)])
        |> json_response(202)

      [key] = Repo.all(from o in "stored_change_objects", select: o.object_key)

      Repo.update_all(from(p in "stored_change_pushes"),
        set: [expires_at: DateTime.add(DateTime.utc_now(), -1, :second)]
      )

      GoodFlows.StoredChanges.Sweep.run()
      assert Repo.aggregate(from(o in "stored_change_objects"), :count) == 0

      [delete_after] =
        Repo.all(
          from d in "cache_object_deletions",
            where: d.object_key == ^key,
            select: type(d.delete_after, :utc_datetime_usec)
        )

      url_expiry = DateTime.add(signed_at, Caches.setting(:cache_upload_url_ttl_seconds))
      refute DateTime.before?(delete_after, url_expiry)

      upload(pending, @png)
      GoodFlows.Caches.Sweep.run()
      assert Fake.exists?(key)

      expire_queue()
      GoodFlows.Caches.Sweep.run()
      refute Fake.exists?(key)
    end
  end

  defp expire_queue do
    Repo.update_all(from(d in "cache_object_deletions"),
      set: [delete_after: DateTime.add(DateTime.utc_now(), -120, :second)]
    )
  end

  test "OpenAPI describes the artifact routes", %{conn: conn} do
    spec = conn |> get(~p"/api/v1/openapi") |> json_response(200)
    paths = spec["paths"]
    base = "/api/v1/projects/{project}/changes"

    for {path, verb, params, statuses} <- [
          {base <> "/{change_id}/versions", "post", ~w(project change_id),
           ~w(200 201 202 409 413 422 503 507)},
          {base <> "/pushes/{push_id}/commit", "post", ~w(project push_id),
           ~w(200 201 401 403 404 409 503)},
          {base <> "/{change_id}/versions/{n}/artifacts/{path}", "get",
           ~w(project change_id n path), ~w(302 401 403 404 503)}
        ] do
      op = paths[path][verb]
      assert op, "#{verb} #{path}"
      assert Enum.sort(Enum.map(op["parameters"], & &1["name"])) == Enum.sort(params)

      for status <- statuses,
          do: assert(Map.has_key?(op["responses"], status), "#{verb} #{path} #{status}")
    end

    push = paths[base <> "/{change_id}/versions"]["post"]["description"]
    assert push =~ "`files`, `source`, `base_version` and optionally `archive` and `artifacts`"
    refute push =~ ~r/exactly\s+`files` and `source`/

    assert push =~
             "`503` (artifacts\ndeclared without an object store; or, with `retry-after: 1`,"

    schemas = spec["components"]["schemas"]
    assert schemas["StoredChangePushRequest"]["properties"]["artifacts"]

    assert schemas["StoredChangePendingPushResponse"]["properties"]["data"]["properties"]
           |> Map.keys()
           |> Enum.sort() == ~w(expires_at push_id uploads)
  end
end
