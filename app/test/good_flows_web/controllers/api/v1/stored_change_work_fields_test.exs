defmodule GoodFlowsWeb.Api.V1.StoredChangeWorkFieldsTest do
  # Editing a change's work fields (title, assignee, priority, tags, board
  # rank) with PATCH, reading them back, listing by them, and key access.
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.SpryFixtures
  import GoodFlows.StoredChangeFixtures, only: [change_md: 2, qa_md: 1]
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Repo
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.Change
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx do
    owner = Repo.preload(ctx.sk_key, account_user: :user).account_user
    user = user_fixture(%{email: "user-#{System.unique_integer([:positive])}@example.com"})
    member = account_user_fixture(ctx.account, user, :member)

    %{project: project_fixture(ctx.account), owner: owner, user: user, member: member}
  end

  @source %{"commit" => nil, "branch" => nil, "dirty" => true}

  defp cpath(ctx, suffix \\ ""), do: "/api/v1/projects/#{ctx.project.slug}/changes#{suffix}"
  defp tpath(ctx, suffix \\ ""), do: "/api/v1/projects/#{ctx.project.slug}/tags#{suffix}"

  defp create(ctx, id, title \\ nil),
    do:
      ctx.sk_conn
      |> post_json(cpath(ctx), %{"id" => id, "title" => title || id})
      |> json_response(201)

  defp files(id),
    do: %{
      "change.md" => change_md(id, "size: small\ndoor: two_way\n"),
      "qa-scenarios.md" => qa_md(id)
    }

  defp push_v(ctx, id, base) do
    ctx.sk_conn
    |> post_json(cpath(ctx, "/#{id}/versions"), %{
      "files" => files(id),
      "source" => @source,
      "base_version" => base
    })
    |> json_response(201)
  end

  defp move(ctx, id, body),
    do: ctx.sk_conn |> post_json(cpath(ctx, "/#{id}/state"), body) |> json_response(200)

  defp patch_json(conn, path, body) do
    conn
    |> put_req_header("content-type", "application/json")
    |> patch(path, Jason.encode!(body))
  end

  defp edit(ctx, id, body, conn \\ nil),
    do: (conn || ctx.sk_conn) |> patch_json(cpath(ctx, "/#{id}"), body)

  defp read(ctx, id), do: ctx.sk_conn |> get(cpath(ctx, "/#{id}")) |> json_response(200)

  defp ids(ctx, query, conn \\ nil) do
    (conn || ctx.sk_conn)
    |> get(cpath(ctx, query))
    |> json_response(200)
    |> Map.fetch!("data")
    |> Enum.map(& &1["change_id"])
  end

  defp tag!(ctx, name, color \\ "gray"),
    do:
      ctx.sk_conn
      |> post_json(tpath(ctx), %{"name" => name, "color" => color})
      |> json_response(201)

  defp stored(ctx, id), do: Repo.get_by!(Change, project_id: ctx.project.id, change_id: id)

  describe "description" do
    test "is optional at creation, edited and cleared without a version", ctx do
      assert create(ctx, "bare")["data"]["description"] == nil

      created =
        ctx.sk_conn
        |> post_json(cpath(ctx), %{
          "id" => "noted",
          "title" => "Noted",
          "description" => "  First line.\r\n\r\n\tSecond line. \n"
        })
        |> json_response(201)

      assert_schema(created, "StoredChangeResponse", ApiSpec.spec())
      assert created["data"]["description"] == "First line.\n\n\tSecond line."

      push_v(ctx, "noted", 0)
      edited = ctx |> edit("noted", %{"description" => "Later."}) |> json_response(200)
      assert %{"description" => "Later.", "title" => "Noted", "version" => 1} = edited["data"]
      assert read(ctx, "noted")["data"]["description"] == "Later."

      ctx |> edit("noted", %{"title" => "Renamed"}) |> json_response(200)
      assert read(ctx, "noted")["data"]["description"] == "Later."

      for blank <- [nil, " \n "] do
        ctx |> edit("noted", %{"description" => "Again."}) |> json_response(200)
        cleared = ctx |> edit("noted", %{"description" => blank}) |> json_response(200)
        assert cleared["data"]["description"] == nil
      end
    end

    test "is at most 4,000 characters after trimming", ctx do
      longest = String.duplicate("é", 4_000)
      create(ctx, "long")

      edited = ctx |> edit("long", %{"description" => " #{longest}\n"}) |> json_response(200)
      assert edited["data"]["description"] == longest

      for bad <- [longest <> "é", 5] do
        assert %{"errors" => %{"description" => [_message]}} =
                 ctx |> edit("long", %{"description" => bad}) |> json_response(422)

        assert %{"errors" => %{"description" => [_message]}} =
                 ctx.sk_conn
                 |> post_json(cpath(ctx), %{"id" => "bad", "title" => "t", "description" => bad})
                 |> json_response(422)
      end

      assert read(ctx, "long")["data"]["description"] == longest
    end
  end

  describe "PATCH" do
    test "scenario 1: field edits create no version and keep state and approval", ctx do
      created = create(ctx, "edit-me", "First")
      assert_schema(created, "StoredChangeResponse", ApiSpec.spec())

      assert %{"priority" => "none", "assignee" => nil, "tags" => []} = created["data"]
      assert created["data"]["updated_at"]

      push_v(ctx, "edit-me", 0)
      move(ctx, "edit-me", %{"to" => "ready_for_agent", "version" => 1})
      before = stored(ctx, "edit-me")

      edited =
        ctx
        |> edit("edit-me", %{"title" => "  Second  ", "priority" => "high"})
        |> json_response(200)

      assert_schema(edited, "StoredChangeResponse", ApiSpec.spec())
      refute Map.has_key?(edited["data"], "files")

      for data <- [edited["data"], read(ctx, "edit-me")["data"]] do
        assert %{
                 "title" => "Second",
                 "priority" => "high",
                 "state" => "ready_for_agent",
                 "approved_version" => 1,
                 "version" => 1
               } = data
      end

      after_edit = stored(ctx, "edit-me")
      assert DateTime.after?(after_edit.updated_at, before.updated_at)
      assert after_edit.latest_version == 1

      versions = ctx.sk_conn |> get(cpath(ctx, "/edit-me/versions")) |> json_response(200)
      assert [%{"version" => 1}] = versions["data"]
      moves = ctx.sk_conn |> get(cpath(ctx, "/edit-me/transitions")) |> json_response(200)
      assert length(moves["data"]) == 2

      # The same body again changes nothing, not even updated_at.
      assert ctx
             |> edit("edit-me", %{"title" => "Second", "priority" => "high"})
             |> json_response(200)

      assert stored(ctx, "edit-me").updated_at == after_edit.updated_at

      for {body, field} <- [
            {%{"color" => "red"}, "body"},
            {%{}, "body"},
            {%{"title" => ""}, "title"},
            {%{"title" => "a\tb"}, "title"},
            {%{"title" => "a\u0085b"}, "title"},
            {%{"title" => "a\u007Fb"}, "title"},
            {%{"rank" => %{"before" => "x", "after" => "y"}}, "rank"},
            {%{"rank" => %{}}, "rank"},
            {%{"priority" => "high", "assignee" => 5}, "assignee"},
            {%{"tags" => "api"}, "tags"}
          ] do
        errors = ctx |> edit("edit-me", body) |> json_response(422)
        assert Map.has_key?(errors["errors"], field), "#{inspect(body)}: #{inspect(errors)}"
      end

      assert ctx.sk_conn |> patch_json(cpath(ctx, "/edit-me"), "[1]") |> json_response(422)
      assert stored(ctx, "edit-me").updated_at == after_edit.updated_at
      assert read(ctx, "edit-me")["data"]["title"] == "Second"

      move(ctx, "edit-me", %{"to" => "abandoned"})

      assert %{"data" => %{"priority" => "low", "state" => "abandoned"}} =
               ctx |> edit("edit-me", %{"priority" => "low"}) |> json_response(200)

      assert ctx |> edit("no-such", %{"priority" => "low"}) |> json_response(404)
      # 404 is decided before the body.
      assert ctx |> edit("no-such", %{"color" => "red"}) |> json_response(404)
    end

    test "pushes and moves set updated_at; a no-op move does not", ctx do
      create(ctx, "timed")
      t0 = stored(ctx, "timed").updated_at
      push_v(ctx, "timed", 0)
      t1 = stored(ctx, "timed").updated_at
      assert DateTime.after?(t1, t0)
      move(ctx, "timed", %{"to" => "ready_for_human"})
      t2 = stored(ctx, "timed").updated_at
      assert DateTime.after?(t2, t1)
      move(ctx, "timed", %{"to" => "ready_for_human"})
      assert stored(ctx, "timed").updated_at == t2
    end

    test "scenario 2: assign a change by member email", ctx do
      create(ctx, "add-login", "Add login")
      email = ctx.user.email

      assigned =
        ctx |> edit("add-login", %{"assignee" => String.upcase(email)}) |> json_response(200)

      assert assigned["data"]["assignee"] == %{"user_id" => ctx.user.id, "email" => email}

      refused =
        ctx |> edit("add-login", %{"assignee" => "nobody@example.com"}) |> json_response(422)

      assert refused["errors"]["error"] == "unknown_assignee"

      # Another account's member is not a member of this one.
      outsider = user_fixture()

      assert %{"errors" => %{"error" => "unknown_assignee"}} =
               ctx |> edit("add-login", %{"assignee" => outsider.email}) |> json_response(422)

      assert read(ctx, "add-login")["data"]["assignee"]["user_id"] == ctx.user.id

      [row] =
        ctx.pk_conn |> get(cpath(ctx)) |> json_response(200) |> Map.fetch!("data")

      assert row["assignee"] == %{"user_id" => ctx.user.id, "email" => nil}

      [row] = ctx.sk_conn |> get(cpath(ctx)) |> json_response(200) |> Map.fetch!("data")
      assert row["assignee"] == %{"user_id" => ctx.user.id, "email" => email}

      assert %{"data" => %{"assignee" => nil}} =
               ctx |> edit("add-login", %{"assignee" => nil}) |> json_response(200)
    end

    test "scenario 3: priority values and the priority sort", ctx do
      for id <- ~w(p-none p-low p-urgent p-high), do: create(ctx, id)

      for p <- ~w(low urgent high) do
        assert ctx |> edit("p-#{p}", %{"priority" => p}) |> json_response(200)
      end

      assert %{"errors" => %{"priority" => _}} =
               ctx |> edit("p-low", %{"priority" => "critical"}) |> json_response(422)

      assert read(ctx, "p-low")["data"]["priority"] == "low"
      assert ids(ctx, "?sort=priority&limit=200") == ~w(p-urgent p-high p-low p-none)

      # Ties break by updated_at, newest first, then id.
      create(ctx, "p-high2")
      ctx |> edit("p-high2", %{"priority" => "high"}) |> json_response(200)
      assert ids(ctx, "?sort=priority") == ~w(p-urgent p-high2 p-high p-low p-none)
    end

    test "scenario 4: place changes on the board", ctx do
      create(ctx, "first")

      for id <- ~w(card-a card-b card-c), do: create(ctx, id)

      rank = fn -> ids(ctx, "?sort=rank&limit=200") -- ["first"] end
      assert ids(ctx, "?sort=rank&limit=200") == ~w(first card-a card-b card-c)

      listed = ctx.sk_conn |> get(cpath(ctx, "?sort=rank")) |> json_response(200)
      refute Enum.any?(listed["data"], &Map.has_key?(&1, "rank"))
      refute Map.has_key?(read(ctx, "card-a")["data"], "rank")

      assert ctx |> edit("card-c", %{"rank" => %{"before" => "card-a"}}) |> json_response(200)
      assert rank.() == ~w(card-c card-a card-b)
      assert ids(ctx, "?sort=rank") == ~w(first card-c card-a card-b)

      assert ctx |> edit("card-a", %{"rank" => %{"after" => "card-b"}}) |> json_response(200)
      assert rank.() == ~w(card-c card-b card-a)

      push_v(ctx, "card-b", 0)
      move(ctx, "card-b", %{"to" => "ready_for_human"})
      ctx |> edit("card-b", %{"priority" => "high"}) |> json_response(200)
      assert rank.() == ~w(card-c card-b card-a)

      for neighbor <- ~w(card-a no-such) do
        refused =
          ctx |> edit("card-a", %{"rank" => %{"before" => neighbor}}) |> json_response(422)

        assert refused["errors"]["error"] == "unknown_neighbor"
      end

      assert rank.() == ~w(card-c card-b card-a)

      # A placement that leaves the order as it is changes nothing.
      at = stored(ctx, "card-b").updated_at
      assert ctx |> edit("card-b", %{"rank" => %{"after" => "card-c"}}) |> json_response(200)
      assert ctx |> edit("card-b", %{"rank" => %{"before" => "card-a"}}) |> json_response(200)
      assert stored(ctx, "card-b").updated_at == at

      create(ctx, "card-d")
      assert List.last(ids(ctx, "?sort=rank")) == "card-d"

      # Placing before the first change and after the last.
      assert ctx |> edit("card-d", %{"rank" => %{"before" => "first"}}) |> json_response(200)
      assert ctx |> edit("first", %{"rank" => %{"after" => "card-a"}}) |> json_response(200)
      assert ids(ctx, "?sort=rank") == ~w(card-d card-c card-b card-a first)
    end

    test "a placement lands even when its new rank equals its rank before a renumbering", ctx do
      for id <- ~w(p x y c), do: create(ctx, id)

      # x and y leave no room between them, so placing c after x renumbers
      # p, x, y and c (the whole project, so the run's ends are the rank
      # bounds) and then takes the middle between x and y. c starts at that
      # very rank.
      bound = 4_611_686_018_427_387_904
      gap = 4_294_967_296
      lower = -bound + gap
      step = div(bound - gap - lower, 5)
      target = lower + 2 * step + div(step, 2)

      for {id, rank} <- [
            {"p", -3_000_000_000_000_000_000},
            {"x", -2_000_000_000_000_000_000},
            {"y", -1_999_999_999_999_999_999},
            {"c", target}
          ] do
        Repo.update_all(from(c in Change, where: c.id == ^stored(ctx, id).id), set: [rank: rank])
      end

      assert ids(ctx, "?sort=rank") == ~w(p x y c)
      assert ctx |> edit("c", %{"rank" => %{"after" => "x"}}) |> json_response(200)
      assert ids(ctx, "?sort=rank") == ~w(p x c y)
      assert stored(ctx, "c").rank == target
    end

    test "many placements at one spot keep the order whole", ctx do
      for id <- ~w(a b x y), do: create(ctx, id)
      ctx |> edit("x", %{"rank" => %{"before" => "b"}}) |> json_response(200)
      ctx |> edit("y", %{"rank" => %{"before" => "b"}}) |> json_response(200)
      assert ids(ctx, "?sort=rank") == ~w(a x y b)

      # Each placement halves the room before b until the order renumbers.
      for i <- 1..80 do
        moved = if rem(i, 2) == 1, do: "x", else: "y"
        assert ctx |> edit(moved, %{"rank" => %{"before" => "b"}}) |> json_response(200)
        expected = if moved == "x", do: ~w(a y x b), else: ~w(a x y b)
        assert ids(ctx, "?sort=rank") == expected
      end

      ranks = Repo.all(from c in Change, where: c.project_id == ^ctx.project.id, select: c.rank)
      assert length(Enum.uniq(ranks)) == 4
    end

    test "scenario 6: set a change's tags by name", ctx do
      create(ctx, "add-login")
      tag!(ctx, "api", "green")
      tag!(ctx, "ui", "blue")
      at = stored(ctx, "add-login").updated_at

      tagged = ctx |> edit("add-login", %{"tags" => ["UI", "API", "api"]}) |> json_response(200)

      assert tagged["data"]["tags"] == [
               %{"name" => "api", "color" => "green"},
               %{"name" => "ui", "color" => "blue"}
             ]

      assert read(ctx, "add-login")["data"]["tags"] == tagged["data"]["tags"]
      assert DateTime.after?(stored(ctx, "add-login").updated_at, at)

      refused =
        ctx |> edit("add-login", %{"tags" => ["api", "bakend", "nope"]}) |> json_response(422)

      assert refused["errors"]["error"] == "unknown_tag"
      assert refused["errors"]["names"] == ["bakend", "nope"]
      assert Enum.map(read(ctx, "add-login")["data"]["tags"], & &1["name"]) == ~w(api ui)
      refute "bakend" in (ctx.sk_conn |> get(tpath(ctx)) |> json_response(200))["data"]

      ctx.sk_conn
      |> patch_json(tpath(ctx, "/ui"), %{"name" => "frontend", "color" => "purple"})
      |> json_response(200)

      assert read(ctx, "add-login")["data"]["tags"] == [
               %{"name" => "api", "color" => "green"},
               %{"name" => "frontend", "color" => "purple"}
             ]

      ctx |> edit("add-login", %{"tags" => ["api"]}) |> json_response(200)
      assert Enum.map(read(ctx, "add-login")["data"]["tags"], & &1["name"]) == ~w(api)

      names = for i <- 1..21, do: "t#{String.pad_leading("#{i}", 2, "0")}"
      for name <- names, do: tag!(ctx, name)

      assert %{"errors" => %{"tags" => _}} =
               ctx |> edit("add-login", %{"tags" => names}) |> json_response(422)

      assert ctx |> edit("add-login", %{"tags" => Enum.take(names, 20)}) |> json_response(200)
      ctx |> edit("add-login", %{"tags" => ["api"]}) |> json_response(200)

      assert ctx.sk_conn |> delete(tpath(ctx, "/api")) |> response(204)
      assert read(ctx, "add-login")["data"]["tags"] == []

      # Errors are decided assignee first, then tags, then the neighbour.
      assert %{"errors" => %{"error" => "unknown_assignee"}} =
               ctx
               |> edit("add-login", %{
                 "assignee" => "nobody@example.com",
                 "tags" => ["gone"],
                 "rank" => %{"before" => "no-such"}
               })
               |> json_response(422)

      assert %{"errors" => %{"error" => "unknown_tag"}} =
               ctx
               |> edit("add-login", %{"tags" => ["gone"], "rank" => %{"before" => "no-such"}})
               |> json_response(422)
    end

    test "a refused PATCH changes none of the fields it sent", ctx do
      create(ctx, "keep")

      assert ctx
             |> edit("keep", %{"title" => "New", "rank" => %{"before" => "no-such"}})
             |> json_response(422)

      assert read(ctx, "keep")["data"]["title"] == "keep"
    end
  end

  describe "list" do
    setup ctx do
      tag!(ctx, "frontend", "purple")
      tag!(ctx, "t01")
      for id <- ~w(f-1 f-2 f-3), do: create(ctx, id)

      ctx
      |> edit("f-1", %{
        "assignee" => ctx.user.email,
        "priority" => "high",
        "tags" => ["frontend", "t01"]
      })
      |> json_response(200)

      ctx
      |> edit("f-2", %{
        "assignee" => ctx.owner.user.email,
        "priority" => "high",
        "tags" => ["frontend"]
      })
      |> json_response(200)

      ctx |> edit("f-3", %{"priority" => "low"}) |> json_response(200)
      :ok
    end

    test "scenario 8: the list filters and sorts by the work fields", ctx do
      create(ctx, "other")

      listed = ctx.sk_conn |> get(cpath(ctx)) |> json_response(200)
      assert_schema(listed, "StoredChangeListResponse", ApiSpec.spec())

      f1 = Enum.find(listed["data"], &(&1["change_id"] == "f-1"))

      assert %{
               "priority" => "high",
               "tags" => [%{"name" => "frontend", "color" => "purple"}, %{"name" => "t01"}],
               "assignee" => %{"email" => _}
             } = f1

      assert f1["updated_at"]

      assert ids(ctx, "?assignee=#{ctx.user.email}") == ~w(f-1)
      assert ids(ctx, "?assignee=#{String.upcase(ctx.user.email)}") == ~w(f-1)
      assert Enum.sort(ids(ctx, "?assignee=none")) == ~w(f-3 other)
      assert ids(ctx, "?tag=frontend,T01") == ~w(f-1)
      assert Enum.sort(ids(ctx, "?tag=frontend")) == ~w(f-1 f-2)
      assert Enum.sort(ids(ctx, "?priority=high,low")) == ~w(f-1 f-2 f-3)
      assert ids(ctx, "?priority=high&assignee=#{ctx.owner.user.email}") == ~w(f-2)
      assert ids(ctx, "?priority=high&state=backlog&tag=t01") == ~w(f-1)

      ctx |> edit("f-3", %{"title" => "Renamed"}) |> json_response(200)
      assert hd(ids(ctx, "")) == "f-3"
      assert hd(ids(ctx, "?sort=updated")) == "f-3"

      page = ctx.sk_conn |> get(cpath(ctx, "?sort=rank&limit=2")) |> json_response(200)
      assert Enum.map(page["data"], & &1["change_id"]) == ~w(f-1 f-2)
      cursor = page["next_cursor"]

      assert %{"errors" => %{"cursor" => _}} =
               ctx.sk_conn
               |> get(cpath(ctx, "?sort=priority&cursor=#{cursor}"))
               |> json_response(422)

      assert %{"errors" => %{"cursor" => _}} =
               ctx.sk_conn |> get(cpath(ctx, "?cursor=#{cursor}")) |> json_response(422)

      assert ids(ctx, "?sort=rank&limit=2&cursor=#{cursor}") == ~w(f-3 other)

      for query <- [
            "?assignee=nobody@example.com",
            "?tag=no-such",
            "?tag=frontend,no-such",
            "?priority=critical",
            "?priority=high,",
            "?sort=title",
            "?cursor=bm9wZQ"
          ] do
        assert ctx.sk_conn |> get(cpath(ctx, query)) |> json_response(422), query
      end
    end

    test "every sort pages through each change once", ctx do
      for i <- 1..7, do: create(ctx, "extra-#{i}")
      ctx |> edit("extra-3", %{"priority" => "urgent"}) |> json_response(200)
      ctx |> edit("extra-5", %{"rank" => %{"before" => "f-1"}}) |> json_response(200)

      for sort <- ~w(updated rank priority) do
        all = ids(ctx, "?sort=#{sort}&limit=200")
        assert pages(ctx, sort, nil, []) == all
        assert length(all) == 10
      end

      assert hd(ids(ctx, "?sort=rank")) == "extra-5"
      assert hd(ids(ctx, "?sort=priority")) == "extra-3"
    end

    test "a rank cursor continues after its change across renumberings", ctx do
      for i <- 1..6, do: create(ctx, "extra-#{i}")
      page = ctx.sk_conn |> get(cpath(ctx, "?sort=rank&limit=2")) |> json_response(200)
      assert Enum.map(page["data"], & &1["change_id"]) == ~w(f-1 f-2)

      # Halving the room before f-2 until the order renumbers, twice.
      for i <- 1..100 do
        moved = if rem(i, 2) == 1, do: "extra-5", else: "extra-6"
        ctx |> edit(moved, %{"rank" => %{"before" => "f-2"}}) |> json_response(200)
      end

      renumbers =
        Repo.aggregate(
          from(r in "stored_change_rank_renumbers",
            where: r.project_id == type(^ctx.project.id, :binary_id)
          ),
          :count
        )

      assert renumbers >= 2

      all = ids(ctx, "?sort=rank&limit=200")
      assert Enum.take(all, 4) -- ~w(extra-5 extra-6) == ~w(f-1 f-2)
      after_f2 = Enum.drop_while(all, &(&1 != "f-2")) |> tl()

      assert ids(ctx, "?sort=rank&limit=200&cursor=#{page["next_cursor"]}") == after_f2
    end

    test "rank cursors around a local renumbering continue after their change", ctx do
      for i <- 1..37, do: create(ctx, "e-#{String.pad_leading("#{i}", 2, "0")}")
      order = ids(ctx, "?sort=rank&limit=200")
      assert length(order) == 40
      rank = fn i -> stored(ctx, Enum.at(order, i)).rank end
      set_rank = fn i, r -> Repo.update_all(by_id(ctx, Enum.at(order, i)), set: [rank: r]) end
      cursor = fn limit -> rank_page(ctx, limit)["next_cursor"] end

      # Placing the last change after #20 renumbers the run #5..#36 (16 at
      # or below the spot and 16 above it) between #4 and #37.
      {lo, hi, held} = {rank.(4), rank.(37), rank.(38)}
      set_rank.(21, rank.(20) + 1)

      below = cursor.(3)
      among = cursor.(11)
      above = cursor.(38)

      # #38 briefly sits inside the window before the run's first change.
      set_rank.(38, lo + 1)
      assert Enum.at(rank_page(ctx, 6)["data"], 5)["change_id"] == Enum.at(order, 38)
      before_run = cursor.(6)
      set_rank.(38, held)

      ctx
      |> edit(Enum.at(order, 39), %{"rank" => %{"after" => Enum.at(order, 20)}})
      |> json_response(200)

      assert [{^lo, ^hi}] = Repo.all(select(renumbers(ctx), [r], {r.lo, r.hi}))

      all = ids(ctx, "?sort=rank&limit=200")
      after_change = fn i -> all |> Enum.drop_while(&(&1 != Enum.at(order, i))) |> tl() end

      for {cursor, place} <- [{below, 2}, {before_run, 4}, {among, 10}, {above, 37}] do
        assert ids(ctx, "?sort=rank&limit=200&cursor=#{cursor}") == after_change.(place)
      end
    end

    test "a rank cursor's page reads its mapping and its rows in one snapshot", ctx do
      for i <- 1..6, do: create(ctx, "extra-#{i}")
      cursor = rank_page(ctx, 2)["next_cursor"]
      before = ids(ctx, "?sort=rank&limit=200")
      assert Enum.take(before, 2) == ~w(f-1 f-2)

      # f-3 directly after f-2, so placing extra-1 after f-2 renumbers.
      Repo.update_all(by_id(ctx, "f-3"), set: [rank: stored(ctx, "f-2").rank + 1])

      # The placement commits right after the list's first statement that
      # reads the renumberings, between it and any later statement.
      place = fn ->
        {:ok, _change} =
          StoredChanges.update(ctx.project, ctx.sk_key, "extra-1", %{
            "rank" => %{"after" => "f-2"}
          })
      end

      page = after_renumbers_read(fn -> rank_page(ctx, 2, cursor) end, place)
      assert Repo.aggregate(renumbers(ctx), :count) == 1

      # The page is the order before the placement; its cursor, read before
      # the renumbering, continues after extra-1's place then.
      assert Enum.map(page["data"], & &1["change_id"]) == ~w(f-3 extra-1)

      assert ids(ctx, "?sort=rank") ==
               ~w(f-1 f-2 extra-1 f-3 extra-2 extra-3 extra-4 extra-5 extra-6)

      assert ids(ctx, "?sort=rank&limit=200&cursor=#{page["next_cursor"]}") ==
               ~w(extra-2 extra-3 extra-4 extra-5 extra-6)
    end

    test "a rank cursor maps across many renumberings reading each one once", ctx do
      cursor = rank_page(ctx, 1)["next_cursor"]
      k = 300
      now = DateTime.utc_now()

      # Renumberings of runs far below every rank, which move no cursor.
      Repo.insert_all(
        "stored_change_rank_renumbers",
        for _ <- 1..k do
          %{
            project_id: Ecto.UUID.dump!(ctx.project.id),
            lo: -10,
            hi: -1,
            old_ranks: [-9],
            new_ranks: [-8],
            inserted_at: now
          }
        end
      )

      {page, {sql, params}} =
        after_query("stored_change_rank_through_renumbers", fn ->
          rank_page(ctx, 5, cursor)
        end)

      assert Enum.map(page["data"], & &1["change_id"]) == ~w(f-2 f-3)

      [[[%{"Plan" => plan}]]] =
        Repo.query!("EXPLAIN (ANALYZE, FORMAT JSON) " <> sql, params).rows

      # Rows read from the log, over every loop: linear in k, where a walk
      # that rescans the log on each step reads about k * k / 2.
      read =
        plan
        |> plan_nodes()
        |> Enum.filter(&(&1["Relation Name"] == "stored_change_rank_renumbers"))

      assert read != []
      assert Enum.sum(Enum.map(read, &(&1["Actual Rows"] * &1["Actual Loops"]))) <= 2 * k + 10
    end

    test "a rank cursor applies renumberings in id order, not storage order", ctx do
      cursor = rank_page(ctx, 1)["next_cursor"]
      [r1, r2, _r3] = Enum.map(~w(f-1 f-2 f-3), &stored(ctx, &1).rank)

      %{rows: [[first], [second]]} =
        Repo.query!(
          "SELECT nextval('stored_change_rank_renumbers_id_seq') FROM generate_series(1, 2)"
        )

      # In id order, `first` moves f-1's rank r1 to r2 and `second` then
      # leaves r2 alone. The other way round, `second` moves r1 to r1 - 1,
      # outside `first`'s window.
      log = fn id, lo, hi, old_ranks, new_ranks ->
        Repo.insert_all("stored_change_rank_renumbers", [
          %{
            id: id,
            project_id: Ecto.UUID.dump!(ctx.project.id),
            lo: lo,
            hi: hi,
            old_ranks: old_ranks,
            new_ranks: new_ranks,
            inserted_at: DateTime.utc_now()
          }
        ])
      end

      log.(second, r1 - 1, r2, [r1 + 1], [r1 + 1])
      log.(first, r1 - 1, r2 + 1, [r1], [r2])

      # A sequential scan reads the log in storage order: `second` first.
      Repo.query!("SET LOCAL enable_indexscan = off")
      Repo.query!("SET LOCAL enable_bitmapscan = off")

      assert ids(ctx, "?sort=rank&limit=5&cursor=#{cursor}") == ~w(f-3)
    end

    test "a rank cursor whose change moved still answers the next page", ctx do
      page = ctx.sk_conn |> get(cpath(ctx, "?sort=rank&limit=1")) |> json_response(200)
      assert Enum.map(page["data"], & &1["change_id"]) == ~w(f-1)
      ctx |> edit("f-1", %{"rank" => %{"after" => "f-3"}}) |> json_response(200)
      assert ids(ctx, "?sort=rank&limit=5&cursor=#{page["next_cursor"]}") == ~w(f-2 f-3 f-1)
    end

    test "a rank cursor read a year ago still answers the next page", ctx do
      cursor = rank_page(ctx, 1)["next_cursor"]
      secret = Application.fetch_env!(:good_flows, GoodFlowsWeb.Endpoint)[:secret_key_base]
      salt = "stored change list cursor"
      {:ok, position} = Plug.Crypto.decrypt(secret, salt, cursor, max_age: :infinity)
      year_ago = System.os_time(:second) - 366 * 86_400
      old = Plug.Crypto.encrypt(secret, salt, position, signed_at: year_ago)

      assert ids(ctx, "?sort=rank&limit=5&cursor=#{old}") == ~w(f-2 f-3)
    end

    test "every cursor is opaque", ctx do
      for sort <- ~w(updated rank priority) do
        page = ctx.sk_conn |> get(cpath(ctx, "?sort=#{sort}&limit=1")) |> json_response(200)
        cursor = page["next_cursor"]
        refute cursor =~ "f-1"

        for part <- String.split(cursor, "."),
            {:ok, decoded} <- [Base.url_decode64(part, padding: false)] do
          refute decoded =~ "f-1"
          refute decoded =~ "#{stored(ctx, "f-1").rank}"
          refute decoded =~ "#{:binary.encode_unsigned(stored(ctx, "f-1").rank)}"
        end
      end
    end

    test "scenario 11: public keys read but never write fields", ctx do
      assert ctx |> edit("f-1", %{"priority" => "low"}, ctx.pk_conn) |> json_response(403)
      # 403 before 404 and before the body.
      assert ctx |> edit("no-such", %{"color" => "x"}, ctx.pk_conn) |> json_response(403)
      assert read(ctx, "f-1")["data"]["priority"] == "high"

      public = ctx.pk_conn |> get(cpath(ctx, "?tag=frontend")) |> json_response(200)
      private = ctx.sk_conn |> get(cpath(ctx, "?tag=frontend")) |> json_response(200)

      assert Enum.map(public["data"], & &1["change_id"]) ==
               Enum.map(private["data"], & &1["change_id"])

      assert Enum.all?(public["data"], &(&1["assignee"]["email"] == nil))
      assert Enum.all?(public["data"], &(&1["assignee"]["user_id"] != nil))

      refused =
        ctx.pk_conn |> get(cpath(ctx, "?assignee=#{ctx.user.email}")) |> json_response(403)

      assert refused["errors"]["detail"]

      # 403 before any 422, member or not.
      assert ctx.pk_conn |> get(cpath(ctx, "?assignee=nobody@example.com")) |> json_response(403)

      assert ctx.pk_conn
             |> get(cpath(ctx, "?assignee=nobody@example.com&sort=bogus"))
             |> json_response(403)

      assert ids(ctx, "?assignee=none", ctx.pk_conn) == ~w(f-3)
    end
  end

  test "a member's API key edits fields without the approver policy", ctx do
    create(ctx, "by-member")

    assert %{"data" => %{"priority" => "urgent"}} =
             ctx
             |> edit("by-member", %{"priority" => "urgent"}, ctx.member_sk_conn)
             |> json_response(200)

    assert ctx |> edit("by-member", %{"priority" => "low"}, ctx.other_conn) |> json_response(404)
  end

  test "scenario 12: OpenAPI describes the field edit, its errors and the list's parameters",
       ctx do
    doc = ctx.sk_conn |> get("/api/v1/openapi") |> json_response(200)
    base = "/api/v1/projects/{project}/changes"
    patch = doc["paths"][base <> "/{change_id}"]["patch"]

    assert Enum.sort(Map.keys(patch["responses"])) ==
             ~w(200 400 401 403 404 406 408 409 413 415 422)

    assert patch["requestBody"]["content"]["application/json"]["schema"]["$ref"] =~
             "StoredChangeUpdateRequest"

    schemas = doc["components"]["schemas"]

    assert schemas["StoredChangeUpdateErrorResponse"]["properties"]["errors"]["properties"][
             "error"
           ]["enum"] == ~w(unknown_assignee unknown_tag unknown_neighbor)

    assert Enum.sort(Map.keys(schemas["StoredChangeUpdateRequest"]["properties"])) ==
             ~w(assignee description priority rank tags title)

    assert schemas["StoredChangePriority"]["enum"] == ~w(none low medium high urgent)

    params = Enum.map(doc["paths"][base]["get"]["parameters"], & &1["name"])
    for name <- ~w(assignee tag priority sort), do: assert(name in params)

    for schema <- ~w(StoredChangeResponse StoredChangeListResponse) do
      properties =
        case schemas[schema]["properties"]["data"] do
          %{"items" => items} -> items["properties"]
          data -> data["properties"]
        end

      for field <- ~w(assignee priority tags updated_at),
          do: assert(Map.has_key?(properties, field), "#{schema} #{field}")

      refute Map.has_key?(properties, "rank")
    end
  end

  defp rank_page(ctx, limit, cursor \\ nil) do
    query = "?sort=rank&limit=#{limit}" <> if(cursor, do: "&cursor=#{cursor}", else: "")
    ctx.sk_conn |> get(cpath(ctx, query)) |> json_response(200)
  end

  defp by_id(ctx, id), do: from(c in Change, where: c.id == ^stored(ctx, id).id)

  defp renumbers(ctx),
    do:
      from(r in "stored_change_rank_renumbers",
        where: r.project_id == type(^ctx.project.id, :binary_id)
      )

  def renumbers_read(_event, _measurements, metadata, {test, id}) do
    if self() == test and metadata.query =~ "stored_change_rank_renumbers" and
         Process.get(id) == nil do
      Process.put(id, :fired)
      Process.get({id, :then}).()
    end
  end

  # Runs `fun`, and `then` right after the first statement `fun` runs in
  # this process that reads stored_change_rank_renumbers.
  defp after_renumbers_read(fun, then) do
    id = {__MODULE__, make_ref()}
    Process.put({id, :then}, then)

    :telemetry.attach(
      id,
      [:good_flows, :repo, :query],
      &__MODULE__.renumbers_read/4,
      {self(), id}
    )

    try do
      result = fun.()
      assert Process.get(id) == :fired
      result
    after
      :telemetry.detach(id)
    end
  end

  def query_seen(_event, _measurements, metadata, {test, id, text}) do
    if self() == test and metadata.query =~ text and Process.get(id) == nil,
      do: Process.put(id, {metadata.query, metadata.params})
  end

  # Runs `fun`, and returns its result with the SQL and params of the first
  # statement it runs in this process whose SQL contains `text`.
  defp after_query(text, fun) do
    id = {__MODULE__, make_ref()}

    :telemetry.attach(
      id,
      [:good_flows, :repo, :query],
      &__MODULE__.query_seen/4,
      {self(), id, text}
    )

    try do
      result = fun.()
      {result, Process.get(id)}
    after
      :telemetry.detach(id)
    end
  end

  defp plan_nodes(plan), do: [plan | Enum.flat_map(plan["Plans"] || [], &plan_nodes/1)]

  defp pages(_ctx, _sort, :done, acc), do: acc

  defp pages(ctx, sort, cursor, acc) do
    query = "?sort=#{sort}&limit=3" <> if(cursor, do: "&cursor=#{cursor}", else: "")
    page = ctx.sk_conn |> get(cpath(ctx, query)) |> json_response(200)
    acc = acc ++ Enum.map(page["data"], & &1["change_id"])
    pages(ctx, sort, page["next_cursor"] || :done, acc)
  end
end
