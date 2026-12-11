defmodule GoodFlowsWeb.ProjectLive.SettingsTest do
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.Accounts
  alias GoodFlows.Projects

  setup :register_and_log_in_user

  setup %{user: user} = ctx do
    account = account_fixture()
    membership = account_user_fixture(account, user, Map.get(ctx, :role, :admin))
    project = project_fixture(account, slug: "priv-app")
    overview = ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}"

    %{
      account: account,
      membership: membership,
      project: project,
      overview: overview,
      path: overview <> "/settings"
    }
  end

  test "a stale private form cannot publish metadata after another admin switches visibility",
       ctx do
    {:ok, view, _} = live(ctx.conn, ctx.path)
    {:ok, _} = Projects.update_project(ctx.account, ctx.project, %{"visibility" => "public"})

    html =
      view
      |> form("#project-settings-form", project: %{visibility: "private", name: "Internal"})
      |> render_submit()

    assert html =~ "Review the current visibility"
    assert has_element?(view, "#project_visibility option[value=public][selected]")

    assert {:ok, %{visibility: :public, name: nil}} =
             Projects.get_project(ctx.account, ctx.project.slug)
  end

  @tag role: :owner
  test "an owner follows Settings, publishes the project, then clears its name and makes it private",
       ctx do
    {_key, token} = api_key_fixture(ctx.membership, %{type: :private})
    api = fn -> api_conn(token) |> get(~p"/api/v1/projects/priv-app") |> json_response(200) end
    url = "#{@endpoint.url()}/p/#{ctx.account.slug}/priv-app"

    {:ok, overview, _html} = live(ctx.conn, ctx.overview)

    {:ok, view, _html} =
      overview
      |> element("#project-settings-link")
      |> render_click()
      |> follow_redirect(ctx.conn, ctx.path)

    refute has_element?(view, "#copy-public-url")
    assert has_element?(view, "#project_visibility option[value=private][selected]")
    assert has_element?(view, "#save-project-settings[type=submit]")

    assert has_element?(
             view,
             ~s(#project_visibility[aria-describedby~="project_visibility-hint"])
           )

    assert has_element?(view, "#project_visibility-hint", "published releases")

    view
    |> form("#project-settings-form",
      project: %{visibility: "public", name: "Private Turned Public"}
    )
    |> render_submit()

    assert has_element?(
             view,
             ~s(#copy-public-url[phx-hook="GoodFlowsWeb.CoreComponents.CopyButton"][data-copy-value="#{url}"])
           )

    {:ok, view, _html} = live(ctx.conn, ctx.path)

    assert has_element?(
             view,
             ~s(#copy-public-url[phx-hook="GoodFlowsWeb.CoreComponents.CopyButton"][data-copy-value="#{url}"])
           )

    assert has_element?(view, "#public-project-url", url)
    assert has_element?(view, "#project_visibility option[value=public][selected]")
    assert has_element?(view, ~s(#project_name[value="Private Turned Public"]))

    assert %{
             "data" => %{
               "visibility" => "public",
               "name" => "Private Turned Public",
               "public_url" => ^url
             }
           } = api.()

    view
    |> form("#project-settings-form", project: %{visibility: "private", name: ""})
    |> render_submit()

    refute has_element?(view, "#copy-public-url")
    refute has_element?(view, "#public-project-url")
    assert %{"data" => %{"visibility" => "private", "name" => nil, "public_url" => nil}} = api.()
  end

  test "an admin can edit the default branch and all metadata, and clear optional fields with whitespace",
       ctx do
    metadata = %{
      name: "CLI",
      description: "Command line tool",
      homepage_url: "https://example.com",
      repository_url: "https://git.example.com/acme/cli",
      install_command: "brew install cli"
    }

    attrs = Map.merge(metadata, %{default_branch: "trunk", visibility: "public"})
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    view |> form("#project-settings-form", project: attrs) |> render_submit()

    assert {:ok, %{default_branch: "trunk", visibility: :public} = saved} =
             Projects.get_project(ctx.account, ctx.project.slug)

    assert Map.take(saved, Map.keys(metadata)) == metadata

    blank = Map.new(metadata, fn {key, _} -> {key, "   "} end)
    view |> form("#project-settings-form", project: blank) |> render_submit()

    assert {:ok, %{default_branch: "trunk", visibility: :public} = cleared} =
             Projects.get_project(ctx.account, ctx.project.slug)

    for field <- Map.keys(metadata), do: assert(is_nil(Map.fetch!(cleared, field)))
  end

  test "invalid settings show field errors without publishing", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    attrs = %{visibility: "public", default_branch: "", homepage_url: "http://example.com"}
    view |> form("#project-settings-form", project: attrs) |> render_change()
    assert has_element?(view, "#project_homepage_url-error-0", "HTTPS")
    refute has_element?(view, "#copy-public-url")

    view |> form("#project-settings-form", project: attrs) |> render_submit()
    assert has_element?(view, "#project_default_branch-error-0")
    assert has_element?(view, "#project_homepage_url-error-0", "HTTPS")

    assert {:ok, %{visibility: :private, default_branch: "main", homepage_url: nil}} =
             Projects.get_project(ctx.account, ctx.project.slug)
  end

  @tag role: :member
  test "a member sees the settings read-only and cannot submit changes", ctx do
    {:ok, _} = Projects.update_project(ctx.account, ctx.project, %{name: "Shared CLI"})
    {:ok, view, _html} = live(ctx.conn, ctx.path)

    for value <- [
          "Private",
          "main",
          "Shared CLI",
          "Description",
          "Homepage URL",
          "Repository URL",
          "Install command"
        ] do
      assert has_element?(view, "#project-settings-read-only", value)
    end

    refute has_element?(
             view,
             "#main form, #main input, #main select, #main textarea, #main button[type=submit]"
           )

    render_submit(view, "save", %{
      "project" => %{"visibility" => "public", "default_branch" => "trunk"}
    })

    assert {:ok, %{visibility: :private, default_branch: "main"}} =
             Projects.get_project(ctx.account, ctx.project.slug)
  end

  test "a demoted admin cannot save a form opened before the role change", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    {:ok, _} = Accounts.update_account_user_role(ctx.membership, :member)
    view |> form("#project-settings-form", project: %{visibility: "public"}) |> render_submit()

    assert has_element?(view, "#flash-error", "Ask an owner or admin to make this change.")
    assert has_element?(view, "#project-settings-read-only")
    refute has_element?(view, "#project-settings-form")
    assert {:ok, %{visibility: :private}} = Projects.get_project(ctx.account, ctx.project.slug)
  end

  test "settings do not resolve projects from another account", ctx do
    project_fixture(account_fixture(), slug: "elsewhere")
    projects = ~p"/dashboard/accounts/#{ctx.account.slug}/projects"

    assert {:error,
            {:live_redirect,
             %{to: ^projects, flash: %{"error" => "Project not found. Choose another project."}}}} =
             live(ctx.conn, "#{projects}/elsewhere/settings")
  end
end
