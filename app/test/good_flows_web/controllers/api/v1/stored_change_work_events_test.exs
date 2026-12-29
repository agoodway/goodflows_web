defmodule GoodFlowsWeb.Api.V1.StoredChangeWorkEventsTest do
  # The feed events of field edits and tag writes: change_updated,
  # tag_created, tag_updated and tag_deleted, the unassign of a departed
  # member, webhook selection of the new types, and their OpenAPI entries.
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Accounts
  alias GoodFlows.Repo
  alias GoodFlows.StoredChanges.Change
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx do
    owner = Repo.preload(ctx.sk_key, account_user: :user).account_user
    user = user_fixture(%{email: "user-#{System.unique_integer([:positive])}@example.com"})
    _member = account_user_fixture(ctx.account, user, :member)

    %{project: project_fixture(ctx.account), owner: owner, user: user}
  end

  @new_types ~w(change_updated tag_created tag_updated tag_deleted)

  defp cpath(ctx, suffix \\ ""), do: "/api/v1/projects/#{ctx.project.slug}/changes#{suffix}"
  defp tpath(ctx, suffix \\ ""), do: "/api/v1/projects/#{ctx.project.slug}/tags#{suffix}"

  defp create(ctx, id),
    do:
      ctx.sk_conn
      |> post_json(cpath(ctx), %{"id" => id, "title" => id})
      |> json_response(201)

  defp patch_json(conn, path, body) do
    conn
    |> put_req_header("content-type", "application/json")
    |> patch(path, Jason.encode!(body))
  end

  defp edit(ctx, id, body), do: ctx.sk_conn |> patch_json(cpath(ctx, "/#{id}"), body)

  defp tag!(ctx, name, color \\ "gray"),
    do:
      ctx.sk_conn
      |> post_json(tpath(ctx), %{"name" => name, "color" => color})
      |> json_response(201)

  defp feed(conn, ctx) do
    conn
    |> get("/api/v1/projects/#{ctx.project.slug}/events")
    |> json_response(200)
    |> Map.fetch!("data")
  end

  defp new_events(ctx), do: Enum.filter(feed(ctx.sk_conn, ctx), &(&1["type"] in @new_types))

  defp key_actor(ctx),
    do: %{"user_id" => ctx.owner.user.id, "key_id" => ctx.sk_key.id, "channel" => "cli"}

  defp stored(ctx, id), do: Repo.get_by!(Change, project_id: ctx.project.id, change_id: id)

  test "scenario 10: field and tag edits are recorded in the feed", ctx do
    # f-1 first, so placing f-2 before f-1 moves it.
    for id <- ~w(f-1 f-2), do: create(ctx, id)
    tag!(ctx, "frontend")
    tag!(ctx, "t01")
    edit(ctx, "f-1", %{"tags" => ["frontend", "t01"]}) |> json_response(200)
    edit(ctx, "f-2", %{"priority" => "high", "tags" => ["frontend"]}) |> json_response(200)
    seen = length(new_events(ctx))

    # 1. Only the fields that changed, with the acting key as actor.
    edit(ctx, "f-2", %{"priority" => "medium", "tags" => ["frontend"]}) |> json_response(200)
    [event] = ctx |> new_events() |> Enum.drop(seen)
    assert event["type"] == "change_updated"
    assert event["number"] == nil
    assert event["data"] == %{"change_id" => "f-2", "priority" => "medium"}
    assert event["actor"] == key_actor(ctx)
    assert_schema(event, "ProjectEvent", ApiSpec.spec())

    # 2. A placement carries the neighbour as sent.
    edit(ctx, "f-2", %{"rank" => %{"before" => "f-1"}}) |> json_response(200)

    assert [%{"data" => %{"change_id" => "f-2", "rank" => %{"before" => "f-1"}}}] =
             ctx |> new_events() |> Enum.drop(seen + 1)

    # 3. Tag create, rename with recolor, two taggings, then one tag_deleted.
    seen = length(new_events(ctx))
    tag!(ctx, "ops")

    ctx.sk_conn
    |> patch_json(tpath(ctx, "/ops"), %{"name" => "infra", "color" => "teal"})
    |> json_response(200)

    edit(ctx, "f-1", %{"tags" => ["frontend", "t01", "infra"]}) |> json_response(200)
    edit(ctx, "f-2", %{"tags" => ["frontend", "INFRA"]}) |> json_response(200)
    ctx.sk_conn |> delete(tpath(ctx, "/infra")) |> response(204)

    assert [created, updated, tag_f1, tag_f2, deleted] =
             ctx |> new_events() |> Enum.drop(seen)

    assert %{
             "type" => "tag_created",
             "number" => nil,
             "data" => %{"name" => "ops", "color" => "gray"}
           } =
             created

    assert created["actor"] == key_actor(ctx)

    assert %{
             "type" => "tag_updated",
             "data" => %{"from_name" => "ops", "name" => "infra", "color" => "teal"}
           } = updated

    assert %{"type" => "change_updated", "data" => %{"change_id" => "f-1", "tags" => tags_1}} =
             tag_f1

    assert tags_1 == ["frontend", "infra", "t01"]

    assert %{
             "type" => "change_updated",
             "data" => %{"change_id" => "f-2", "tags" => ["frontend", "infra"]}
           } =
             tag_f2

    assert %{"type" => "tag_deleted", "number" => nil, "data" => %{"name" => "infra"}} = deleted
    assert deleted["actor"] == key_actor(ctx)

    for event <- [created, updated, deleted],
        do: assert_schema(event, "ProjectEvent", ApiSpec.spec())

    # 4. A tag edit that changes nothing records nothing.
    seen = length(new_events(ctx))

    ctx.sk_conn
    |> patch_json(tpath(ctx, "/FRONTEND"), %{"color" => "gray"})
    |> json_response(200)

    # 5. A placement where the change already stands records nothing.
    before = stored(ctx, "f-2").updated_at
    edit(ctx, "f-2", %{"rank" => %{"before" => "f-1"}}) |> json_response(200)
    assert stored(ctx, "f-2").updated_at == before
    assert length(new_events(ctx)) == seen

    # 6. Webhooks select the new types.
    hook =
      ctx.sk_conn
      |> post_json("/api/v1/projects/#{ctx.project.slug}/webhooks", %{
        "url" => "https://hooks.example.com/amp/#{System.unique_integer([:positive])}",
        "types" => @new_types
      })
      |> json_response(201)

    assert hook["data"]["types"] == @new_types
  end

  test "each field is carried with its new value, and a no-op edit records nothing", ctx do
    create(ctx, "f-1")
    create(ctx, "f-2")

    edit(ctx, "f-2", %{
      "title" => "  Renamed  ",
      "assignee" => String.upcase(ctx.user.email),
      "rank" => %{"before" => "f-1"}
    })
    |> json_response(200)

    assert [%{"data" => data}] = new_events(ctx)

    assert data == %{
             "change_id" => "f-2",
             "title" => "Renamed",
             "assignee" => ctx.user.id,
             "rank" => %{"before" => "f-1"}
           }

    edit(ctx, "f-2", %{"title" => "Renamed", "assignee" => ctx.user.email}) |> json_response(200)
    assert length(new_events(ctx)) == 1

    edit(ctx, "f-2", %{"assignee" => nil}) |> json_response(200)
    assert [_, %{"data" => %{"change_id" => "f-2", "assignee" => nil}}] = new_events(ctx)
  end

  test "refused edits and tag writes record no event", ctx do
    create(ctx, "f-1")
    tag!(ctx, "api")
    seen = length(new_events(ctx))

    edit(ctx, "f-1", %{"priority" => "critical"}) |> json_response(422)
    edit(ctx, "f-1", %{"title" => "x", "assignee" => "nobody@example.com"}) |> json_response(422)
    edit(ctx, "f-1", %{"priority" => "high", "tags" => ["bakend"]}) |> json_response(422)

    edit(ctx, "f-1", %{"priority" => "high", "rank" => %{"after" => "no-such"}})
    |> json_response(422)

    ctx.sk_conn |> post_json(tpath(ctx), %{"name" => "API"}) |> json_response(409)
    ctx.sk_conn |> patch_json(tpath(ctx, "/no-such"), %{"color" => "red"}) |> json_response(404)
    ctx.sk_conn |> delete(tpath(ctx, "/no-such")) |> json_response(404)
    ctx.pk_conn |> patch_json(cpath(ctx, "/f-1"), %{"priority" => "high"}) |> json_response(403)

    assert length(new_events(ctx)) == seen
  end

  test "a public key reads the new events with actor null", ctx do
    create(ctx, "f-1")
    tag!(ctx, "api")
    edit(ctx, "f-1", %{"tags" => ["api"]}) |> json_response(200)

    events = Enum.filter(feed(ctx.pk_conn, ctx), &(&1["type"] in @new_types))

    assert [
             %{"type" => "tag_created", "actor" => nil},
             %{"type" => "change_updated", "actor" => nil}
           ] =
             events

    assert Enum.at(events, 1)["data"] == %{"change_id" => "f-1", "tags" => ["api"]}
  end

  test "a member leaving the account unassigns their changes with one event each, actor null",
       ctx do
    for id <- ~w(mine also-mine kept), do: create(ctx, id)
    edit(ctx, "mine", %{"assignee" => ctx.user.email}) |> json_response(200)
    edit(ctx, "also-mine", %{"assignee" => ctx.user.email}) |> json_response(200)
    edit(ctx, "kept", %{"assignee" => ctx.owner.user.email}) |> json_response(200)
    seen = length(new_events(ctx))

    {:ok, _removed} = Accounts.remove_user_from_account(ctx.account, ctx.user)

    unassigned = ctx |> new_events() |> Enum.drop(seen)
    assert length(unassigned) == 2

    for event <- unassigned do
      assert %{"type" => "change_updated", "number" => nil, "actor" => nil} = event
      assert Map.keys(event["data"]) |> Enum.sort() == ["assignee", "change_id"]
      assert event["data"]["assignee"] == nil
    end

    assert unassigned |> Enum.map(& &1["data"]["change_id"]) |> Enum.sort() == ~w(also-mine mine)
  end

  test "a description edit is recorded, and public keys see its text as null", ctx do
    create(ctx, "d-1")
    ctx |> edit("d-1", %{"description" => "Internal plan."}) |> json_response(200)

    assert [%{"data" => data}] = new_events(ctx)
    assert data == %{"change_id" => "d-1", "description" => "Internal plan."}

    public = Enum.find(feed(ctx.pk_conn, ctx), &(&1["type"] == "change_updated"))
    assert public["data"] == %{"change_id" => "d-1", "description" => nil}
  end

  test "scenario 12: the OpenAPI document lists the new event types with their payloads", %{
    conn: conn
  } do
    doc = conn |> get(~p"/api/v1/openapi") |> json_response(200)
    event = doc["components"]["schemas"]["ProjectEvent"]

    for type <- @new_types, do: assert(type in event["properties"]["type"]["enum"])

    [_, updated] = Regex.run(~r/- `change_updated`:(.*?)\n- `/s, event["description"])

    for field <- ~w(change_id title description assignee priority tags rank),
        do: assert(updated =~ "`#{field}`")

    assert event["description"] =~ "`tag_created`: `name`, `color`"
    assert event["description"] =~ "`tag_updated`: `from_name`, `name`, `color`"
    assert event["description"] =~ "`tag_deleted`: `name`"
  end
end
