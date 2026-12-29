defmodule GoodFlowsWeb.ChangeTagLiveTest do
  @moduledoc """
  The project tags page (add-change-board QA 6): creating, renaming,
  recolouring and deleting tags under the server's tag rules, as the
  signed-in member.
  """
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query, only: [from: 2]
  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.ChangeTags
  alias GoodFlows.Repo
  alias GoodFlows.StoredChanges

  setup :register_and_log_in_user

  setup %{user: user} do
    account = account_fixture()
    member = account_user_fixture(account, user, :member)
    owner = account_user_fixture(account, user_fixture(), :owner)
    {key, _token} = api_key_fixture(owner, %{type: :private})
    project = project_fixture(account, %{slug: "web"})
    %{account: account, member: member, key: key, project: project}
  end

  defp tags_path(ctx), do: "/dashboard/accounts/#{ctx.account.slug}/projects/web/tags"

  defp tag(ctx, name), do: Enum.find(ChangeTags.list(ctx.project), &(&1.name == name))

  test "the board links to the tags page, which lists the tags in their colors", ctx do
    {:ok, _tag} = ChangeTags.create(ctx.project, ctx.key, %{"name" => "ui", "color" => "purple"})
    {:ok, _change} = StoredChanges.create(ctx.project, ctx.key, %{"id" => "a", "title" => "A"})

    {:ok, board, _html} =
      live(ctx.conn, "/dashboard/accounts/#{ctx.account.slug}/projects/web/changes")

    assert has_element?(board, "a#tags-link[href='#{tags_path(ctx)}']")

    {:ok, view, _html} = live(ctx.conn, tags_path(ctx))
    ui = tag(ctx, "ui")
    assert has_element?(view, "#tag-#{ui.id} .change-tag[data-color='purple']", "ui")
  end

  test "create, a refused duplicate, rename and recolour, as the member", ctx do
    {:ok, _tag} = ChangeTags.create(ctx.project, ctx.key, %{"name" => "ord"})
    {:ok, view, _html} = live(ctx.conn, tags_path(ctx))

    view |> form("#new-tag-form", tag: %{name: "<i>x</i>", color: "red"}) |> render_submit()
    x = tag(ctx, "<i>x</i>")
    assert x.color == "red"
    assert has_element?(view, "#tag-#{x.id} .change-tag", "<i>x</i>")
    refute has_element?(view, "#tag-#{x.id} i")

    view |> form("#new-tag-form", tag: %{name: "ORD", color: "gray"}) |> render_submit()
    assert has_element?(view, "#new-tag-form", "tag_exists")
    assert length(ChangeTags.list(ctx.project)) == 2

    ord = tag(ctx, "ord")

    view |> form("#tag-#{ord.id}-form", tag: %{name: "<I>X</I>"}) |> render_submit()
    assert has_element?(view, "#tag-#{ord.id}-name[aria-invalid][value='<I>X</I>']")
    assert has_element?(view, "#tag-#{ord.id}-form .ui-field-error", "tag_exists")
    assert has_element?(view, "#tag-#{ord.id} .change-tag", "ord")

    view
    |> form("#tag-#{ord.id}-form", tag: %{name: "renamed", color: "teal"})
    |> render_submit()

    assert %{name: "renamed", color: "teal"} = Repo.reload(ord)

    [event | _] =
      Repo.all(
        from(e in GoodFlows.ProjectEvents.Event,
          where: e.project_id == ^ctx.project.id and e.type == "tag_updated",
          order_by: [desc: e.id]
        )
      )

    assert {event.actor_membership_id, event.actor_key_id, event.actor_channel} ==
             {ctx.member.id, nil, "dashboard"}
  end

  test "each row's controls are named after their tag", ctx do
    {:ok, _tag} = ChangeTags.create(ctx.project, ctx.key, %{"name" => "ord"})
    {:ok, view, _html} = live(ctx.conn, tags_path(ctx))
    row = "#tag-#{tag(ctx, "ord").id}"

    assert has_element?(view, "#{row}-name[aria-label='Name of ord']")
    assert has_element?(view, "#{row}-color[aria-label='Color of ord']")
    assert has_element?(view, "#{row}-save[aria-label='Save ord']")
    assert has_element?(view, "#{row}-delete[aria-label='Delete ord']")
  end

  test "deleting asks to confirm with the count of changes that carry it", ctx do
    {:ok, _tag} = ChangeTags.create(ctx.project, ctx.key, %{"name" => "ord"})

    for id <- ~w(o-1 o-2) do
      {:ok, _change} = StoredChanges.create(ctx.project, ctx.key, %{"id" => id, "title" => id})
      {:ok, _change} = StoredChanges.update(ctx.project, ctx.key, id, %{"tags" => ["ord"]})
    end

    ord = tag(ctx, "ord")
    {:ok, view, _html} = live(ctx.conn, tags_path(ctx))
    view |> element("#tag-#{ord.id}-delete") |> render_click()
    assert has_element?(view, "#delete-tag", "2 changes carry it")
    assert has_element?(view, "#delete-tag .change-tag", "ord")
    assert tag(ctx, "ord")

    view |> element("#delete-tag-confirm") |> render_click()
    refute tag(ctx, "ord")
    refute has_element?(view, "#tag-#{ord.id}")

    for id <- ~w(o-1 o-2) do
      {:ok, %{change: change}} = StoredChanges.get(ctx.project, id)
      assert change.tags == []
    end
  end

  test "a tag deleted meanwhile is named with the next step, and the list reloads", ctx do
    {:ok, _tag} = ChangeTags.create(ctx.project, ctx.key, %{"name" => "ord"})
    {:ok, _tag} = ChangeTags.create(ctx.project, ctx.key, %{"name" => "ui"})
    ord = tag(ctx, "ord")
    ui = tag(ctx, "ui")
    {:ok, view, _html} = live(ctx.conn, tags_path(ctx))

    view |> element("#tag-#{ord.id}-delete") |> render_click()
    :ok = ChangeTags.delete(ctx.project, ctx.key, "ord")
    view |> element("#delete-tag-confirm") |> render_click()

    assert has_element?(
             view,
             "#flash-error",
             "ord was already deleted. The list below shows the project's current tags."
           )

    refute has_element?(view, "#tag-#{ord.id}")

    :ok = ChangeTags.delete(ctx.project, ctx.key, "ui")
    view |> element("#tag-#{ui.id}-delete") |> render_click()

    assert has_element?(
             view,
             "#flash-error",
             "That tag was deleted meanwhile. The list below shows the project's current " <>
               "tags; pick another or create one."
           )

    refute has_element?(view, "#tag-#{ui.id}")
  end
end
