defmodule GoodFlowsWeb.Api.V1.StoredChangeTypeTest do
  # add-change-types, stored-changes slice. Scenario numbers are
  # qa-scenarios.md's; the rules of each type are covered case by case in
  # GoodFlows.StoredChanges.ChangeTypesTest.
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query, only: [from: 2]
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Repo
  alias GoodFlows.StoredChangeFixtures
  alias GoodFlows.StoredChanges.{Change, Version}
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx, do: %{project: project_fixture(ctx.account)}

  defp cpath(ctx, suffix \\ ""), do: "/api/v1/projects/#{ctx.project.slug}/changes#{suffix}"

  defp create(ctx, id, attrs \\ %{}),
    do: post_json(ctx.sk_conn, cpath(ctx), Map.merge(%{"id" => id, "title" => id}, attrs))

  defp push(ctx, id, files, base, extra \\ %{}) do
    source = %{"commit" => nil, "branch" => nil, "dirty" => false}
    body = Map.merge(%{"files" => files, "source" => source, "base_version" => base}, extra)
    post_json(ctx.sk_conn, cpath(ctx, "/#{id}/versions"), body)
  end

  defp archive(ctx, id, files, base) do
    files = Map.put(files, "verification.md", StoredChangeFixtures.verification_md(id))
    push(ctx, id, files, base, %{"archive" => true})
  end

  # The default approver policy wants a member other than the pusher.
  defp move(ctx, id, body), do: post_json(ctx.member_sk_conn, cpath(ctx, "/#{id}/state"), body)

  defp approve(ctx, id, version),
    do: move(ctx, id, %{"to" => "ready_for_agent", "version" => version})

  defp read(ctx, suffix, conn \\ nil),
    do: (conn || ctx.sk_conn) |> get(cpath(ctx, suffix)) |> json_response(200)

  defp change_md(id, nil), do: StoredChangeFixtures.change_md(id)
  defp change_md(id, type), do: StoredChangeFixtures.change_md(id, "type: #{type}\n")

  defp files(id, type),
    do: %{"change.md" => change_md(id, type), "qa-scenarios.md" => StoredChangeFixtures.qa_md(id)}

  defp chore(id), do: %{"change.md" => change_md(id, "chore")}

  defp open_cr(ctx, id) do
    ctx.sk_conn
    |> post_json(crs_path(ctx.project.slug), %{
      "title" => "Build it",
      "source_branch" => "feat/#{id}",
      "change_id" => id
    })
    |> json_response(201)
  end

  defp row(ctx, id), do: Repo.get_by!(Change, project_id: ctx.project.id, change_id: id)

  # Makes every version and change read as stored by a server without types.
  defp untype! do
    Repo.update_all(Version, set: [type: nil])
    Repo.update_all(Change, set: [type: nil])
  end

  describe "scenario 1: creating and reading typed changes" do
    test "a create takes an optional type and refuses any other value", ctx do
      fix = ctx |> create("a-fix", %{"type" => "fix"}) |> json_response(201)
      assert_schema(fix, "StoredChangeResponse", ApiSpec.spec())
      assert fix["data"]["type"] == "fix"
      assert (ctx |> create("a-plain") |> json_response(201))["data"]["type"] == "feature"

      for bad <- ["docs", "", nil, 1, ["fix"]] do
        refused = ctx |> create("a-bad", %{"type" => bad}) |> json_response(422)
        assert Map.keys(refused["errors"]) == ["type"], inspect(bad)
      end

      listed = read(ctx, "")
      assert_schema(listed, "StoredChangeListResponse", ApiSpec.spec())
      types = Map.new(listed["data"], &{&1["change_id"], &1["type"]})
      assert types == %{"a-fix" => "fix", "a-plain" => "feature"}
      assert read(ctx, "/a-fix")["data"]["type"] == "fix"
    end

    test "after a push every read carries the latest version's type", ctx do
      ctx |> create("a-fix", %{"type" => "fix"}) |> json_response(201)
      ctx |> create("a-plain") |> json_response(201)

      pushed = ctx |> push("a-fix", chore("a-fix"), 0) |> json_response(201)
      assert_schema(pushed, "StoredChangePushResponse", ApiSpec.spec())
      assert pushed["data"]["type"] == "chore"

      duplicate = ctx |> push("a-fix", chore("a-fix"), 1) |> json_response(200)
      assert duplicate["data"]["type"] == "chore"
      assert read(ctx, "/a-fix")["data"]["type"] == "chore"
      assert_schema(read(ctx, "/a-fix/versions/1"), "StoredChangeVersionResponse", ApiSpec.spec())

      ctx |> push("a-fix", files("a-fix", "fix"), 1) |> json_response(201)
      assert read(ctx, "/a-fix/versions/1")["data"]["type"] == "chore"
      assert read(ctx, "/a-fix/versions/2")["data"]["type"] == "fix"
      assert read(ctx, "/a-fix")["data"]["type"] == "fix"

      conflict = ctx |> push("a-fix", files("a-fix", "feature"), 1) |> json_response(409)
      assert_schema(conflict, "StoredChangeConflictResponse", ApiSpec.spec())

      assert %{"error" => "version_conflict", "latest_version" => 2, "type" => "fix"} =
               conflict["errors"]

      for {id, refused} <- [
            {"a-plain", push(ctx, "a-plain", files("a-plain", nil), 1)},
            {"a-fix", approve(ctx, "a-fix", 1)}
          ] do
        errors = json_response(refused, 409)["errors"]
        assert errors["error"] == "version_conflict"
        refute Map.has_key?(errors, "type"), id
      end

      for conn <- [ctx.sk_conn, ctx.pk_conn] do
        types = Map.new(read(ctx, "", conn)["data"], &{&1["change_id"], &1["type"]})
        assert types == %{"a-fix" => "fix", "a-plain" => "feature"}
      end

      assert Enum.map(read(ctx, "/a-fix/versions")["data"], & &1["type"]) == ["fix", "chore"]

      for version <- read(ctx, "/a-fix/versions", ctx.pk_conn)["data"],
          do: refute(Map.has_key?(version, "type"))
    end
  end

  describe "scenario 2: each type is held to its own rules" do
    defp validate(ctx, files) do
      data =
        ctx.sk_conn
        |> post_json(cpath(ctx, "/validate"), %{"files" => files})
        |> json_response(200)
        |> Map.fetch!("data")

      {data["valid"], data["errors"] |> Enum.map(& &1["path"]) |> Enum.uniq(), data["warnings"]}
    end

    test "the validate route applies the rules of the files' type", ctx do
      assert validate(ctx, files("try", "fix")) == {true, [], []}

      assert validate(ctx, Map.delete(files("try", "fix"), "qa-scenarios.md")) ==
               {false, ["qa-scenarios.md"], []}

      assert validate(ctx, chore("try")) == {true, [], []}
      assert validate(ctx, files("try", "chore")) == {false, ["qa-scenarios.md"], []}
    end

    test "an unknown type is stored as a feature with an error on change.md", ctx do
      ctx |> create("a-doc") |> json_response(201)
      pushed = ctx |> push("a-doc", files("a-doc", "docs"), 0) |> json_response(201)

      assert %{"type" => "feature", "validation" => %{"valid" => false, "errors" => errors}} =
               pushed["data"]

      assert [%{"path" => "change.md", "message" => message}] = errors
      assert message =~ "type must be feature, fix or chore"
    end
  end

  describe "scenario 3: a chore is approved and archived without scenarios" do
    test "from its first push to its archived version", ctx do
      ctx |> create("a-chore") |> json_response(201)
      ctx |> push("a-chore", chore("a-chore"), 0) |> json_response(201)
      ctx |> move("a-chore", %{"to" => "ready_for_human"}) |> json_response(200)

      assert (ctx |> approve("a-chore", 1) |> json_response(200))["data"]["approved_version"] == 1
      open_cr(ctx, "a-chore")

      archived = ctx |> archive("a-chore", chore("a-chore"), 1) |> json_response(201)
      assert %{"version" => 2, "archived" => true, "type" => "chore"} = archived["data"]

      refused = ctx |> archive("a-chore", files("a-chore", "chore"), 2) |> json_response(422)
      assert %{"files.qa-scenarios.md" => [message]} = refused["errors"]
      assert message =~ "approved version 1 is a chore, and a chore has no scenarios"
      assert message =~ "remove"
      assert map_size(refused["errors"]) == 1
      assert row(ctx, "a-chore").latest_version == 2
    end

    test "any other type still needs qa-scenarios.md to be approved", ctx do
      for type <- [nil, "fix"], id = "a-#{type || "feature"}" do
        ctx |> create(id) |> json_response(201)
        ctx |> push(id, %{"change.md" => change_md(id, type)}, 0) |> json_response(201)
        refused = ctx |> approve(id, 1) |> json_response(422)
        assert Map.keys(refused["errors"]) == ["files.qa-scenarios.md"]
        assert row(ctx, id).state == "backlog"
      end
    end
  end

  describe "scenario 4: an archive cannot change the approved type" do
    test "a fix is archived only as a fix", ctx do
      ctx |> create("a-fix") |> json_response(201)
      ctx |> push("a-fix", files("a-fix", "fix"), 0) |> json_response(201)
      ctx |> approve("a-fix", 1) |> json_response(200)
      open_cr(ctx, "a-fix")
      assert row(ctx, "a-fix").state == "in_progress"

      refused = ctx |> archive("a-fix", files("a-fix", nil), 1) |> json_response(422)
      assert %{"files.change.md" => [message]} = refused["errors"]
      assert message =~ "type: fix"
      assert map_size(refused["errors"]) == 1

      # As a chore, both files are at fault.
      refused = ctx |> archive("a-fix", chore("a-fix"), 1) |> json_response(422)
      assert Map.keys(refused["errors"]) == ["files.change.md", "files.qa-scenarios.md"]
      assert row(ctx, "a-fix").latest_version == 1

      archived = ctx |> archive("a-fix", files("a-fix", "fix"), 1) |> json_response(201)
      assert %{"archived" => true, "type" => "fix"} = archived["data"]
    end

    test "a feature approved before scenarios were required needs a new approval to archive",
         ctx do
      StoredChangeFixtures.store_change!(ctx.project, ctx.sk_key, "bare",
        state: "in_progress",
        approved: true
      )

      refused = ctx |> archive("bare", files("bare", nil), 1) |> json_response(422)
      assert %{"files.qa-scenarios.md" => [message]} = refused["errors"]
      assert message =~ "approve it"
    end
  end

  describe "scenario 7: changes stored before the upgrade read as features" do
    test "in every read, with their validation unchanged", ctx do
      ctx |> create("old") |> json_response(201)
      ctx |> create("old-empty", %{"type" => "fix"}) |> json_response(201)
      pushed = ctx |> push("old", files("old", nil), 0) |> json_response(201)
      untype!()

      assert Enum.map(read(ctx, "")["data"], & &1["type"]) == ["feature", "feature"]
      assert read(ctx, "/old-empty")["data"]["type"] == "feature"
      assert Enum.map(read(ctx, "/old/versions")["data"], & &1["type"]) == ["feature"]

      for suffix <- ["/old", "/old/versions/1"] do
        shown = read(ctx, suffix)["data"]
        assert shown["type"] == "feature"
        assert shown["validation"] == pushed["data"]["validation"]
      end

      assert (ctx |> approve("old", 1) |> json_response(200))["data"]["approved_version"] == 1
      open_cr(ctx, "old")
      refused = ctx |> archive("old", files("old", "fix"), 1) |> json_response(422)
      assert Map.keys(refused["errors"]) == ["files.change.md"]

      assert (ctx |> archive("old", files("old", nil), 1) |> json_response(201))["data"]["type"] ==
               "feature"
    end

    test "a gate refuses one whose change.md has a type until it is pushed with an edit", ctx do
      ctx |> create("old") |> json_response(201)
      ctx |> push("old", files("old", "fix"), 0) |> json_response(201)
      untype!()

      refused = ctx |> approve("old", 1) |> json_response(409)

      assert %{"error" => "change_invalid", "validation" => %{"errors" => [error]}} =
               refused["errors"]

      assert %{"path" => "change.md", "message" => message} = error
      assert message =~ "push the change again with an edit"
      assert row(ctx, "old").state == "backlog"

      # The same bytes are a duplicate, so they do not give it a type.
      same = ctx |> push("old", files("old", "fix"), 1) |> json_response(200)
      assert %{"duplicate" => true, "type" => "feature"} = same["data"]

      edited = Map.update!(files("old", "fix"), "change.md", &(&1 <> "Edited.\n"))

      assert (ctx |> push("old", edited, 1) |> json_response(201))["data"]["type"] == "fix"
      ctx |> approve("old", 2) |> json_response(200)
    end

    test "a version a server without types stores takes the change's type back to feature", ctx do
      ctx |> create("rolling", %{"type" => "chore"}) |> json_response(201)
      ctx |> push("rolling", chore("rolling"), 0) |> json_response(201)
      change = row(ctx, "rolling")

      # What the previous release writes: the change row, then the version
      # row, neither naming a type.
      first = Repo.get_by!(Version, stored_change_id: change.id, version: 1)

      Repo.update_all(from(c in Change, where: c.id == ^change.id), set: [latest_version: 2])

      Repo.insert_all("stored_change_versions", [
        %{
          id: Ecto.UUID.bingenerate(),
          stored_change_id: Ecto.UUID.dump!(change.id),
          version: 2,
          archived: false,
          files: files("rolling", nil),
          digest: "another",
          dirty: false,
          account_user_id: Ecto.UUID.dump!(first.account_user_id),
          api_key_id: Ecto.UUID.dump!(first.api_key_id),
          inserted_at: DateTime.utc_now()
        }
      ])

      assert [%{"version" => 2, "type" => "feature"}] = read(ctx, "")["data"]
      assert read(ctx, "/rolling")["data"]["type"] == "feature"
    end
  end

  test "OpenAPI describes type on the create and on every read that carries it", %{conn: conn} do
    schemas =
      conn |> get(~p"/api/v1/openapi") |> json_response(200) |> get_in(~w(components schemas))

    types = ~w(feature fix chore)
    create = schemas["StoredChangeCreateRequest"]
    assert create["properties"]["type"]["enum"] == types
    refute "type" in create["required"]

    for name <- ~w(StoredChangeResponse StoredChangeVersionResponse StoredChangePushResponse) do
      data = schemas[name]["properties"]["data"]
      assert %{"enum" => ^types} = type = data["properties"]["type"]
      refute type["nullable"], name
      assert "type" in data["required"], name
    end

    for {name, required?} <- [
          {"StoredChangeListResponse", true},
          {"StoredChangeVersionListResponse", false}
        ] do
      items = schemas[name]["properties"]["data"]["items"]
      assert items["properties"]["type"]["enum"] == types
      assert "type" in items["required"] == required?, name
    end
  end
end
