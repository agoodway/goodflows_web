defmodule GoodFlowsWeb.StoredChangeWorkFieldsLiveTest do
  @moduledoc """
  The work fields on the Changes pages (add-change-work-fields QA 14 and
  15): the list's order by `updated_at`, its tag, assignee and priority
  filters kept in the URL, and the assignee, priority, colored tags and
  updated time on list rows and the detail page.
  """
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query, only: [from: 2]
  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.ChangeTags
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Repo
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.Change

  setup :register_and_log_in_user

  setup %{user: user} do
    account = account_fixture()
    account_user_fixture(account, user, :member)
    owner = account_user_fixture(account, user_fixture(%{email: "pusher@example.com"}), :owner)
    {key, _token} = api_key_fixture(owner, %{type: :private})
    project = project_fixture(account, %{slug: "web"})
    %{account: account, key: key, project: project, email: user.email}
  end

  defp board_path(ctx), do: "/dashboard/accounts/#{ctx.account.slug}/projects/web/changes"

  # The Changes list: the board's path with ?view=list, then `query`'s
  # parameters.
  defp list_path(ctx, query \\ ""),
    do: board_path(ctx) <> "?view=list" <> String.replace_prefix(query, "?", "&")

  defp show_path(ctx, id), do: board_path(ctx) <> "/#{id}"

  defp create!(ctx, id, title \\ nil) do
    {:ok, _change} =
      StoredChanges.create(ctx.project, ctx.key, %{"id" => id, "title" => title || id})

    :ok
  end

  defp push_version!(ctx, id) do
    change_md = "---\nformat: goodflows-change/2\nid: #{id}\nsize: small\ndoor: two_way\n---\n"
    {:ok, %{change: change}} = StoredChanges.get(ctx.project, id)

    {:ok, :created, version, _replaced} =
      StoredChanges.push(ctx.project, ctx.key, id, %{
        "files" => %{"change.md" => change_md},
        "source" => %{"commit" => nil, "branch" => nil, "dirty" => false},
        "base_version" => change.latest_version || 0
      })

    version
  end

  defp tag!(ctx, name, color) do
    {:ok, tag} = ChangeTags.create(ctx.project, ctx.key, %{"name" => name, "color" => color})
    tag
  end

  defp edit!(ctx, id, body) do
    {:ok, change} = StoredChanges.update(ctx.project, ctx.key, id, body)
    change
  end

  # Spreads updated_at so the order by updated_at is certain: the first
  # id is the newest.
  defp age!(ctx, ids) do
    now = DateTime.utc_now()

    ids
    |> Enum.with_index()
    |> Enum.each(fn {id, i} ->
      Repo.update_all(
        from(c in Change, where: c.project_id == ^ctx.project.id and c.change_id == ^id),
        set: [updated_at: DateTime.add(now, -60 * (i + 1), :second)]
      )
    end)
  end

  defp row_ids(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#changes > tr")
    |> LazyHTML.attribute("id")
    |> Enum.map(&String.replace_prefix(&1, "changes-row-", ""))
  end

  # f-1: the signed-in member, high, tags frontend, t01 and <i>x</i>, with a
  # version. f-2: pusher@example.com, medium, frontend. f-3: unassigned,
  # low, no tags. card-a: no version, nothing set.
  defp setup_changes!(ctx) do
    tag!(ctx, "frontend", "purple")
    tag!(ctx, "t01", "gray")
    tag!(ctx, "<i>x</i>", "red")

    for id <- ~w(f-1 f-2 f-3 card-a), do: create!(ctx, id)
    push_version!(ctx, "f-1")

    edit!(ctx, "f-1", %{
      "assignee" => ctx.email,
      "priority" => "high",
      "tags" => ["frontend", "t01", "<i>x</i>"]
    })

    edit!(ctx, "f-2", %{
      "assignee" => "pusher@example.com",
      "priority" => "medium",
      "tags" => ["frontend"]
    })

    edit!(ctx, "f-3", %{"priority" => "low"})
    age!(ctx, ~w(f-1 f-2 f-3 card-a))
    :ok
  end

  describe "list rows (QA 14)" do
    setup ctx, do: setup_changes!(ctx)

    test "show assignee, priority, colored tags as literal text and the updated time", ctx do
      {:ok, view, _html} = live(ctx.conn, list_path(ctx))
      {:ok, %{change: f1}} = StoredChanges.get(ctx.project, "f-1")

      assert has_element?(view, "#change-assignee-f-1", ctx.email)
      assert has_element?(view, "#change-priority-f-1", "High")

      assert has_element?(
               view,
               ~s(#change-tags-f-1 .change-tag[data-color="purple"]),
               "frontend"
             )

      assert has_element?(view, ~s(#change-tags-f-1 .change-tag[data-color="gray"]), "t01")
      assert has_element?(view, ~s(#change-tags-f-1 .change-tag[data-color="red"]), "<i>x</i>")
      refute has_element?(view, "#change-tags-f-1 i")

      assert has_element?(
               view,
               "#change-updated-f-1",
               Calendar.strftime(f1.updated_at, "%Y-%m-%d %H:%M UTC")
             )

      tag_names =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("#change-tags-f-1 .change-tag")
        |> Enum.map(&(&1 |> LazyHTML.text() |> String.trim()))

      assert tag_names == ["<i>x</i>", "frontend", "t01"]

      assert has_element?(view, "#change-assignee-f-3", "Unassigned")
      assert has_element?(view, "#change-priority-f-3", "Low")
      assert has_element?(view, "#change-tags-f-3", "No tags")
    end

    test "a change with no version shows its work fields and says it has no content", ctx do
      {:ok, view, _html} = live(ctx.conn, list_path(ctx))

      assert has_element?(view, "#change-link-card-a", "card-a")
      assert has_element?(view, "#change-title-card-a", "card-a")
      assert has_element?(view, "#change-state-card-a", "Backlog")
      assert has_element?(view, "#change-assignee-card-a", "Unassigned")
      assert has_element?(view, "#change-priority-card-a", "None")
      assert has_element?(view, "#change-tags-card-a", "No tags")
      assert has_element?(view, "#change-version-card-a", "No content yet")
      assert has_element?(view, "#change-updated-card-a")
    end

    test "the list is ordered by updated_at: a rename lifts a change to the top", ctx do
      {:ok, view, _html} = live(ctx.conn, list_path(ctx))
      assert row_ids(view) == ~w(f-1 f-2 f-3 card-a)

      edit!(ctx, "f-3", %{"title" => "Renamed"})
      {:ok, view, _html} = live(ctx.conn, list_path(ctx))
      assert row_ids(view) == ~w(f-3 f-1 f-2 card-a)
    end
  end

  describe "filters kept in the URL (QA 14)" do
    setup ctx, do: setup_changes!(ctx)

    test "tag filters need every selected tag, matched ignoring case", ctx do
      {:ok, view, _html} = live(ctx.conn, list_path(ctx, "?tag=frontend,T01"))
      assert row_ids(view) == ["f-1"]
      assert has_element?(view, "#filter-chip-tag", "frontend")
      assert has_element?(view, "#filter-chip-tag", "t01")

      {:ok, view, _html} = live(ctx.conn, list_path(ctx, "?tag=frontend"))
      assert row_ids(view) == ~w(f-1 f-2)
    end

    test "priority filters take one or more values", ctx do
      {:ok, view, _html} = live(ctx.conn, list_path(ctx, "?priority=high"))
      assert row_ids(view) == ["f-1"]
      assert has_element?(view, "#filter-chip-priority", "High")

      {:ok, view, _html} = live(ctx.conn, list_path(ctx, "?priority=high,low"))
      assert row_ids(view) == ~w(f-1 f-3)
    end

    test "the assignee filter takes a member's email or none for unassigned", ctx do
      {:ok, view, _html} = live(ctx.conn, list_path(ctx, "?assignee=#{ctx.email}"))
      assert row_ids(view) == ["f-1"]
      assert has_element?(view, "#filter-chip-assignee", ctx.email)

      {:ok, view, _html} = live(ctx.conn, list_path(ctx, "?assignee=none"))
      assert row_ids(view) == ~w(f-3 card-a)
      assert has_element?(view, "#filter-chip-assignee", "Unassigned")
    end

    test "the filters narrow the list together with the state filter", ctx do
      Repo.update_all(
        from(c in Change, where: c.project_id == ^ctx.project.id and c.change_id == "f-2"),
        set: [state: "done"]
      )

      {:ok, view, _html} = live(ctx.conn, list_path(ctx, "?tag=frontend"))
      assert row_ids(view) == ["f-1"]

      {:ok, view, _html} = live(ctx.conn, list_path(ctx, "?state=done&tag=frontend"))
      assert row_ids(view) == ["f-2"]

      {:ok, view, _html} =
        live(ctx.conn, list_path(ctx, "?state=all&tag=frontend&priority=high&assignee=none"))

      assert row_ids(view) == []
      assert has_element?(view, "#changes-filter-empty")
    end

    test "a tag, assignee or priority the project does not have is ignored", ctx do
      {:ok, view, _html} =
        live(
          ctx.conn,
          list_path(ctx, "?tag=no-such&assignee=nobody@example.com&priority=critical")
        )

      assert row_ids(view) == ~w(f-1 f-2 f-3 card-a)

      {:ok, view, _html} = live(ctx.conn, list_path(ctx, "?tag=frontend,no-such"))
      assert row_ids(view) == ~w(f-1 f-2)

      {:ok, view, _html} = live(ctx.conn, list_path(ctx, "?priority=high,critical"))
      assert row_ids(view) == ["f-1"]
    end

    test "choosing filters puts them in the URL; a reload shows the same rows", ctx do
      {:ok, view, _html} = live(ctx.conn, list_path(ctx))

      send(
        view.pid,
        {:livefilter, :updated,
         %{"state" => "open", "tag" => "cs.{frontend}", "priority" => "ov.{high}"}}
      )

      path = list_path(ctx, "?state=open&tag=frontend&priority=high")
      assert_patch(view, path)
      assert row_ids(view) == ["f-1"]

      {:ok, view, _html} = live(ctx.conn, path)
      assert row_ids(view) == ["f-1"]
      assert has_element?(view, "#filter-chip-tag", "frontend")
      assert has_element?(view, "#filter-chip-priority", "High")

      send(view.pid, {:livefilter, :updated, %{"state" => "open", "assignee" => "none"}})
      assert_patch(view, list_path(ctx, "?state=open&assignee=none"))
      assert row_ids(view) == ~w(f-3 card-a)
    end

    test "a refresh keeps the filters", ctx do
      {:ok, view, _html} = live(ctx.conn, list_path(ctx, "?tag=frontend"))
      assert row_ids(view) == ~w(f-1 f-2)

      edit!(ctx, "f-3", %{"tags" => ["frontend"]})
      :erlang.trace(view.pid, true, [:receive])

      Phoenix.PubSub.broadcast(
        GoodFlows.PubSub,
        ProjectEvents.topic(ctx.project.id),
        {:project_event, ctx.project.id}
      )

      assert_receive {:trace, _pid, :receive, :refresh}, 2_000
      assert row_ids(view) == ~w(f-3 f-1 f-2)
      assert has_element?(view, "#filter-chip-tag", "frontend")
    end

    test "a filter tag deleted before the page reads it is ignored", ctx do
      {:ok, view, _html} = live(ctx.conn, list_path(ctx, "?tag=t01"))
      assert row_ids(view) == ["f-1"]

      :ok = ChangeTags.delete(ctx.project, ctx.key, "t01")
      :erlang.trace(view.pid, true, [:receive])

      Phoenix.PubSub.broadcast(
        GoodFlows.PubSub,
        ProjectEvents.topic(ctx.project.id),
        {:project_event, ctx.project.id}
      )

      assert_receive {:trace, _pid, :receive, :refresh}, 2_000
      assert row_ids(view) == ~w(f-1 f-2 f-3 card-a)
    end
  end

  describe "detail page (QA 15)" do
    setup ctx, do: setup_changes!(ctx)

    test "shows the assignee, priority and tags in their colors with literal names", ctx do
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "f-1"))

      assert has_element?(view, "#change-assignee", ctx.email)
      assert has_element?(view, "#change-priority", "High")
      assert has_element?(view, ~s(#change-tags .change-tag[data-color="purple"]), "frontend")
      assert has_element?(view, ~s(#change-tags .change-tag[data-color="red"]), "<i>x</i>")
      refute has_element?(view, "#change-tags i")
    end

    test "a change with no version shows unassigned, priority none and no tags", ctx do
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "card-a"))

      assert has_element?(view, "#change-assignee", "Unassigned")
      assert has_element?(view, "#change-priority", "None")
      assert has_element?(view, "#change-tags", "No tags")
      assert has_element?(view, "#no-content", "no content yet")
    end
  end
end
