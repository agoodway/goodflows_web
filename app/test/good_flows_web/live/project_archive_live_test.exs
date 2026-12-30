defmodule GoodFlowsWeb.ProjectArchiveLiveTest do
  # Archiving in the dashboard: the Archived view, Archive in Project
  # settings, read-only pages of an archived project, and the archive offer
  # of a refused delete.
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeTags
  alias GoodFlows.Projects
  alias GoodFlows.Repo
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.Change

  setup :api_setup
  setup :register_and_log_in_user

  setup %{account: account, user: user} do
    membership = account_user_fixture(account, user, :admin)
    alpha = project_fixture(account, %{slug: "alpha"})
    beta = project_fixture(account, %{slug: "beta"})
    %{membership: membership, alpha: alpha, beta: beta}
  end

  defp projects_path(ctx, query \\ ""),
    do: "/dashboard/accounts/#{ctx.account.slug}/projects" <> query

  defp project_path(ctx, slug, suffix \\ ""), do: projects_path(ctx, "/#{slug}#{suffix}")

  defp archive!(ctx, project) do
    {:ok, project} = Projects.archive_project(ctx.account, project)
    project
  end

  defp archived_at(project), do: Repo.get!(GoodFlows.Projects.Project, project.id).archived_at

  defp member_conn(ctx) do
    member = user_fixture()
    account_user_fixture(ctx.account, member, :member)
    build_conn() |> log_in_user(member)
  end

  describe "the Archived view" do
    test "the Projects page leaves archived projects out; the Archived view lists them", ctx do
      archive!(ctx, ctx.beta)
      {:ok, view, _html} = live(ctx.conn, projects_path(ctx))

      assert has_element?(view, "#projects-#{ctx.alpha.id}")
      refute has_element?(view, "#projects-#{ctx.beta.id}")

      view |> element("#projects-view-archived") |> render_click()
      assert_patch(view, projects_path(ctx, "?view=archived"))

      assert has_element?(view, "#archived-projects-#{ctx.beta.id}")
      refute has_element?(view, "#archived-projects-#{ctx.alpha.id}")

      assert has_element?(
               view,
               ~s(#archived-projects-#{ctx.beta.id} a[href="#{project_path(ctx, "beta")}"])
             )

      assert has_element?(view, "#unarchive-#{ctx.beta.id}")
      assert has_element?(view, "#delete-archived-#{ctx.beta.id}")
    end

    test "plain members see the Archived view without Unarchive or Delete", ctx do
      archive!(ctx, ctx.beta)
      {:ok, view, _html} = live(member_conn(ctx), projects_path(ctx, "?view=archived"))

      assert has_element?(view, "#archived-projects-#{ctx.beta.id}")
      refute has_element?(view, "#unarchive-#{ctx.beta.id}")
      refute has_element?(view, "#delete-archived-#{ctx.beta.id}")

      render_click(view, "unarchive_project", %{"slug" => "beta"})
      assert archived_at(ctx.beta)
    end

    test "Unarchive brings the project back to the Projects page and the switcher", ctx do
      archive!(ctx, ctx.alpha)
      {:ok, view, _html} = live(ctx.conn, projects_path(ctx, "?view=archived"))

      view |> element("#unarchive-#{ctx.alpha.id}") |> render_click()

      assert archived_at(ctx.alpha) == nil
      refute has_element?(view, "#archived-projects-#{ctx.alpha.id}")

      {:ok, view, _html} = live(ctx.conn, projects_path(ctx))
      assert has_element?(view, "#projects-#{ctx.alpha.id}")

      {:ok, overview, _html} = live(ctx.conn, project_path(ctx, "beta"))
      assert has_element?(overview, ~s(a[href="#{project_path(ctx, "alpha")}"]))
    end

    test "a Projects page row offers Edit and Delete and no Archive", ctx do
      {:ok, view, _html} = live(ctx.conn, projects_path(ctx))

      assert has_element?(view, "#edit-#{ctx.alpha.id}")
      assert has_element?(view, "#delete-#{ctx.alpha.id}")
      refute has_element?(view, "#projects-#{ctx.alpha.id} button", "Archive")
    end

    test "an owner deletes an empty archived project; a blocked one stays", ctx do
      archive!(ctx, ctx.beta)
      old = project_fixture(ctx.account, %{slug: "old-app"})
      recipe_fixture(old)
      archive!(ctx, old)
      {:ok, view, _html} = live(ctx.conn, projects_path(ctx, "?view=archived"))

      view |> element("#delete-archived-#{ctx.beta.id}") |> render_click()
      view |> element("#delete-confirm-modal-confirm") |> render_click()

      refute has_element?(view, "#archived-projects-#{ctx.beta.id}")
      assert {:error, :not_found} = Projects.get_project(ctx.account, "beta")

      view |> element("#delete-archived-#{old.id}") |> render_click()
      view |> element("#delete-confirm-modal-confirm") |> render_click()

      assert render(view) =~ "still has recipes"
      assert has_element?(view, "#archived-projects-#{old.id}")
      refute has_element?(view, "#archive-offer-modal")
    end
  end

  describe "Projects page writes after an archive" do
    test "an Edit submitted after the archive is refused and changes nothing", ctx do
      {:ok, view, _html} = live(ctx.conn, projects_path(ctx))
      view |> element("#edit-#{ctx.alpha.id}") |> render_click()
      archive!(ctx, ctx.alpha)

      html =
        view
        |> form("#edit-project-form", project: %{default_branch: "trunk"})
        |> render_submit()

      assert html =~ "alpha is archived"
      refute has_element?(view, "#edit-project-modal")
      assert Repo.get!(GoodFlows.Projects.Project, ctx.alpha.id).default_branch == "main"
    end

    test "unarchiving a project that is gone names it and says to reload", ctx do
      archive!(ctx, ctx.beta)
      {:ok, view, _html} = live(ctx.conn, projects_path(ctx, "?view=archived"))
      :ok = Projects.delete_project(ctx.account, ctx.beta)

      html = view |> element("#unarchive-#{ctx.beta.id}") |> render_click()

      assert html =~ "Project “beta” was not found"
      assert html =~ "Reload the Projects page"
      refute has_element?(view, "#archived-projects-#{ctx.beta.id}")
    end
  end

  describe "the project switcher" do
    test "leaves archived projects out", ctx do
      archive!(ctx, ctx.beta)
      {:ok, view, _html} = live(ctx.conn, project_path(ctx, "alpha"))

      assert has_element?(view, ~s(a[href="#{project_path(ctx, "alpha")}"]))
      refute has_element?(view, ~s(a[href="#{project_path(ctx, "beta")}"]))
    end
  end

  describe "Archive in Project settings" do
    test "an owner archives behind a confirmation that says what archiving does", ctx do
      {:ok, view, _html} = live(ctx.conn, project_path(ctx, "alpha", "/settings"))

      view |> element("#archive-project-btn") |> render_click()
      dialog = view |> element("#archive-confirm-modal") |> render()
      assert dialog =~ "alpha"
      assert dialog =~ "project lists"
      assert dialog =~ "public pages"
      assert dialog =~ "refuse"
      assert dialog =~ "unarchive"
      assert archived_at(ctx.alpha) == nil

      view |> element("#archive-confirm-modal-confirm") |> render_click()
      assert archived_at(ctx.alpha)

      {:ok, list, _html} = live(ctx.conn, projects_path(ctx))
      refute has_element?(list, "#projects-#{ctx.alpha.id}")
    end

    test "plain members see no Archive button and cannot archive", ctx do
      {:ok, view, _html} = live(member_conn(ctx), project_path(ctx, "alpha", "/settings"))

      refute has_element?(view, "#archive-project-btn")
      render_click(view, "archive_project", %{})
      assert archived_at(ctx.alpha) == nil
    end

    test "an archived project shows no Archive button", ctx do
      archive!(ctx, ctx.alpha)
      {:ok, view, _html} = live(ctx.conn, project_path(ctx, "alpha", "/settings"))
      refute has_element?(view, "#archive-project-btn")
    end
  end

  describe "pages of an archived project" do
    test "every project page loads with the banner", ctx do
      archive!(ctx, ctx.alpha)

      for suffix <- [
            "",
            "/settings",
            "/runs",
            "/change-requests",
            "/changes",
            "/tags",
            "/review-policy",
            "/releases"
          ] do
        {:ok, view, _html} = live(ctx.conn, project_path(ctx, "alpha", suffix))
        assert has_element?(view, "#project-archived-banner", "archived"), suffix
      end

      {:ok, view, _html} = live(ctx.conn, project_path(ctx, "beta"))
      refute has_element?(view, "#project-archived-banner")
    end

    test "write controls are hidden", ctx do
      ctx.sk_conn
      |> post_json("/api/v1/projects/alpha/tags", %{"name" => "bug"})
      |> json_response(201)

      %{"number" => number} = create_cr(ctx.sk_conn, "alpha")
      facts!(ctx.sk_conn, "alpha", number, sha(1))
      claims!(ctx.sk_conn, "alpha", number, sha(1), %{"cr" => number, "door" => "one_way"})
      archive!(ctx, ctx.alpha)

      {:ok, board, _html} = live(ctx.conn, project_path(ctx, "alpha", "/changes"))
      refute has_element?(board, "#new-change")
      refute has_element?(board, "#changes-empty-new-change")

      {:ok, overview, _html} = live(ctx.conn, project_path(ctx, "alpha"))
      refute has_element?(overview, "[phx-click=new_change]")

      {:ok, tags, _html} = live(ctx.conn, project_path(ctx, "alpha", "/tags"))
      refute has_element?(tags, "#new-tag-form")
      refute has_element?(tags, "[id$=-delete]")
      refute has_element?(tags, "[id$=-save]")

      {:ok, cr, _html} = live(ctx.conn, project_path(ctx, "alpha", "/change-requests/#{number}"))
      assert has_element?(cr, "#review-panel")
      refute has_element?(cr, "[phx-click=approve]")
      refute has_element?(cr, "[phx-click=open_answer]")
      refute has_element?(cr, "[phx-click=open_bulk]")

      {:ok, settings, _html} = live(ctx.conn, project_path(ctx, "alpha", "/settings"))
      refute has_element?(settings, "#project-settings-form button[type=submit]")
    end

    test "the overview links the public page while active, not while archived, and again after",
         ctx do
      public = project_fixture(ctx.account, %{slug: "shown", visibility: "public"})
      public_link = ~s(a[href="/p/#{ctx.account.slug}/shown"])
      header_link = ~s(a#public-project-link[href="/p/#{ctx.account.slug}/shown"])

      {:ok, view, _html} = live(ctx.conn, project_path(ctx, "shown"))
      assert has_element?(view, "span:has(> #project-slug)", "Public")
      assert has_element?(view, header_link)

      archived = archive!(ctx, public)
      {:ok, view, html} = live(ctx.conn, project_path(ctx, "shown"))
      assert has_element?(view, "#project-archived-banner")
      refute has_element?(view, "#public-project-link")
      refute has_element?(view, public_link)
      refute html =~ "/p/#{ctx.account.slug}/shown"

      {:ok, _} = Projects.unarchive_project(ctx.account, archived)
      {:ok, view, _html} = live(ctx.conn, project_path(ctx, "shown"))
      refute has_element?(view, "#project-archived-banner")
      assert has_element?(view, header_link)
    end

    test "a write from a page opened before the archive is refused with a flash", ctx do
      {:ok, view, _html} = live(ctx.conn, project_path(ctx, "alpha", "/changes"))
      assert has_element?(view, "#new-change")
      view |> element("#new-change") |> render_click()

      ctx.sk_conn |> post_json("/api/v1/projects/alpha/archive", %{}) |> json_response(200)

      html =
        view
        |> form("#new-change-form", change: %{id: "late-one", title: "Late"})
        |> render_submit()

      assert html =~ "alpha is archived"
      assert {:error, :not_found} = StoredChanges.get(ctx.alpha, "late-one")
    end

    test "a settings save from a page opened before the archive changes nothing", ctx do
      {:ok, view, _html} = live(ctx.conn, project_path(ctx, "alpha", "/settings"))
      archive!(ctx, ctx.alpha)

      html =
        view
        |> form("#project-settings-form", project: %{default_branch: "trunk"})
        |> render_submit()

      assert html =~ "alpha is archived"
      assert Repo.get!(GoodFlows.Projects.Project, ctx.alpha.id).default_branch == "main"
    end

    test "an answer from a page opened before the archive changes nothing", ctx do
      %{"number" => number} = create_cr(ctx.sk_conn, "alpha")
      facts!(ctx.sk_conn, "alpha", number, sha(1))
      claims!(ctx.sk_conn, "alpha", number, sha(1), %{"cr" => number, "door" => "one_way"})
      door = item!(packet(ctx.sk_conn, "alpha", number), "one_way_door")
      door_id = "item-" <> String.replace(door["id"], ":", "-")

      {:ok, view, _html} =
        live(ctx.conn, project_path(ctx, "alpha", "/change-requests/#{number}"))

      archive!(ctx, ctx.alpha)

      html = view |> element("##{door_id}-approve") |> render_click()
      assert html =~ "alpha is archived"

      {:ok, change_request} = ChangeRequests.get(ctx.alpha, number)
      assert GoodFlows.Review.current_answers(change_request) == %{}
    end
  end

  describe "the Changes pages of an archived project" do
    setup ctx do
      for {id, title} <- [{"first", "First"}, {"second", "Second"}] do
        {:ok, _change} =
          StoredChanges.create(ctx.alpha, ctx.sk_key, %{"id" => id, "title" => title})
      end

      :ok
    end

    defp change_versions(ctx, id) do
      change = Repo.get_by!(Change, project_id: ctx.alpha.id, change_id: id)
      Repo.aggregate(Ecto.assoc(change, :versions), :count)
    end

    defp change_row(ctx, id) do
      Repo.get_by!(Change, project_id: ctx.alpha.id, change_id: id)
      |> Map.take([:state, :rank, :title, :updated_at])
    end

    test "the board shows no drag, move, place or edit control", ctx do
      {:ok, active, _html} = live(ctx.conn, project_path(ctx, "alpha", "/changes"))
      assert has_element?(active, "#board li[draggable=true]")
      assert has_element?(active, "#card-first-menu")

      archive!(ctx, ctx.alpha)
      {:ok, board, _html} = live(ctx.conn, project_path(ctx, "alpha", "/changes"))

      assert has_element?(board, "#board li[data-change-id=first]")
      refute has_element?(board, "#board [draggable=true]")
      refute has_element?(board, "[id^=card-][id$=-menu]")

      for event <- ~w(move place edit) do
        refute has_element?(board, ~s([phx-click*='"event":"#{event}"'])), event
      end
    end

    test "board writes from a page opened before the archive change nothing", ctx do
      {:ok, board, _html} = live(ctx.conn, project_path(ctx, "alpha", "/changes"))
      archive!(ctx, ctx.alpha)
      before = {change_row(ctx, "first"), change_row(ctx, "second")}

      for {event, params} <- [
            {"drop", %{"id" => "first", "to" => "ready_for_agent"}},
            {"drop", %{"id" => "second", "to" => "backlog", "before" => "first"}},
            {"place", %{"id" => "second", "dir" => "up"}},
            {"move", %{"id" => "first", "to" => "ready_for_agent"}}
          ] do
        refute render_click(board, "lv:clear-flash", %{}) =~ "alpha is archived"
        html = board |> element("#board") |> render_hook(event, params)
        assert html =~ "alpha is archived", event
      end

      assert {change_row(ctx, "first"), change_row(ctx, "second")} == before
    end

    test "the change page shows the banner and no write control", ctx do
      archive!(ctx, ctx.alpha)
      {:ok, view, _html} = live(ctx.conn, project_path(ctx, "alpha", "/changes/first"))

      assert has_element?(view, "#project-archived-banner", "archived")
      assert has_element?(view, "#change-id", "first")

      for selector <-
            ~w(#approve #approve-latest #edit-change #move-up #move-down #edit-content #write-change) do
        refute has_element?(view, selector), selector
      end

      for event <- ~w(move place edit edit_content write_change) do
        refute has_element?(view, "[phx-click=#{event}]"), event
      end
    end

    test "change page writes from a page opened before the archive change nothing", ctx do
      {:ok, view, _html} = live(ctx.conn, project_path(ctx, "alpha", "/changes/second"))
      view |> element("#edit-change") |> render_click()
      archive!(ctx, ctx.alpha)
      before = {change_row(ctx, "first"), change_row(ctx, "second")}

      for {event, params} <- [
            {"save_edit", %{"edit" => %{"title" => "Renamed"}}},
            {"new_change", %{}},
            {"create_change", %{"change" => %{"id" => "late-one", "title" => "Late"}}},
            {"move", %{"id" => "second", "to" => "ready_for_agent"}},
            {"place", %{"dir" => "up"}},
            {"edit_content", %{}},
            {"write_change", %{}}
          ] do
        refute render_click(view, "lv:clear-flash", %{}) =~ "alpha is archived"
        assert render_click(view, event, params) =~ "alpha is archived", event
      end

      assert {:error, :not_found} = StoredChanges.get(ctx.alpha, "late-one")
      assert {change_row(ctx, "first"), change_row(ctx, "second")} == before
    end

    test "editor saves from a page opened before the archive store no version", ctx do
      {:ok, view, _html} = live(ctx.conn, project_path(ctx, "alpha", "/changes/first"))
      view |> element("#write-change") |> render_click()
      mine = GoodFlows.StoredChangeFixtures.change_md("first") <> "\nMine.\n"

      view
      |> form("#draft-form", %{"path" => "change.md", "text" => mine})
      |> render_change()

      render_async(view, 5_000)
      archive!(ctx, ctx.alpha)

      for event <- ~w(editor_save save_confirm_ok) do
        refute render_click(view, "lv:clear-flash", %{}) =~ "alpha is archived"
        assert render_click(view, event, %{}) =~ "alpha is archived", event
      end

      render_async(view, 5_000)
      assert change_versions(ctx, "first") == 0
      assert has_element?(view, "#change-editor[data-dirty=true]")
    end

    test "a draft opened before the archive still takes new files, and its save stores nothing",
         ctx do
      {:ok, _change} =
        StoredChanges.create(ctx.alpha, ctx.sk_key, %{
          "id" => "tidy",
          "title" => "Tidy",
          "type" => "chore"
        })

      {:ok, view, _html} = live(ctx.conn, project_path(ctx, "alpha", "/changes/tidy"))
      view |> element("#write-change") |> render_click()
      refute has_element?(view, ~s(#editor-files [data-remove="qa-scenarios.md"]))
      archive!(ctx, ctx.alpha)

      view |> form("#spec-delta-form", %{"spec" => %{"capability" => "auth"}}) |> render_submit()
      view |> element("#add-scenarios") |> render_click()
      render_async(view, 5_000)

      refute has_element?(view, "#flash-error")

      for path <- ~w(specs/auth/spec.md qa-scenarios.md),
          do: assert(has_element?(view, ~s(#editor-files [data-remove="#{path}"])), path)

      assert view |> element("#editor-save") |> render_click() =~ "alpha is archived"
      render_async(view, 5_000)
      assert change_versions(ctx, "tidy") == 0
    end

    test "an upload that finishes after the archive stores nothing and unfreezes the editor",
         ctx do
      {:ok, view, _html} = live(ctx.conn, project_path(ctx, "alpha", "/changes/first"))
      view |> element("#write-change") |> render_click()
      png = "PNG bytes"
      sha = :sha256 |> :crypto.hash(png) |> Base.encode16(case: :lower)

      render_hook(view, "add_artifact", %{
        "path" => "artifacts/login.png",
        "size" => byte_size(png),
        "content_type" => "image/png",
        "sha256" => sha
      })

      render_async(view, 5_000)
      view |> element("#editor-save") |> render_click()
      render_async(view, 5_000)
      render_async(view, 5_000)
      assert_push_event(view, "editor:upload", %{push_id: push_id}, 5_000)
      archive!(ctx, ctx.alpha)

      html = render_hook(view, "uploads_finished", %{"push_id" => push_id, "failed" => []})

      assert html =~ "alpha is archived"
      assert has_element?(view, "#save-error", "alpha is archived")
      refute has_element?(view, "#editor-cancel[disabled]")
      refute has_element?(view, "#editor-saving", "Uploading")
      assert change_versions(ctx, "first") == 0
    end

    test "a page rejoining an archived project shows its draft read-only, with no Save", ctx do
      conn = get(ctx.conn, project_path(ctx, "alpha", "/changes/first"))
      uuid = Repo.get_by!(Change, project_id: ctx.alpha.id, change_id: "first").id
      mine = GoodFlows.StoredChangeFixtures.change_md("first") <> "\nMine.\n"
      archive!(ctx, ctx.alpha)

      {:ok, view, _html} =
        conn
        |> put_connect_params(%{"draft_change_uuid" => uuid})
        |> live()

      render_hook(view, "restore_draft", %{
        "change_uuid" => uuid,
        "base_version" => 0,
        "files" => %{"change.md" => mine},
        "artifacts" => [],
        "selected" => "change.md"
      })

      refute has_element?(view, "#flash-error")
      assert has_element?(view, "#change-editor[data-dirty=true]")
      assert has_element?(view, "#draft-text[readonly]", "Mine.")
      refute has_element?(view, "#editor-save")
      assert has_element?(view, "#spec-delta-add[disabled]")

      render_hook(view, "draft_change", %{"path" => "change.md", "text" => "typed"})
      assert has_element?(view, "#draft-text", "Mine.")
      assert change_versions(ctx, "first") == 0
    end

    test "a tag delete confirmed after the archive changes nothing", ctx do
      {:ok, tag} = ChangeTags.create(ctx.alpha, ctx.sk_key, %{"name" => "bug"})
      {:ok, view, _html} = live(ctx.conn, project_path(ctx, "alpha", "/tags"))
      view |> element("#tag-#{tag.id}-delete") |> render_click()
      archive!(ctx, ctx.alpha)

      html = view |> element("#delete-tag-confirm") |> render_click()

      assert html =~ "alpha is archived"
      assert Repo.get(GoodFlows.ChangeTags.Tag, tag.id)
    end
  end

  describe "a refused delete offers archiving" do
    test "the error names the blocker and offers Archive, which archives", ctx do
      recipe_fixture(ctx.alpha)
      {:ok, view, _html} = live(ctx.conn, projects_path(ctx))

      view |> element("#delete-#{ctx.alpha.id}") |> render_click()
      view |> element("#delete-confirm-modal-confirm") |> render_click()

      offer = view |> element("#archive-offer-modal") |> render()
      assert offer =~ "recipes"
      assert offer =~ "alpha"
      assert offer =~ "Archive"
      assert archived_at(ctx.alpha) == nil

      view |> element("#archive-offer-modal-confirm") |> render_click()
      assert archived_at(ctx.alpha)
      refute has_element?(view, "#projects-#{ctx.alpha.id}")
    end

    test "closing the offer returns focus to the row's Delete button", ctx do
      recipe_fixture(ctx.alpha)
      {:ok, view, _html} = live(ctx.conn, projects_path(ctx))

      view |> element("#delete-#{ctx.alpha.id}") |> render_click()
      view |> element("#delete-confirm-modal-confirm") |> render_click()

      assert has_element?(
               view,
               ~s(#archive-offer-modal[data-return-focus="#delete-#{ctx.alpha.id}"])
             )

      assert has_element?(view, "#delete-#{ctx.alpha.id}")
    end

    test "archiving from the offer after the project was deleted names it", ctx do
      recipe = recipe_fixture(ctx.alpha)
      {:ok, view, _html} = live(ctx.conn, projects_path(ctx))

      view |> element("#delete-#{ctx.alpha.id}") |> render_click()
      view |> element("#delete-confirm-modal-confirm") |> render_click()
      Repo.delete!(recipe)
      :ok = Projects.delete_project(ctx.account, ctx.alpha)

      html = view |> element("#archive-offer-modal-confirm") |> render_click()

      assert html =~ "Project “alpha” was not found"
      assert html =~ "Reload the Projects page"
    end
  end
end
