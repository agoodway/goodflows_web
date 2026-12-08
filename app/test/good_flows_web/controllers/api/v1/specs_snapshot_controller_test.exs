defmodule GoodFlowsWeb.Api.V1.SpecsSnapshotControllerTest do
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Repo
  alias GoodFlows.SpecsSnapshots
  alias GoodFlows.SpecsSnapshots.Snapshot
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx, do: %{project: project_fixture(ctx.account)}

  @commit "5b5e2a6"
  @files %{
    "goodflows/specs/stored-changes/spec.md" =>
      "# Stored changes\r\n\r\n## Requirements\r\n\r\n### Requirement: Ü\nText — with “quotes”\n",
    "goodflows/specs/project/events/spec.md" => "## Requirements\n\n### Requirement: A\n"
  }
  @body %{"commit" => @commit, "files" => @files, "archived" => ["add-stored-changes"]}

  defp specs_path(ctx), do: "/api/v1/projects/#{ctx.project.slug}/specs"

  defp uploaded_events(ctx) do
    Repo.all(
      from e in Event,
        where: e.project_id == ^ctx.project.id and e.type == "specs_uploaded",
        order_by: e.id
    )
  end

  defp current(ctx) do
    case SpecsSnapshots.current(ctx.project) do
      {:ok, snapshot} -> snapshot
      {:error, :not_found} -> nil
    end
  end

  describe "upload and read (scenario 1)" do
    test "404 before any upload, 201, byte-exact read, 200 unchanged, same commit replaces",
         ctx do
      assert ctx.sk_conn |> get(specs_path(ctx)) |> json_response(404)

      created = ctx.sk_conn |> put_json(specs_path(ctx), @body) |> json_response(201)
      assert_schema(created, "SpecsSnapshotUploadResponse", ApiSpec.spec())

      assert %{"commit" => @commit, "file_count" => 2, "unchanged" => false} = created["data"]
      assert {:ok, _at, 0} = DateTime.from_iso8601(created["data"]["uploaded_at"])

      shown = ctx.member_sk_conn |> get(specs_path(ctx)) |> json_response(200)
      assert_schema(shown, "SpecsSnapshotResponse", ApiSpec.spec())
      assert shown["data"]["commit"] == @commit
      assert shown["data"]["archived"] == ["add-stored-changes"]
      assert shown["data"]["files"] == @files
      assert shown["data"]["uploaded_at"] == created["data"]["uploaded_at"]

      assert [%Event{change_request_number: nil} = event] = uploaded_events(ctx)
      assert event.data == %{"commit" => @commit, "files" => 2}
      assert event.actor_key_id == ctx.sk_key.id

      again = ctx.sk_conn |> put_json(specs_path(ctx), @body) |> json_response(200)
      assert_schema(again, "SpecsSnapshotUploadResponse", ApiSpec.spec())
      assert %{"commit" => @commit, "unchanged" => true} = again["data"]
      assert again["data"]["uploaded_at"] == created["data"]["uploaded_at"]
      assert length(uploaded_events(ctx)) == 1
      assert Repo.aggregate(Snapshot, :count) == 1

      path = "goodflows/specs/project/events/spec.md"
      changed = put_in(@body, ["files", path], @files[path] <> "One more line.\n")
      ctx.sk_conn |> put_json(specs_path(ctx), changed) |> json_response(201)

      shown = ctx.sk_conn |> get(specs_path(ctx)) |> json_response(200)
      assert shown["data"]["files"][path] == @files[path] <> "One more line.\n"
      assert length(uploaded_events(ctx)) == 2

      reordered = Map.put(changed, "archived", ["add-stored-changes", "add-change-states"])
      ctx.sk_conn |> put_json(specs_path(ctx), reordered) |> json_response(201)

      assert %{"archived" => ["add-stored-changes", "add-change-states"]} =
               ctx.sk_conn |> get(specs_path(ctx)) |> json_response(200) |> Map.get("data")

      assert Repo.aggregate(Snapshot, :count) == 3
      assert Repo.aggregate(from(s in Snapshot, where: s.current), :count) == 1
    end

    test "public keys get 403 on both routes and change nothing", ctx do
      ctx.sk_conn |> put_json(specs_path(ctx), @body) |> json_response(201)
      before = current(ctx)

      assert ctx.pk_conn |> get(specs_path(ctx)) |> json_response(403)

      changed = put_in(@body, ["commit"], "abcdef0")
      assert ctx.pk_conn |> put_json(specs_path(ctx), changed) |> json_response(403)
      assert current(ctx).id == before.id
      assert length(uploaded_events(ctx)) == 1
    end

    test "another account's key cannot read or upload", ctx do
      other = ctx.other_conn
      assert other |> get(specs_path(ctx)) |> json_response(404)
      assert other |> put_json(specs_path(ctx), @body) |> json_response(404)
      assert current(ctx) == nil
    end

    test "the snapshot current when a validation starts is the last committed upload", ctx do
      ctx.sk_conn |> put_json(specs_path(ctx), @body) |> json_response(201)

      ctx.sk_conn
      |> put_json(specs_path(ctx), %{@body | "commit" => "abcdef0"})
      |> json_response(201)

      assert current(ctx).commit == "abcdef0"
    end
  end

  describe "limits (scenario 2)" do
    defp refused(ctx, body) do
      response = ctx.sk_conn |> put_json(specs_path(ctx), body) |> json_response(422)
      response["errors"]
    end

    test "malformed uploads are 422 naming the field and store nothing", ctx do
      ctx.sk_conn |> put_json(specs_path(ctx), @body) |> json_response(201)
      before = current(ctx)
      req = "## Requirements\n"

      assert %{"files.goodflows/specs/Bad/spec.md" => [_]} =
               refused(ctx, put_in(@body, ["files"], %{"goodflows/specs/Bad/spec.md" => req}))

      assert %{"files.goodflows/other/spec.md" => [_]} =
               refused(ctx, put_in(@body, ["files"], %{"goodflows/other/spec.md" => req}))

      assert %{"body" => [_]} = refused(ctx, Map.put(@body, "branch", "main"))
      assert %{"commit" => [_]} = refused(ctx, %{@body | "commit" => "xyz"})
      assert %{"commit" => [_]} = refused(ctx, %{@body | "commit" => "ABCDEF0"})
      assert %{"archived" => [_]} = refused(ctx, Map.delete(@body, "archived"))

      no_heading = "## Requirement\n### Requirement: x\n"

      assert %{"files.goodflows/specs/a/spec.md" => [message]} =
               refused(
                 ctx,
                 put_in(@body, ["files"], %{"goodflows/specs/a/spec.md" => no_heading})
               )

      assert message =~ "## Requirements"

      assert %{"files.goodflows/specs/a/spec.md" => [_]} =
               refused(
                 ctx,
                 put_in(@body, ["files"], %{"goodflows/specs/a/spec.md" => "## Requirements\n\0"})
               )

      assert %{"archived[0]" => [_]} = refused(ctx, %{@body | "archived" => ["Bad_Id"]})
      assert %{"archived" => [_]} = refused(ctx, %{@body | "archived" => ["a", "a"]})

      assert %{"archived" => [_]} =
               refused(ctx, %{@body | "archived" => Enum.map(1..10_001, &"c#{&1}")})

      assert current(ctx).id == before.id
      assert Repo.aggregate(Snapshot, :count) == 1
      assert length(uploaded_events(ctx)) == 1

      assert ctx.sk_conn
             |> put_json(specs_path(ctx), %{@body | "archived" => Enum.map(1..10_000, &"c#{&1}")})
             |> json_response(201)
    end

    test "more than 500 files or 8 MiB of text is 422, storing nothing", ctx do
      files = Map.new(1..501, &{"goodflows/specs/c#{&1}/spec.md", "## Requirements\n"})
      assert %{"files" => [message]} = refused(ctx, %{@body | "files" => files})
      assert message =~ "500"

      files = Map.new(1..500, &{"goodflows/specs/c#{&1}/spec.md", "## Requirements\n"})

      assert ctx.sk_conn
             |> put_json(specs_path(ctx), %{@body | "files" => files})
             |> json_response(201)

      big = "## Requirements\n" <> String.duplicate("x", 8_388_609 - 16)
      assert byte_size(big) == 8_388_609
      files = %{"goodflows/specs/a/spec.md" => big}
      assert %{"files" => [_]} = refused(ctx, %{@body | "files" => files, "commit" => "abcdef1"})

      assert Repo.aggregate(Snapshot, :count) == 1
    end

    test "a body over 16 MiB is 413; bad JSON 400; wrong type 415", ctx do
      huge = "## Requirements\n" <> String.duplicate("x", 16_777_216)
      body = %{@body | "files" => %{"goodflows/specs/a/spec.md" => huge}}
      assert ctx.sk_conn |> put_json(specs_path(ctx), body) |> json_response(413)

      assert ctx.sk_conn |> put_json(specs_path(ctx), "{not json") |> json_response(400)

      assert ctx.sk_conn
             |> put_req_header("content-type", "text/plain")
             |> put(specs_path(ctx), Jason.encode!(@body))
             |> json_response(415)

      assert Repo.aggregate(Snapshot, :count) == 0
      assert uploaded_events(ctx) == []
    end
  end
end
