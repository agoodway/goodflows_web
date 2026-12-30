defmodule GoodFlowsWeb.StoredChangeTypesLiveTest do
  @moduledoc """
  A change's type in the dashboard (add-change-types QA 6): where it shows,
  the New change form's choice, the draft each type starts from, and adding
  `qa-scenarios.md` to a draft without one.
  """
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.Repo
  alias GoodFlows.StoredChangeFixtures
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.{Change, Version}
  alias GoodFlowsWeb.StoredChangeLive.Editor

  setup :register_and_log_in_user

  setup %{user: user} do
    account = account_fixture()
    account_user_fixture(account, user, :member)
    {key, _token} = api_key_fixture(account_user_fixture(account, user_fixture(), :owner))
    %{account: account, key: key, project: project_fixture(account, %{slug: "web"})}
  end

  defp board_path(ctx, query \\ ""),
    do: "/dashboard/accounts/#{ctx.account.slug}/projects/web/changes#{query}"

  defp show_path(ctx, id, query \\ ""), do: board_path(ctx, "/#{id}#{query}")

  defp open(ctx, path) do
    {:ok, view, _html} = live(ctx.conn, path)
    view
  end

  defp create!(ctx, id, attrs \\ %{}) do
    {:ok, change} =
      StoredChanges.create(ctx.project, ctx.key, Map.merge(%{"id" => id, "title" => id}, attrs))

    change
  end

  defp files(id, "chore"),
    do: %{"change.md" => StoredChangeFixtures.change_md(id, "type: chore\n")}

  defp files(id, type),
    do: %{
      "change.md" => StoredChangeFixtures.change_md(id, "type: #{type}\n"),
      "qa-scenarios.md" => StoredChangeFixtures.qa_md(id)
    }

  defp push_version!(ctx, id, files) do
    {:ok, %{change: change}} = StoredChanges.get(ctx.project, id)

    {:ok, :created, version, _replaced} =
      StoredChanges.push(ctx.project, ctx.key, id, %{
        "files" => files,
        "source" => %{"commit" => nil, "branch" => nil, "dirty" => false},
        "base_version" => change.latest_version || 0
      })

    version
  end

  defp latest(ctx, id) do
    {:ok, %{version: version}} = StoredChanges.get(ctx.project, id)
    version
  end

  defp new_change(view, params) do
    view |> element("#new-change") |> render_click()
    view |> form("#new-change-form", change: params) |> render_submit()
  end

  defp write(ctx, id) do
    view = open(ctx, show_path(ctx, id))
    view |> element("#write-change") |> render_click()
    view
  end

  defp select(view, path),
    do: view |> element(~s(#editor-files button[phx-value-path="#{path}"])) |> render_click()

  defp type(view, path, text) do
    select(view, path)
    view |> form("#draft-form", %{"path" => path, "text" => text}) |> render_change()
    settle(view)
  end

  # The save waits for a running validation, so a second wait covers it.
  defp settle(view) do
    render_async(view, 5_000)
    render_async(view, 5_000)
  end

  defp draft_text(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#draft-text")
    |> LazyHTML.text()
  end

  defp draft_files(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#editor-files button[phx-click=select_file]")
    |> LazyHTML.attribute("phx-value-path")
  end

  test "scenario 6: a member creates a chore and turns it into a fix", ctx do
    assert {:error, {:live_redirect, %{to: to}}} =
             ctx
             |> open(board_path(ctx))
             |> new_change(%{id: "tidy", title: "Tidy up", type: "chore"})

    assert to == show_path(ctx, "tidy")
    view = open(ctx, to)
    assert has_element?(view, "#change-type", "Chore")
    assert has_element?(view, "#change-state", "Backlog")
    assert has_element?(open(ctx, board_path(ctx)), "#column-backlog #card_type-tidy", "Chore")

    view |> element("#write-change") |> render_click()
    assert draft_files(view) == ["change.md"]
    assert draft_text(view) =~ "\ntype: chore\n"

    type(view, "change.md", String.replace(draft_text(view), "type: chore", "type: fix"))
    view |> element("#add-scenarios") |> render_click()
    settle(view)
    view |> element("#editor-save") |> render_click()
    settle(view)

    version = latest(ctx, "tidy")
    assert version.version == 1
    assert Map.keys(version.files) == ["change.md", "qa-scenarios.md"]
    assert version.validation["errors"] == []
    assert has_element?(view, "#change-type", "Fix")

    assert has_element?(open(ctx, board_path(ctx, "?view=list")), "#change-type-tidy", "Fix")

    view |> element("#approve") |> render_click()
    assert has_element?(view, "#move-dialog-type", "Fix")
  end

  describe "where the type shows" do
    test "a card, a row and the page show each type, with or without a version", ctx do
      for {type, label} <- [{"feature", "Feature"}, {"fix", "Fix"}, {"chore", "Chore"}] do
        create!(ctx, "new-#{type}", %{"type" => type})
        create!(ctx, "old-#{type}")
        push_version!(ctx, "old-#{type}", files("old-#{type}", type))

        for id <- ["new-#{type}", "old-#{type}"] do
          assert has_element?(open(ctx, board_path(ctx)), "#card_type-#{id}", label)
          list = open(ctx, board_path(ctx, "?view=list"))
          assert has_element?(list, "#change-type-#{id}", label)
          assert has_element?(open(ctx, show_path(ctx, id)), "#change-type", label)
        end
      end
    end

    test "a card's type takes no other card's element id", ctx do
      create!(ctx, "x")
      create!(ctx, "x-type")
      board = ctx |> open(board_path(ctx)) |> render() |> LazyHTML.from_fragment()

      for id <- ["card-x", "card-x-type", "card_type-x", "card_type-x-type"],
          do: assert(board |> LazyHTML.query("[id='#{id}']") |> Enum.count() == 1, id)
    end

    test "the page shows the opened version's type, not the latest's", ctx do
      create!(ctx, "turned", %{"type" => "feature"})
      push_version!(ctx, "turned", files("turned", "chore"))
      push_version!(ctx, "turned", files("turned", "fix"))

      assert has_element?(
               open(ctx, show_path(ctx, "turned", "?version=1")),
               "#change-type",
               "Chore"
             )

      assert has_element?(open(ctx, show_path(ctx, "turned")), "#change-type", "Fix")
    end

    test "a change stored before types shows as a feature", ctx do
      create!(ctx, "older")
      push_version!(ctx, "older", files("older", "feature"))
      Repo.update_all(Version, set: [type: nil])
      Repo.update_all(Change, set: [type: nil])

      assert has_element?(open(ctx, board_path(ctx)), "#card_type-older", "Feature")
      assert has_element?(open(ctx, show_path(ctx, "older")), "#change-type", "Feature")
    end

    test "after a version_conflict the approve dialog shows the new version's type", ctx do
      create!(ctx, "swap")
      push_version!(ctx, "swap", files("swap", "fix"))
      view = open(ctx, board_path(ctx))
      view |> element("#card-swap-move-ready_for_agent") |> render_click()
      assert has_element?(view, "#move-dialog-type", "Fix")

      push_version!(ctx, "swap", files("swap", "chore"))
      view |> form("#move-dialog-form", move: %{note: ""}) |> render_submit()
      render_async(view)

      assert has_element?(view, "#move-dialog-version", "2")
      assert has_element?(view, "#move-dialog-type", "Chore")
      assert {:ok, %{change: %{approved_version: nil}}} = StoredChanges.get(ctx.project, "swap")
    end

    test "an open approve dialog approves no change created again under its id", ctx do
      create!(ctx, "swap")
      push_version!(ctx, "swap", files("swap", "feature"))
      view = open(ctx, board_path(ctx))
      view |> element("#card-swap-move-ready_for_agent") |> render_click()

      :ok = StoredChanges.delete(ctx.project, ctx.key, "swap")
      create!(ctx, "swap")
      push_version!(ctx, "swap", files("swap", "chore"))
      view |> form("#move-dialog-form", move: %{note: ""}) |> render_submit()
      render_async(view)

      assert has_element?(view, "#move-dialog-error", "deleted and created again")
      assert {:ok, %{change: change}} = StoredChanges.get(ctx.project, "swap")
      assert {change.state, change.approved_version} == {"backlog", nil}

      # Its version number differs now too; the replacement still comes first.
      push_version!(ctx, "swap", files("swap", "fix"))
      view |> form("#move-dialog-form", move: %{note: ""}) |> render_submit()
      render_async(view)
      assert has_element?(view, "#move-dialog-error", "deleted and created again")
      assert has_element?(view, "#move-dialog-version", "1")

      view |> element("#move-dialog-cancel") |> render_click()
      view |> element("#card-swap-move-ready_for_agent") |> render_click()
      assert has_element?(view, "#move-dialog-type", "Fix")
      view |> form("#move-dialog-form", move: %{note: ""}) |> render_submit()
      render_async(view)

      assert {:ok, %{change: %{approved_version: 2}}} = StoredChanges.get(ctx.project, "swap")
    end

    test "an open abandon dialog abandons no change created again under its id", ctx do
      create!(ctx, "swap")
      view = open(ctx, board_path(ctx))
      view |> element("#card-swap-move-abandoned") |> render_click()

      :ok = StoredChanges.delete(ctx.project, ctx.key, "swap")
      create!(ctx, "swap")
      view |> form("#move-dialog-form", move: %{note: ""}) |> render_submit()
      render_async(view)

      assert has_element?(view, "#move-dialog-error", "deleted and created again")
      assert {:ok, %{change: %{state: "backlog"}}} = StoredChanges.get(ctx.project, "swap")
    end

    test "a dialog that approves nothing names no type", ctx do
      create!(ctx, "drop")
      view = open(ctx, board_path(ctx))
      view |> element("#card-drop-move-abandoned") |> render_click()
      assert has_element?(view, "#move-dialog")
      refute has_element?(view, "#move-dialog-type")
    end
  end

  describe "the New change form" do
    test "selects feature, and a refusal keeps the type picked", ctx do
      create!(ctx, "taken")
      view = open(ctx, board_path(ctx, "?view=list"))
      view |> element("#new-change") |> render_click()
      assert has_element?(view, "#change_type option[selected][value=feature]", "Feature")

      for type <- ~w(fix chore),
          do: assert(has_element?(view, "#change_type option[value=#{type}]"))

      view
      |> form("#new-change-form", change: %{id: "taken", title: "Again", type: "fix"})
      |> render_submit()

      assert has_element?(view, "#change_id-error-0")
      assert has_element?(view, "#change_type option[selected][value=fix]")

      assert {:error, {:live_redirect, _to}} =
               view |> form("#new-change-form", change: %{id: "plain"}) |> render_submit()

      assert {:ok, %{change: %{type: "fix"}}} = StoredChanges.get(ctx.project, "plain")
    end

    test "shows a refused type on its field", ctx do
      view = open(ctx, board_path(ctx))
      view |> element("#new-change") |> render_click()

      render_hook(view, "create_change", %{
        "change" => %{"id" => "docs", "title" => "Docs", "type" => "docs"}
      })

      assert has_element?(view, "#change_type-error-0", "must be feature, fix, chore")
      assert StoredChanges.get(ctx.project, "docs") == {:error, :not_found}
    end
  end

  describe "the draft Write the change starts from" do
    test "a feature has no type key and gets a scenario set", ctx do
      create!(ctx, "feat", %{"description" => "One.\n\nTwo."})
      view = write(ctx, "feat")
      assert draft_files(view) == ["change.md", "qa-scenarios.md"]
      refute draft_text(view) =~ "type:"
      assert draft_text(view) =~ "## Why\n\nOne.\n\nTwo.\n\n"
    end

    test "a fix names its type, asks for symptom, cause and expected behavior, and gets a set",
         ctx do
      create!(ctx, "fixed", %{"type" => "fix", "description" => "One.\n\nTwo."})
      view = write(ctx, "fixed")
      assert draft_files(view) == ["change.md", "qa-scenarios.md"]
      text = draft_text(view)
      assert text =~ "\ntype: fix\n"
      assert text =~ "## Why\n\nOne.\n\nTwo.\n\n"

      for heading <- ["Symptom", "Cause", "Expected behavior"],
          do: assert(text =~ "\n## #{heading}\n")

      select(view, "qa-scenarios.md")
      assert draft_text(view) =~ "priority: must"
    end

    test "a chore keeps its description, and each type's draft is valid as it starts", ctx do
      for type <- Change.types() do
        create!(ctx, "start-#{type}", %{"type" => type, "description" => "Because."})
        view = write(ctx, "start-#{type}")
        assert draft_text(view) =~ "## Why\n\nBecause.\n\n"
        view |> element("#editor-save") |> render_click()
        settle(view)
        version = latest(ctx, "start-#{type}")
        assert {version.type, version.validation["errors"]} == {type, []}
      end
    end
  end

  describe "adding qa-scenarios.md to a draft" do
    test "is offered only while the draft has none, and keeps the member's edits", ctx do
      create!(ctx, "back")
      push_version!(ctx, "back", files("back", "fix"))
      view = open(ctx, show_path(ctx, "back"))
      view |> element("#edit-content") |> render_click()
      refute has_element?(view, "#add-scenarios")

      # Sent anyway, such as by a second click, it replaces nothing.
      type(view, "qa-scenarios.md", "Mine.\n")
      render_hook(view, "add_scenarios", %{})
      assert draft_text(view) == "Mine.\n"

      mine = StoredChangeFixtures.change_md("back", "type: fix\n") <> "\nMine.\n"
      type(view, "change.md", mine)
      view |> element(~s(#editor-files [data-remove="qa-scenarios.md"])) |> render_click()
      assert_push_event(view, "editor:focus", %{to: ["#add-scenarios"]})

      # Focus goes to the text, which Preview hides in a narrow editor.
      assert has_element?(view, ~s(#add-scenarios[phx-click*='["data-view","write"]']))
      view |> element("#add-scenarios") |> render_click()
      settle(view)

      assert has_element?(view, "#draft-text[data-path='qa-scenarios.md']")

      assert draft_text(view) ==
               Editor.scenarios_template("back")

      assert_push_event(view, "editor:draft", %{
        files: %{"change.md" => ^mine, "qa-scenarios.md" => "---\nformat: qa-scenarios/2" <> _},
        selected: "qa-scenarios.md"
      })

      refute has_element?(view, "#add-scenarios")
      select(view, "change.md")
      assert draft_text(view) == mine
    end

    test "a deleted change's draft takes no new file", ctx do
      create!(ctx, "gone")
      push_version!(ctx, "gone", files("gone", "chore"))
      view = open(ctx, show_path(ctx, "gone"))
      view |> element("#edit-content") |> render_click()
      type(view, "change.md", "Mine.\n")
      :ok = StoredChanges.delete(ctx.project, ctx.key, "gone")
      send(view.pid, :refresh)

      assert has_element?(view, "#editor-deleted")
      assert has_element?(view, "#add-scenarios[disabled]")
      render_hook(view, "add_scenarios", %{})
      assert draft_files(view) == ["change.md"]
    end
  end
end
