defmodule GoodFlowsWeb.StoredChangeEditorLiveTest do
  @moduledoc """
  Editing a change's files in the dashboard (add-change-editing QA 1 to 8):
  Write the change and Edit, the draft's files and artifacts, live
  validation and preview, saving as one push as the signed-in member,
  conflicts, refused and failed saves, banners, a deleted change, the
  History panel's versions and moves, and the speed bar.
  """
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query, only: [from: 2]
  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.Caches.ObjectStore.Fake
  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeValidationFixture
  alias GoodFlows.ProjectEvents
  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Repo
  alias GoodFlows.StoredChangeFixtures
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.{PendingPush, Version}

  @png "PNG bytes of the login screen"
  @svg ~s{<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>}

  setup :register_and_log_in_user

  setup %{user: user} do
    account = account_fixture()
    member = account_user_fixture(account, user, :member)

    owner_user =
      user_fixture(%{email: "teammate-#{System.unique_integer([:positive])}@example.com"})

    owner = account_user_fixture(account, owner_user, :owner)
    {key, _token} = api_key_fixture(owner, %{type: :private})
    project = project_fixture(account, %{slug: "web"})

    %{
      account: account,
      member: member,
      owner: owner,
      owner_email: owner_user.email,
      email: user.email,
      key: key,
      project: project
    }
  end

  defp board_path(ctx), do: "/dashboard/accounts/#{ctx.account.slug}/projects/web/changes"
  defp show_path(ctx, id, query \\ ""), do: board_path(ctx) <> "/#{id}#{query}"

  defp sha(bytes), do: :sha256 |> :crypto.hash(bytes) |> Base.encode16(case: :lower)

  defp create!(ctx, id),
    do: {:ok, _change} = StoredChanges.create(ctx.project, ctx.key, %{"id" => id, "title" => id})

  defp valid_files(id, qa_body \\ ""),
    do: %{
      "change.md" => StoredChangeFixtures.change_md(id),
      "qa-scenarios.md" => StoredChangeFixtures.qa_md(id, qa_body)
    }

  # Pushes `files` through the API as the teammate's key.
  defp api_push!(ctx, id, files, artifacts \\ []) do
    {:ok, %{change: change}} = StoredChanges.get(ctx.project, id)

    body = %{
      "files" => files,
      "source" => %{"commit" => nil, "branch" => nil, "dirty" => false},
      "base_version" => change.latest_version || 0
    }

    body = if artifacts == [], do: body, else: Map.put(body, "artifacts", artifacts)
    {:ok, :created, version, _replaced} = StoredChanges.push(ctx.project, ctx.key, id, body)
    version
  end

  defp api_move!(ctx, id, body) do
    {:ok, change} = StoredChanges.move(ctx.project, ctx.key, id, body)
    change
  end

  defp stored!(ctx, id, files \\ nil) do
    create!(ctx, id)
    api_push!(ctx, id, files || valid_files(id))
  end

  defp latest(ctx, id) do
    {:ok, %{change: change, version: version}} = StoredChanges.get(ctx.project, id)
    {change, version}
  end

  defp versions(ctx, id) do
    {:ok, %{change: change}} = StoredChanges.get(ctx.project, id)
    Repo.aggregate(from(v in Version, where: v.stored_change_id == ^change.id), :count)
  end

  # Broadcasts a project event as the Listener does after a commit (the
  # SQL sandbox never commits), then waits for the debounced refresh.
  defp project_event(view, ctx) do
    :erlang.trace(view.pid, true, [:receive])

    Phoenix.PubSub.broadcast(
      GoodFlows.PubSub,
      ProjectEvents.topic(ctx.project.id),
      {:project_event, ctx.project.id}
    )

    assert_receive {:trace, _pid, :receive, :refresh}, 2_000
    :erlang.trace(view.pid, false, [:receive])
    render(view)
  end

  defp open_editor(ctx, id) do
    {:ok, view, _html} = live(ctx.conn, show_path(ctx, id))
    view |> element("#edit-content") |> render_click()
    view
  end

  defp select(view, path),
    do: view |> element(~s(#editor-files button[phx-value-path="#{path}"])) |> render_click()

  defp type(view, path, text) do
    select(view, path)
    view |> form("#draft-form", %{"path" => path, "text" => text}) |> render_change()
    # The debounced validation (0 ms in tests) runs after the change.
    settle(view)
  end

  # Waits for the editor's async work: a save pressed while a validation
  # runs starts when that run ends, so a second wait covers the save.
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

  defp save(view) do
    view |> element("#editor-save") |> render_click()
    settle(view)
  end

  defp add_artifact(view, path, bytes, type) do
    render_hook(view, "add_artifact", %{
      "path" => path,
      "size" => byte_size(bytes),
      "content_type" => type,
      "sha256" => sha(bytes)
    })
  end

  defp policy!(ctx, approver) do
    {:ok, :created, _} =
      GoodFlows.ReviewPolicies.write(ctx.project, ctx.owner, ctx.key, %{
        "previous_version" => GoodFlows.ReviewPolicies.current(ctx.project).version,
        "policy" => %{"format" => "review-policy/1", "scenarios" => %{"approver" => approver}}
      })
  end

  describe "writing a new change and saving it (QA 1)" do
    test "a change with no version offers Write the change and shows History with its creation, no files",
         ctx do
      create!(ctx, "ed-new")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "ed-new"))

      assert has_element?(view, "#write-change")
      refute has_element?(view, "#edit-content")
      refute has_element?(view, "#files-panel")
      assert has_element?(view, "#history-panel")
      assert has_element?(view, "#history [data-kind=move] [data-role=to]", "Backlog")
    end

    test "Write the change opens the templates and stores nothing", ctx do
      create!(ctx, "ed-new")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "ed-new"))
      view |> element("#write-change") |> render_click()

      assert has_element?(view, "#change-editor")
      assert draft_text(view) =~ "format: goodflows-change/2"
      assert draft_text(view) =~ "id: ed-new"
      select(view, "qa-scenarios.md")
      assert draft_text(view) =~ ~s(change: "ed-new")
      assert draft_text(view) =~ "source: intent"
      assert versions(ctx, "ed-new") == 0
    end

    test "Write the change starts change.md with the description under Why", ctx do
      create!(ctx, "ed-new")

      {:ok, _change} =
        StoredChanges.update(ctx.project, ctx.key, "ed-new", %{"description" => "One.\n\nTwo."})

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "ed-new"))
      view |> element("#write-change") |> render_click()

      assert draft_text(view) =~ "## Why\n\nOne.\n\nTwo.\n\n## Context\n"
    end

    test "a version pushed under an open Write the change editor shows no version panel", ctx do
      create!(ctx, "ed-w")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "ed-w"))
      view |> element("#write-change") |> render_click()

      api_push!(ctx, "ed-w", valid_files("ed-w"))
      project_event(view, ctx)

      assert has_element?(view, "#change-editor", "New change, nothing stored yet")
      assert has_element?(view, "#editor-banners", "version 1")

      assert has_element?(
               view,
               "#change-subtitle",
               "Draft on no stored version, version 1 is the latest"
             )

      refute has_element?(view, "#change-subtitle", "No content yet")

      assert has_element?(
               view,
               "#not-latest-notice",
               "The draft builds on no stored version. Version 1 is the latest, and Save will show its changes as a conflict."
             )

      refute has_element?(view, "#version-panel")
      refute has_element?(view, "#validation-panel")
      refute has_element?(view, "#version-changes-panel")

      view |> element("#editor-cancel") |> render_click()
      assert has_element?(view, "#change-version", "1")
      refute has_element?(view, "#not-latest-notice")
    end

    test "saving a Write the change draft after a version was stored shows a conflict on no stored version",
         ctx do
      create!(ctx, "ed-w0")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "ed-w0"))
      view |> element("#write-change") |> render_click()

      api_push!(ctx, "ed-w0", valid_files("ed-w0", "Theirs."))
      project_event(view, ctx)

      save(view)
      assert versions(ctx, "ed-w0") == 1

      assert has_element?(
               view,
               "#conflict-title",
               "Version 1 was saved after you started this draft, which builds on no stored version"
             )

      refute has_element?(view, "#conflict-title", "version 0")

      assert has_element?(
               view,
               "#conflict > p",
               "Below is what that save stored, next to your draft of each file"
             )

      refute has_element?(view, "#conflict > p", "since your version")
    end

    test "the editor takes focus when it opens and gives it back when it closes", ctx do
      stored!(ctx, "ed-focus")
      view = open_editor(ctx, "ed-focus")
      assert_push_event(view, "editor:focus", %{to: ["#draft-text"]})

      view |> element("#editor-cancel") |> render_click()
      assert_push_event(view, "editor:focus", %{to: ["#edit-content" | _]})
      assert has_element?(view, "#edit-content")
    end

    test "the banner and saving live regions exist before they have content", ctx do
      stored!(ctx, "ed-live")
      view = open_editor(ctx, "ed-live")
      assert has_element?(view, "#editor-banners[aria-live=polite]")
      assert has_element?(view, "#editor-saving[aria-live=polite]")
    end

    test "an abandoned change with no version offers no Write the change and says why", ctx do
      create!(ctx, "ed-gone")
      api_move!(ctx, "ed-gone", %{"to" => "abandoned"})
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "ed-gone"))

      refute has_element?(view, "#write-change")
      assert has_element?(view, "#edit-unavailable", "Abandoned")
    end

    test "Add spec delta refuses a bad or taken name on its field and adds a spec file", ctx do
      create!(ctx, "ed-new")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "ed-new"))
      view |> element("#write-change") |> render_click()

      view
      |> form("#spec-delta-form", %{"spec" => %{"capability" => "Bad Name"}})
      |> render_submit()

      assert has_element?(view, "#spec-delta-form", "[a-z0-9]")
      refute has_element?(view, ~s(#editor-files button[phx-value-path^="specs/"]))

      view |> form("#spec-delta-form", %{"spec" => %{"capability" => "auth"}}) |> render_submit()
      select(view, "specs/auth/spec.md")
      assert draft_text(view) =~ "## ADDED Requirements"

      view |> form("#spec-delta-form", %{"spec" => %{"capability" => "auth"}}) |> render_submit()
      assert has_element?(view, "#spec-delta-form", "already")
    end

    test "any file but change.md and verification.md is removable; verification.md is read-only",
         ctx do
      create!(ctx, "ed-files")

      api_push!(
        ctx,
        "ed-files",
        Map.put(
          valid_files("ed-files"),
          "verification.md",
          StoredChangeFixtures.verification_md("ed-files")
        )
      )

      view = open_editor(ctx, "ed-files")
      view |> form("#spec-delta-form", %{"spec" => %{"capability" => "auth"}}) |> render_submit()

      assert has_element?(view, ~s(#editor-files [data-remove="specs/auth/spec.md"]))
      view |> element(~s(#editor-files [data-remove="specs/auth/spec.md"])) |> render_click()
      refute has_element?(view, ~s(#editor-files button[phx-value-path="specs/auth/spec.md"]))

      assert has_element?(view, ~s(#editor-files [data-remove="qa-scenarios.md"]))
      refute has_element?(view, ~s(#editor-files [data-remove="change.md"]))
      refute has_element?(view, ~s(#editor-files [data-remove="verification.md"]))

      select(view, "verification.md")
      assert has_element?(view, "#draft-text[readonly]")

      # Nothing adds verification.md: the only add is a spec delta.
      view
      |> form("#spec-delta-form", %{"spec" => %{"capability" => "verification.md"}})
      |> render_submit()

      refute has_element?(
               view,
               ~s(#editor-files button[phx-value-path="specs/verification.md/spec.md"])
             )
    end

    test "Save stores the draft as version 1 as the signed-in member with no key", ctx do
      create!(ctx, "ed-new")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "ed-new"))
      view |> element("#write-change") |> render_click()

      files = valid_files("ed-new")
      type(view, "change.md", files["change.md"])
      type(view, "qa-scenarios.md", files["qa-scenarios.md"])
      save(view)

      {change, version} = latest(ctx, "ed-new")
      assert change.latest_version == 1
      assert version.files == files
      assert {version.commit, version.branch, version.dirty} == {nil, nil, true}
      assert version.account_user_id == ctx.member.id
      assert version.api_key_id == nil

      event =
        Repo.one(
          from e in Event, where: e.type == "change_pushed", order_by: [desc: e.id], limit: 1
        )

      assert event.actor_membership_id == ctx.member.id
      assert event.actor_key_id == nil
      assert event.actor_channel == "dashboard"

      refute has_element?(view, "#change-editor")
      assert has_element?(view, "#history-1 [data-role=dashboard]")
    end

    test "a user no longer a member saves nothing and goes to /dashboard", ctx do
      stored!(ctx, "ed-member")
      view = open_editor(ctx, "ed-member")
      type(view, "change.md", StoredChangeFixtures.change_md("ed-member") <> "\nMore.\n")
      Repo.delete!(ctx.member)

      view |> element("#editor-save") |> render_click()
      assert_redirect(view, "/dashboard")
      assert versions(ctx, "ed-member") == 1
    end
  end

  describe "live validation and preview (QA 2)" do
    test "a draft the dry run refuses shows each field error as refusing the save, Save stays enabled",
         ctx do
      stored!(ctx, "ed-val")
      view = open_editor(ctx, "ed-val")
      text = String.replace(StoredChangeFixtures.change_md("ed-val"), "id: ed-val\n", "")
      type(view, "change.md", text)

      assert has_element?(view, "#draft-refusals", "change.md")
      assert has_element?(view, "#draft-refusals", "refuse")
      refute has_element?(view, "#editor-save[disabled]")
      assert versions(ctx, "ed-val") == 1

      type(view, "change.md", StoredChangeFixtures.change_md("ed-val"))
      refute has_element?(view, "#draft-refusals")
      assert has_element?(view, "#draft-validation", "Valid")
    end

    test "validation errors and warnings show with their paths as text", ctx do
      stored!(ctx, "ed-val")
      view = open_editor(ctx, "ed-val")

      text =
        StoredChangeFixtures.change_md(
          "ed-val",
          "goals: [{id: G1, text: \"<b>a</b>\"}, {id: G1, text: \"b\"}]\nleft_to_builder: []\n"
        )

      type(view, "change.md", text)

      items =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("#draft-validation li")
        |> Enum.map(fn li ->
          {li |> LazyHTML.query("[data-role=path]") |> LazyHTML.text() |> String.trim(),
           li |> LazyHTML.query("[data-role=message]") |> LazyHTML.text()}
        end)

      assert {"change.md", "id G1 is used twice" <> _} =
               Enum.find(items, fn {_path, message} -> message =~ "used twice" end)

      assert {"change.md", "left_to_builder is empty" <> _} =
               Enum.find(items, fn {_path, message} -> message =~ "left_to_builder is empty" end)

      assert has_element?(view, "#draft-validation", "Errors")
      assert has_element?(view, "#draft-validation", "Warnings")
      refute has_element?(view, "#draft-validation b")
    end

    test "a finding's path opens its file ready to type in", ctx do
      stored!(ctx, "ed-val")
      view = open_editor(ctx, "ed-val")
      type(view, "change.md", String.replace(draft_text(view), "id: ed-val\n", ""))
      select(view, "qa-scenarios.md")
      assert_push_event(view, "editor:focus", %{to: ["#draft-text"]})

      # The button also shows the text on the client, so its push is sent here.
      assert has_element?(view, "#draft-refusals button", "files.change.md.id")
      render_click(view, "select_file", %{"path" => "change.md", "focus" => true})

      assert has_element?(view, ~s(#draft-text[data-path="change.md"]))
      assert_push_event(view, "editor:focus", %{to: ["#draft-text"]})
    end

    test "the preview drops script and javascript: links", ctx do
      stored!(ctx, "ed-val")
      view = open_editor(ctx, "ed-val")

      type(
        view,
        "change.md",
        StoredChangeFixtures.change_md("ed-val") <>
          "\n<script>alert(1)</script>\n[x](javascript:alert(1))\n"
      )

      refute has_element?(view, "#editor-preview script")
      refute has_element?(view, ~s(#editor-preview a[href^="javascript:"]))
      assert has_element?(view, "#editor-preview", "x")
    end

    test "a file over 262,144 bytes previews as escaped plain text and says why", ctx do
      stored!(ctx, "ed-val")
      view = open_editor(ctx, "ed-val")
      big = StoredChangeFixtures.qa_md("ed-val") <> String.duplicate("<i>x</i> ", 30_000)
      type(view, "qa-scenarios.md", big)

      assert has_element?(view, "#editor-preview [data-role=too-large]")
      refute has_element?(view, "#editor-preview i")
    end
  end

  describe "Cancel (D37)" do
    test "Cancel with unsaved edits asks before discarding; without edits it closes", ctx do
      stored!(ctx, "ed-cancel")
      view = open_editor(ctx, "ed-cancel")
      view |> element("#editor-cancel") |> render_click()
      refute has_element?(view, "#change-editor")

      view |> element("#edit-content") |> render_click()
      type(view, "change.md", StoredChangeFixtures.change_md("ed-cancel") <> "\nMine.\n")
      view |> element("#editor-cancel") |> render_click()
      assert has_element?(view, "#discard-confirm")
      assert has_element?(view, "#change-editor")

      view |> element("#discard-confirm-ok") |> render_click()
      refute has_element?(view, "#change-editor")
    end
  end

  describe "where editing is offered and the approval warning (QA 3)" do
    test "an older version offers no Edit and links to the latest", ctx do
      stored!(ctx, "ed-flow")
      api_push!(ctx, "ed-flow", valid_files("ed-flow", "Two."))
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "ed-flow", "?version=1"))

      refute has_element?(view, "#edit-content")
      assert has_element?(view, "#edit-unavailable a[href$='/changes/ed-flow']")
    end

    test "a save in Ready for agent asks first, then withdraws the approval", ctx do
      stored!(ctx, "ed-flow")
      api_push!(ctx, "ed-flow", valid_files("ed-flow", "Two."))
      api_move!(ctx, "ed-flow", %{"to" => "ready_for_agent", "version" => 2})

      view = open_editor(ctx, "ed-flow")
      type(view, "change.md", StoredChangeFixtures.change_md("ed-flow") <> "\nThree.\n")
      view |> element("#editor-save") |> render_click()

      assert has_element?(view, "#save-confirm", "version 2")
      assert has_element?(view, "#save-confirm", "Ready for human")
      assert versions(ctx, "ed-flow") == 2

      view |> element("#save-confirm-ok") |> render_click()
      settle(view)

      {change, version} = latest(ctx, "ed-flow")
      assert version.version == 3
      assert change.state == "ready_for_human"
      assert change.approved_version == nil
    end

    test "a change approved after the page's last refresh is saved without the confirmation",
         ctx do
      stored!(ctx, "ed-race-approve")
      view = open_editor(ctx, "ed-race-approve")
      type(view, "change.md", StoredChangeFixtures.change_md("ed-race-approve") <> "\nMore.\n")
      api_move!(ctx, "ed-race-approve", %{"to" => "ready_for_agent", "version" => 1})

      save(view)
      refute has_element?(view, "#save-confirm")
      {change, version} = latest(ctx, "ed-race-approve")

      assert {version.version, change.state, change.approved_version} ==
               {2, "ready_for_human", nil}
    end

    test "In progress and Abandoned offer no Edit and say why", ctx do
      stored!(ctx, "ed-start")
      api_move!(ctx, "ed-start", %{"to" => "ready_for_agent", "version" => 1})
      api_move!(ctx, "ed-start", %{"to" => "in_progress"})
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "ed-start"))
      refute has_element?(view, "#edit-content")
      assert has_element?(view, "#edit-unavailable", "In progress")

      stored!(ctx, "ed-drop")
      api_move!(ctx, "ed-drop", %{"to" => "abandoned"})
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "ed-drop"))
      refute has_element?(view, "#edit-content")
      assert has_element?(view, "#edit-unavailable", "Abandoned")
    end

    test "under other_member the member who saved a version in the dashboard cannot approve it",
         ctx do
      stored!(ctx, "ed-self")
      policy!(ctx, "other_member")
      view = open_editor(ctx, "ed-self")
      type(view, "change.md", StoredChangeFixtures.change_md("ed-self") <> "\nMine.\n")
      save(view)
      assert versions(ctx, "ed-self") == 2

      actor = GoodFlows.Review.dashboard_actor(ctx.member)

      assert {:error, :approver_forbidden} =
               StoredChanges.move(ctx.project, actor, "ed-self", %{
                 "to" => "ready_for_agent",
                 "version" => 2
               })
    end
  end

  describe "conflicts never overwrite the newer version (QA 4)" do
    test "a push meanwhile shows a banner, keeps the draft, and Save shows the conflict", ctx do
      stored!(ctx, "ed-race")
      view = open_editor(ctx, "ed-race")
      mine = StoredChangeFixtures.change_md("ed-race", "goals: [{id: G1, text: \"Mine\"}]\n")
      type(view, "change.md", mine)

      api_push!(ctx, "ed-race", valid_files("ed-race", "Theirs."))
      project_event(view, ctx)

      assert has_element?(view, "#editor-banners", ctx.owner_email)
      assert has_element?(view, "#editor-banners", "version 2")
      select(view, "change.md")
      assert draft_text(view) == mine
      # The version panel shows the draft's base.
      assert has_element?(view, "#change-version", "1")

      save(view)
      assert versions(ctx, "ed-race") == 2
      assert_push_event(view, "editor:focus", %{to: ["#conflict-title"]})
      assert has_element?(view, ~s(#conflict-title[tabindex="-1"]))
      assert has_element?(view, ~s(#conflict li[data-path="qa-scenarios.md"]))
      assert has_element?(view, ~s(#conflict li[data-path="qa-scenarios.md"]), "Theirs.")
      select(view, "change.md")
      assert draft_text(view) == mine

      view |> element("#conflict-keep") |> render_click()
      refute has_element?(view, "#conflict")
      save(view)

      {_change, version} = latest(ctx, "ed-race")
      assert version.version == 3
      assert version.files["change.md"] == mine
      assert version.files["qa-scenarios.md"] == StoredChangeFixtures.qa_md("ed-race")
    end

    test "a changed file with no line diff shows the latest version's whole text (D39)", ctx do
      stored!(ctx, "ed-big-conflict")
      view = open_editor(ctx, "ed-big-conflict")
      type(view, "change.md", StoredChangeFixtures.change_md("ed-big-conflict") <> "\nMine.\n")

      lines = Enum.map_join(1..1_100, "\n", &"Their line #{&1}.")
      api_push!(ctx, "ed-big-conflict", valid_files("ed-big-conflict", lines))
      save(view)

      assert has_element?(view, ~s(#conflict li[data-path="qa-scenarios.md"]), "Their line 1100.")
    end

    test "two pages of the same member are two writers: the second save gets the conflict view",
         ctx do
      stored!(ctx, "ed-tabs")
      first = open_editor(ctx, "ed-tabs")
      second = open_editor(ctx, "ed-tabs")

      first_text = StoredChangeFixtures.change_md("ed-tabs") <> "\nFirst.\n"
      type(first, "change.md", first_text)
      save(first)
      type(second, "change.md", StoredChangeFixtures.change_md("ed-tabs") <> "\nSecond.\n")
      save(second)

      assert versions(ctx, "ed-tabs") == 2
      assert has_element?(second, ~s(#conflict li[data-path="change.md"]))

      second |> element("#conflict-discard") |> render_click()
      select(second, "change.md")
      assert draft_text(second) == first_text
    end

    test "after Keep my draft or Discard my draft the version panel shows the draft's new base",
         ctx do
      stored!(ctx, "ed-panel")
      keeper = open_editor(ctx, "ed-panel")
      {:ok, discarder, _html} = live(ctx.conn, show_path(ctx, "ed-panel", "?version=1"))
      discarder |> element("#edit-content") |> render_click()

      api_push!(ctx, "ed-panel", valid_files("ed-panel", "Theirs."))

      for view <- [keeper, discarder] do
        type(view, "change.md", StoredChangeFixtures.change_md("ed-panel") <> "\nMine.\n")
        save(view)
        assert has_element?(view, "#conflict")
        assert has_element?(view, "#change-version", "1")
      end

      keeper |> element("#conflict-keep") |> render_click()
      discarder |> element("#conflict-discard") |> render_click()

      for view <- [keeper, discarder] do
        assert has_element?(view, "#change-editor", "Draft of version 2")
        assert has_element?(view, "#change-version", "2")
        assert has_element?(view, ~s(#history-2 [data-role="viewed"]))
        refute has_element?(view, ~s(#history-1 [data-role="viewed"]))
      end
    end

    test "while editing, links say they show a version once the editor closes, and closing shows it",
         ctx do
      for close <- [:cancel, :confirm_discard, :conflict_discard] do
        id = "ed-addr-#{close}" |> String.replace("_", "-")
        stored!(ctx, id)
        api_push!(ctx, id, valid_files(id, "Two."))

        view = open_editor(ctx, id)
        render_patch(view, show_path(ctx, id, "?version=1"))
        assert has_element?(view, "#change-version", "2")
        assert has_element?(view, ~s(#history-2 [data-role="viewed"]))

        if close != :cancel,
          do: type(view, "change.md", StoredChangeFixtures.change_md(id) <> "\nMine.\n")

        assert has_element?(
                 view,
                 "#history-editor-note",
                 "the version panel shows the draft's base, version 2"
               )

        if close == :conflict_discard do
          api_push!(ctx, id, valid_files(id, "Three."))
          project_event(view, ctx)
          assert has_element?(view, "#not-latest-notice", "The draft builds on version 2")
          assert has_element?(view, "#not-latest-notice", "Version 3 is the latest")

          assert has_element?(
                   view,
                   "#latest-version-link",
                   "Show the latest version once the editor closes"
                 )

          save(view)
          view |> element("#conflict-discard") |> render_click()
          assert has_element?(view, "#change-version", "3")
          refute has_element?(view, "#not-latest-notice")
        end

        view |> element("#editor-cancel") |> render_click()

        if close == :confirm_discard,
          do: view |> element("#discard-confirm-ok") |> render_click()

        refute has_element?(view, "#change-editor")
        refute has_element?(view, "#history-editor-note")
        assert has_element?(view, "#not-latest-notice", "This is not the latest version")
        assert has_element?(view, "#change-version", "1")
        assert has_element?(view, ~s(#history-1 [data-role="viewed"]))
        refute has_element?(view, ~s(#history-2 [data-role="viewed"]))
      end
    end

    test "the conflict view lists an artifact the other save added", ctx do
      stored!(ctx, "ed-art")
      view = open_editor(ctx, "ed-art")
      type(view, "change.md", StoredChangeFixtures.change_md("ed-art") <> "\nMine.\n")

      object_stored!(ctx, @png, "image/png")

      api_push!(ctx, "ed-art", valid_files("ed-art"), [
        %{
          "path" => "artifacts/login.png",
          "size" => byte_size(@png),
          "content_type" => "image/png",
          "sha256" => sha(@png)
        }
      ])

      save(view)
      assert has_element?(view, ~s(#conflict li[data-path="artifacts/login.png"]), "Added")
    end
  end

  # Stores `bytes` as a verified object of the project through a pending
  # push of a throwaway change, as the API's upload flow does.
  defp object_stored!(ctx, bytes, type) do
    id = "obj-#{System.unique_integer([:positive])}"
    create!(ctx, id)

    body = %{
      "files" => %{"change.md" => StoredChangeFixtures.change_md(id)},
      "source" => %{"commit" => nil, "branch" => nil, "dirty" => false},
      "base_version" => 0,
      "artifacts" => [
        %{
          "path" => "artifacts/x",
          "size" => byte_size(bytes),
          "content_type" => type,
          "sha256" => sha(bytes)
        }
      ]
    }

    case StoredChanges.push(ctx.project, ctx.key, id, body) do
      {:ok, :pending, pending} ->
        [upload] = pending.uploads
        :ok = Fake.put(upload.url, upload.headers, bytes)
        {:ok, :created, _version, _} = StoredChanges.commit(ctx.project, ctx.key, pending.push_id)

      {:ok, :created, _version, _} ->
        :ok
    end
  end

  describe "artifacts (QA 5)" do
    test "an added artifact shows its citation; the push limits refuse before anything is sent",
         ctx do
      stored!(ctx, "ed-art")
      view = open_editor(ctx, "ed-art")

      add_artifact(view, "artifacts/login.png", @png, "image/png")

      assert has_element?(
               view,
               "#draft-artifacts [data-role=citation]",
               "artifacts/login.png#sha256=#{sha(@png)}"
             )

      render_hook(view, "add_artifact", %{
        "path" => "artifacts/huge.bin",
        "size" => 52_428_801,
        "content_type" => "",
        "sha256" => nil
      })

      assert has_element?(view, "#artifact-error", "over 50 MB")
      refute has_element?(view, "#draft-artifacts", "huge.bin")

      add_artifact(view, "artifacts/bad name.png", @png, "image/png")
      assert has_element?(view, "#artifact-error", "artifacts/")

      add_artifact(view, "artifacts/LOGIN.png", @png, "image/png")
      assert has_element?(view, "#artifact-error")
    end

    test "a browser type that is not type/subtype is declared application/octet-stream", ctx do
      stored!(ctx, "ed-art")
      view = open_editor(ctx, "ed-art")
      add_artifact(view, "artifacts/notes.bin", "bytes", "")
      assert has_element?(view, "#draft-artifacts", "application/octet-stream")
    end

    test "the 201st artifact is refused", ctx do
      stored!(ctx, "ed-many")
      view = open_editor(ctx, "ed-many")

      for i <- 1..200, do: add_artifact(view, "artifacts/a#{i}.txt", "bytes #{i}", "text/plain")

      add_artifact(view, "artifacts/a201.txt", "bytes 201", "text/plain")
      assert has_element?(view, "#artifact-error", "200")
    end

    test "only a cited PNG, JPEG, GIF or WebP renders inline; an SVG is a download link", ctx do
      stored!(ctx, "ed-art")
      view = open_editor(ctx, "ed-art")
      add_artifact(view, "artifacts/login.png", @png, "image/png")
      add_artifact(view, "artifacts/evil.svg", @svg, "image/svg+xml")

      qa =
        StoredChangeFixtures.qa_md(
          "ed-art",
          "![login](artifacts/login.png#sha256=#{sha(@png)})\n![evil](artifacts/evil.svg#sha256=#{sha(@svg)})\n" <>
            "Plain artifacts/login.png#sha256=#{sha(@png)} text.\n"
        )

      type(view, "qa-scenarios.md", qa)

      assert has_element?(view, ~s(#editor-preview img[data-draft-artifact="#{sha(@png)}"]))
      refute has_element?(view, "#editor-preview svg")
      refute has_element?(view, "#editor-preview script")
      refute has_element?(view, ~s(#editor-preview img[data-draft-artifact="#{sha(@svg)}"]))

      assert has_element?(
               view,
               ~s(#editor-preview a[data-draft-artifact="#{sha(@svg)}"][download])
             )

      assert has_element?(view, "#editor-preview", "Plain artifacts/login.png#sha256=")
    end

    test "each image type renders inline; HTML and octet-stream are download links; a wrong digest is not swapped",
         ctx do
      stored!(ctx, "ed-types")
      view = open_editor(ctx, "ed-types")

      inline = [
        {"artifacts/a.jpg", "JPEG bytes", "image/jpeg"},
        {"artifacts/a.gif", "GIF bytes", "image/gif"},
        {"artifacts/a.webp", "WebP bytes", "image/webp"},
        {"artifacts/login.png", @png, "image/png"}
      ]

      links = [
        {"artifacts/page.html", "<script>alert(1)</script>", "text/html"},
        {"artifacts/blob.bin", "opaque bytes", "application/octet-stream"},
        {"artifacts/evil.svg", @svg, "image/svg+xml"}
      ]

      for {path, bytes, type} <- inline ++ links, do: add_artifact(view, path, bytes, type)

      cites =
        Enum.map_join(inline ++ links, "\n", fn {path, bytes, _type} ->
          "![#{path}](#{path}#sha256=#{sha(bytes)})"
        end)

      wrong = "![wrong](artifacts/login.png#sha256=#{sha("other bytes")})"

      type(
        view,
        "qa-scenarios.md",
        StoredChangeFixtures.qa_md("ed-types", cites <> "\n" <> wrong)
      )

      for {_path, bytes, _type} <- inline do
        assert has_element?(view, ~s(#editor-preview img[data-draft-artifact="#{sha(bytes)}"]))
      end

      for {_path, bytes, _type} <- links do
        refute has_element?(view, ~s(#editor-preview img[data-draft-artifact="#{sha(bytes)}"]))

        assert has_element?(
                 view,
                 ~s(#editor-preview a[data-draft-artifact="#{sha(bytes)}"][download])
               )
      end

      refute has_element?(view, "#editor-preview script")
      refute has_element?(view, ~s(#editor-preview [data-draft-artifact="#{sha("other bytes")}"]))
      refute has_element?(view, ~s(#editor-preview img[alt="wrong"]))
    end

    test "a stored non-image artifact downloads as an attachment, never with its own type", ctx do
      create!(ctx, "ed-html")
      html = "<script>alert(1)</script>"
      object_stored!(ctx, html, "text/html")
      object_stored!(ctx, @png, "image/png")

      cites =
        "![page](artifacts/page.html#sha256=#{sha(html)})\n" <>
          "![login](artifacts/login.png#sha256=#{sha(@png)})"

      api_push!(ctx, "ed-html", valid_files("ed-html", cites), [
        %{
          "path" => "artifacts/page.html",
          "size" => byte_size(html),
          "content_type" => "text/html",
          "sha256" => sha(html)
        },
        %{
          "path" => "artifacts/login.png",
          "size" => byte_size(@png),
          "content_type" => "image/png",
          "sha256" => sha(@png)
        }
      ])

      view = open_editor(ctx, "ed-html")
      select(view, "qa-scenarios.md")

      link =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query(~s(#editor-preview a[data-draft-artifact="#{sha(html)}"]))
        |> LazyHTML.attribute("href")
        |> List.first()

      assert link =~ "response-content-disposition=attachment"
      assert link =~ "response-content-type=application%2Foctet-stream"

      # An expired link opens the store's error in a new tab, not over the draft.
      assert has_element?(
               view,
               ~s(#editor-preview a[data-draft-artifact="#{sha(html)}"][target="_blank"])
             )

      refute has_element?(
               view,
               ~s(#editor-preview img[data-draft-artifact="#{sha(@png)}"][src*="response-content"])
             )
    end

    test "presigned previews are signed again on edits and file switches once they age", ctx do
      create!(ctx, "ed-fresh")
      object_stored!(ctx, @png, "image/png")
      cite = "![login](artifacts/login.png#sha256=#{sha(@png)})"

      api_push!(ctx, "ed-fresh", valid_files("ed-fresh", cite), [
        %{
          "path" => "artifacts/login.png",
          "size" => byte_size(@png),
          "content_type" => "image/png",
          "sha256" => sha(@png)
        }
      ])

      view = open_editor(ctx, "ed-fresh")

      # Ages the page's signed URLs past their limit, as on a quiet project.
      :sys.replace_state(view.pid, fn state ->
        assigns = state.socket.assigns

        editor = %{
          assigns.editor
          | urls: %{sha(@png) => "https://stale.invalid/expired"},
            urls_at: assigns.editor.urls_at - 1_000
        }

        %{state | socket: %{state.socket | assigns: %{assigns | editor: editor}}}
      end)

      select(view, "qa-scenarios.md")
      refute has_element?(view, ~s(#editor-preview img[src^="https://stale.invalid/"]))

      assert has_element?(
               view,
               ~s(#editor-preview img[src^="https://fake-object-store.invalid/"])
             )
    end

    test "presigned previews are signed again on a timer while the member is idle", ctx do
      create!(ctx, "ed-idle")
      object_stored!(ctx, @png, "image/png")
      cite = "![login](artifacts/login.png#sha256=#{sha(@png)})"

      api_push!(ctx, "ed-idle", valid_files("ed-idle", cite), [
        %{
          "path" => "artifacts/login.png",
          "size" => byte_size(@png),
          "content_type" => "image/png",
          "sha256" => sha(@png)
        }
      ])

      view = open_editor(ctx, "ed-idle")
      select(view, "qa-scenarios.md")

      # The timer fires at the age limit: 5 minutes, or half the TTL.
      {token, timer} = :sys.get_state(view.pid).socket.assigns.editor.urls_timer
      max_age_ms = min(300, div(StoredChanges.download_ttl(), 2)) * 1_000
      assert Process.read_timer(timer) in 1..max_age_ms

      # Stands a URL the store no longer honours in for the page's own,
      # young enough that edits and file switches keep it.
      :sys.replace_state(view.pid, fn state ->
        assigns = state.socket.assigns
        editor = %{assigns.editor | urls: %{sha(@png) => "https://stale.invalid/expired"}}
        %{state | socket: %{state.socket | assigns: %{assigns | editor: editor}}}
      end)

      select(view, "change.md")
      select(view, "qa-scenarios.md")
      assert has_element?(view, ~s(#editor-preview img[src^="https://stale.invalid/"]))
      send(view.pid, {:editor_urls, token})

      refute has_element?(view, ~s(#editor-preview img[src^="https://stale.invalid/"]))

      assert has_element?(
               view,
               ~s(#editor-preview img[src^="https://fake-object-store.invalid/"])
             )

      {next, _timer} = :sys.get_state(view.pid).socket.assigns.editor.urls_timer
      assert next != token
    end

    test "a stored artifact renders inline through a presigned download", ctx do
      create!(ctx, "ed-stored")
      object_stored!(ctx, @png, "image/png")
      cite = "![login](artifacts/login.png#sha256=#{sha(@png)})"

      api_push!(ctx, "ed-stored", valid_files("ed-stored", cite), [
        %{
          "path" => "artifacts/login.png",
          "size" => byte_size(@png),
          "content_type" => "image/png",
          "sha256" => sha(@png)
        }
      ])

      view = open_editor(ctx, "ed-stored")
      select(view, "qa-scenarios.md")

      assert has_element?(
               view,
               ~s(#editor-preview img[src^="https://fake-object-store.invalid/"])
             )
    end

    test "Save uploads each missing artifact from the browser, then commits; removing one saves without it",
         ctx do
      stored!(ctx, "ed-art")
      view = open_editor(ctx, "ed-art")
      add_artifact(view, "artifacts/login.png", @png, "image/png")
      add_artifact(view, "artifacts/evil.svg", @svg, "image/svg+xml")
      save(view)

      assert_push_event(view, "editor:upload", %{push_id: push_id, uploads: uploads}, 5_000)
      assert length(uploads) == 2
      assert versions(ctx, "ed-art") == 1
      assert has_element?(view, "#editor-save[disabled]")

      for {upload, bytes} <- [
            {Enum.find(uploads, &(&1.sha256 == sha(@png))), @png},
            {Enum.find(uploads, &(&1.sha256 == sha(@svg))), @svg}
          ] do
        :ok = Fake.put(upload.url, upload.headers, bytes)
      end

      render_hook(view, "uploads_finished", %{"push_id" => push_id, "failed" => []})
      settle(view)

      {_change, version} = latest(ctx, "ed-art")
      assert version.version == 2

      assert Enum.map(version.artifacts, & &1.path) |> Enum.sort() == [
               "artifacts/evil.svg",
               "artifacts/login.png"
             ]

      view |> element("#edit-content") |> render_click()
      view |> element(~s(#draft-artifacts [data-remove="artifacts/evil.svg"])) |> render_click()
      save(view)

      {_change, version} = latest(ctx, "ed-art")
      assert version.version == 3
      assert Enum.map(version.artifacts, & &1.path) == ["artifacts/login.png"]
    end
  end

  # The browser holds a draft with unsaved edits and joins again after a
  # lost connection, during which the change was deleted (and maybe
  # created again).
  defp rejoin_with_draft(ctx, id, uuid, mine) do
    {:ok, view, _html} =
      ctx.conn
      |> put_connect_params(%{"draft_change_uuid" => uuid})
      |> live()

    render_hook(view, "restore_draft", %{
      "change_uuid" => uuid,
      "base_version" => 1,
      "files" => %{"change.md" => mine, "qa-scenarios.md" => StoredChangeFixtures.qa_md(id)},
      "artifacts" => [],
      "selected" => "change.md",
      "dirty" => true
    })

    view
  end

  describe "refused and failed saves keep the draft (QA 6)" do
    test "a move into In progress shows that save will be refused, and Save shows change_locked",
         ctx do
      stored!(ctx, "ed-lock")
      view = open_editor(ctx, "ed-lock")
      mine = StoredChangeFixtures.change_md("ed-lock") <> "\nMine.\n"
      type(view, "change.md", mine)

      api_move!(ctx, "ed-lock", %{"to" => "ready_for_agent", "version" => 1})
      api_move!(ctx, "ed-lock", %{"to" => "in_progress"})
      project_event(view, ctx)

      assert has_element?(view, "#editor-locked", "refused")
      select(view, "change.md")
      assert draft_text(view) == mine

      save(view)
      assert has_element?(view, "#save-error", "change_locked")
      assert has_element?(view, "#save-error", "In progress")
      assert versions(ctx, "ed-lock") == 1
      assert draft_text(view) == mine
    end

    test "a failed upload stores nothing and names the file; saving again reuses the push", ctx do
      stored!(ctx, "ed-up")
      view = open_editor(ctx, "ed-up")
      add_artifact(view, "artifacts/login.png", @png, "image/png")
      save(view)
      assert_push_event(view, "editor:upload", %{push_id: push_id, uploads: [_upload]}, 5_000)

      render_hook(view, "uploads_finished", %{
        "push_id" => push_id,
        "failed" => [%{"sha256" => sha(@png), "reason" => "network error"}]
      })

      assert has_element?(view, "#save-error", "artifacts/login.png")
      assert versions(ctx, "ed-up") == 1
      assert has_element?(view, "#draft-artifacts", "artifacts/login.png")
      refute has_element?(view, "#editor-save[disabled]")

      save(view)
      assert_push_event(view, "editor:upload", %{push_id: ^push_id, uploads: [upload]}, 5_000)
      :ok = Fake.put(upload.url, upload.headers, @png)
      render_hook(view, "uploads_finished", %{"push_id" => push_id, "failed" => []})
      settle(view)

      assert versions(ctx, "ed-up") == 2
      assert Repo.aggregate(PendingPush, :count) == 1
    end

    test "commit refused with uploads_missing names the files and keeps the draft", ctx do
      stored!(ctx, "ed-miss")
      view = open_editor(ctx, "ed-miss")
      add_artifact(view, "artifacts/login.png", @png, "image/png")
      save(view)
      assert_push_event(view, "editor:upload", %{push_id: push_id}, 5_000)

      render_hook(view, "uploads_finished", %{"push_id" => push_id, "failed" => []})
      settle(view)

      assert has_element?(view, "#save-error", "artifacts/login.png")
      assert versions(ctx, "ed-miss") == 1
      assert has_element?(view, "#change-editor")
    end

    test "a 422 on a field names the file and rule and keeps the draft", ctx do
      stored!(ctx, "ed-422")
      view = open_editor(ctx, "ed-422")

      bad =
        String.replace(
          StoredChangeFixtures.change_md("ed-422"),
          "format: goodflows-change/2",
          "format: nope"
        )

      type(view, "change.md", bad)
      save(view)

      assert has_element?(view, "#save-error", "change.md")
      assert versions(ctx, "ed-422") == 1
      assert draft_text(view) == bad
    end

    test "deleted while editing with unsaved edits: no redirect, a banner, the draft kept, save refused",
         ctx do
      stored!(ctx, "ed-del")
      view = open_editor(ctx, "ed-del")
      mine = StoredChangeFixtures.change_md("ed-del") <> "\nMine.\n"
      type(view, "change.md", mine)

      :ok = StoredChanges.delete(ctx.project, ctx.key, "ed-del")
      project_event(view, ctx)

      assert has_element?(view, "#editor-deleted", "deleted")
      assert has_element?(view, "#editor-deleted a[href='#{board_path(ctx)}']")
      assert draft_text(view) == mine

      view |> element("#editor-save") |> render_click()
      assert has_element?(view, "#save-error", "deleted")
    end

    test "deleted and created again counts as deleted: no Keep my draft, save refused", ctx do
      stored!(ctx, "ed-again")
      view = open_editor(ctx, "ed-again")
      type(view, "change.md", StoredChangeFixtures.change_md("ed-again") <> "\nMine.\n")

      :ok = StoredChanges.delete(ctx.project, ctx.key, "ed-again")
      stored!(ctx, "ed-again")
      project_event(view, ctx)

      assert has_element?(view, "#editor-deleted")
      view |> element("#editor-save") |> render_click()
      settle(view)
      refute has_element?(view, "#conflict-keep")
      assert versions(ctx, "ed-again") == 1
    end

    test "deleted while the editor has no unsaved edits redirects as before", ctx do
      stored!(ctx, "ed-clean")
      view = open_editor(ctx, "ed-clean")
      :ok = StoredChanges.delete(ctx.project, ctx.key, "ed-clean")

      :erlang.trace(view.pid, true, [:receive])

      Phoenix.PubSub.broadcast(
        GoodFlows.PubSub,
        ProjectEvents.topic(ctx.project.id),
        {:project_event, ctx.project.id}
      )

      assert_receive {:trace, _pid, :receive, :refresh}, 2_000
      {path, flash} = assert_redirect(view, 2_000)
      assert path == board_path(ctx)
      assert flash["error"] =~ "deleted"
    end

    test "while a save runs the draft takes no edits: read-only text, no file or artifact changes",
         ctx do
      stored!(ctx, "ed-busy")
      view = open_editor(ctx, "ed-busy")
      add_artifact(view, "artifacts/login.png", @png, "image/png")
      save(view)
      assert_push_event(view, "editor:upload", %{push_id: push_id, uploads: [upload]}, 5_000)

      assert has_element?(view, "#draft-text[readonly]")
      assert has_element?(view, "#spec-delta-add[disabled]")
      assert has_element?(view, ~s(#editor-files [data-remove="qa-scenarios.md"][disabled]))
      assert has_element?(view, "#artifact-add[disabled]")

      render_hook(view, "draft_change", %{"path" => "change.md", "text" => "typed during upload"})
      render_hook(view, "add_spec", %{"spec" => %{"capability" => "late"}})
      render_hook(view, "remove_file", %{"file" => "qa-scenarios.md"})
      add_artifact(view, "artifacts/late.png", "late bytes", "image/png")
      render_hook(view, "remove_artifact", %{"path" => "artifacts/login.png"})

      refute has_element?(view, ~s(#editor-files button[phx-value-path="specs/late/spec.md"]))
      assert has_element?(view, ~s(#editor-files button[phx-value-path="qa-scenarios.md"]))
      assert has_element?(view, "#draft-artifacts", "artifacts/login.png")
      refute has_element?(view, "#draft-artifacts", "artifacts/late.png")
      assert draft_text(view) == StoredChangeFixtures.change_md("ed-busy")

      :ok = Fake.put(upload.url, upload.headers, @png)
      render_hook(view, "uploads_finished", %{"push_id" => push_id, "failed" => []})
      settle(view)

      {_change, version} = latest(ctx, "ed-busy")
      assert version.version == 2
      assert version.files == valid_files("ed-busy")
    end

    test "a restored draft cannot add verification.md its base did not have", ctx do
      stored!(ctx, "ed-noverify")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "ed-noverify"))
      {_change, version} = latest(ctx, "ed-noverify")

      render_hook(view, "restore_draft", %{
        "change_uuid" => version.stored_change_id,
        "base_version" => 1,
        "files" =>
          Map.put(
            valid_files("ed-noverify"),
            "verification.md",
            StoredChangeFixtures.verification_md("ed-noverify")
          ),
        "artifacts" => [],
        "selected" => "verification.md"
      })

      assert has_element?(view, "#change-editor")
      refute has_element?(view, ~s(#editor-files button[phx-value-path="verification.md"]))
      refute has_element?(view, "#change-editor[data-dirty=true]")
    end

    test "deleted while disconnected: the rejoining page keeps the draft read-only and refuses save",
         ctx do
      stored!(ctx, "ed-dc")
      {_change, version} = latest(ctx, "ed-dc")
      conn = get(ctx.conn, show_path(ctx, "ed-dc"))
      mine = StoredChangeFixtures.change_md("ed-dc") <> "\nMine.\n"
      :ok = StoredChanges.delete(ctx.project, ctx.key, "ed-dc")

      view = rejoin_with_draft(%{ctx | conn: conn}, "ed-dc", version.stored_change_id, mine)

      assert has_element?(view, "#editor-deleted a[href='#{board_path(ctx)}']")
      assert draft_text(view) == mine
      assert has_element?(view, "#draft-text[readonly]")
      assert has_element?(view, "#change-editor[data-dirty=true]")

      view |> element("#editor-save") |> render_click()
      assert has_element?(view, "#save-error", "deleted")
      refute has_element?(view, "#conflict-keep")
    end

    test "deleted and created again while disconnected counts as deleted", ctx do
      stored!(ctx, "ed-dc2")
      {_change, version} = latest(ctx, "ed-dc2")
      conn = get(ctx.conn, show_path(ctx, "ed-dc2"))
      mine = StoredChangeFixtures.change_md("ed-dc2") <> "\nMine.\n"
      :ok = StoredChanges.delete(ctx.project, ctx.key, "ed-dc2")
      stored!(ctx, "ed-dc2")

      view = rejoin_with_draft(%{ctx | conn: conn}, "ed-dc2", version.stored_change_id, mine)

      assert has_element?(view, "#editor-deleted")
      assert draft_text(view) == mine
      assert has_element?(view, "#draft-text[readonly]")
      view |> element("#editor-save") |> render_click()
      settle(view)
      assert has_element?(view, "#save-error", "deleted")
      refute has_element?(view, "#conflict-keep")
      assert versions(ctx, "ed-dc2") == 1
    end

    test "a page rejoining with no draft after its change was deleted still redirects", ctx do
      stored!(ctx, "ed-dc3")
      conn = get(ctx.conn, show_path(ctx, "ed-dc3"))
      :ok = StoredChanges.delete(ctx.project, ctx.key, "ed-dc3")

      assert {:error, {:live_redirect, %{to: to}}} = live(conn)
      assert to == board_path(ctx)
    end

    test "the draft survives a lost and restored connection", ctx do
      stored!(ctx, "ed-drop")
      view = open_editor(ctx, "ed-drop")
      mine = StoredChangeFixtures.change_md("ed-drop") <> "\nMine.\n"
      type(view, "change.md", mine)
      {_change, version} = latest(ctx, "ed-drop")

      # A new page process, as after a reconnect, gets the browser's copy.
      {:ok, again, _html} = live(ctx.conn, show_path(ctx, "ed-drop"))

      render_hook(again, "restore_draft", %{
        "change_uuid" => version.stored_change_id,
        "base_version" => 1,
        "files" => %{
          "change.md" => mine,
          "qa-scenarios.md" => StoredChangeFixtures.qa_md("ed-drop")
        },
        "artifacts" => [],
        "selected" => "change.md"
      })

      assert has_element?(again, "#change-editor")
      assert draft_text(again) == mine
      assert has_element?(again, "#change-editor[data-dirty=true]")
    end
  end

  describe "History shows versions and moves (QA 7)" do
    test "versions and moves newest first, with the dashboard mark, the mover and change request numbers",
         ctx do
      stored!(ctx, "ed-hist")
      view = open_editor(ctx, "ed-hist")
      type(view, "change.md", StoredChangeFixtures.change_md("ed-hist") <> "\nSaved here.\n")
      save(view)

      api_move!(ctx, "ed-hist", %{
        "to" => "ready_for_agent",
        "version" => 2,
        "note" => "<b>ok</b>"
      })

      {:ok, cr} =
        ChangeRequests.create(ctx.account, ctx.project, ctx.key, %{
          "title" => "Build it",
          "source_branch" => "feat/ed-hist",
          "change_id" => "ed-hist"
        })

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "ed-hist"))

      kinds =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("#history > li")
        |> LazyHTML.attribute("data-kind")

      assert kinds == ["move", "move", "version", "version", "move"]

      assert has_element?(view, "#history-2 [data-role=dashboard]")
      refute has_element?(view, "#history-1 [data-role=dashboard]")
      assert has_element?(view, "#history [data-kind=move] [data-role=note]", "<b>ok</b>")
      refute has_element?(view, "#history [data-role=note] b")
      assert has_element?(view, "#history [data-kind=move] [data-role=mover]", ctx.owner_email)
      assert has_element?(view, "#history [data-kind=move] [data-role=cause]", "change request")

      assert has_element?(
               view,
               "#history [data-kind=move] a[href$='/change-requests/#{cr.number}']"
             )

      assert has_element?(view, "#history [data-kind=move] [data-role=mover]", "server")
    end

    test "a removed member's version gets no dashboard mark", ctx do
      stored!(ctx, "ed-gone")
      view = open_editor(ctx, "ed-gone")
      type(view, "change.md", StoredChangeFixtures.change_md("ed-gone") <> "\nSaved.\n")
      save(view)

      other = account_user_fixture(ctx.account, user_fixture(), :member)
      Repo.update_all(from(v in Version, where: v.version == 2), set: [account_user_id: other.id])
      Repo.delete!(other)

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "ed-gone"))
      refute has_element?(view, "#history-2 [data-role=dashboard]")
    end

    test "History pages versions and moves together 50 at a time", ctx do
      create!(ctx, "ed-many")

      for _i <- 1..30 do
        api_move!(ctx, "ed-many", %{"to" => "abandoned"})
        api_move!(ctx, "ed-many", %{"to" => "backlog"})
      end

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "ed-many"))

      count = fn ->
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("#history > li")
        |> Enum.count()
      end

      assert count.() == 50
      view |> element("#history-load-more") |> render_click()
      assert count.() == 61
      refute has_element?(view, "#history-load-more")
    end
  end

  describe "editing stays fast (QA 8)" do
    @tag timeout: 120_000
    test "add-change-states' change validates, previews and saves within the bars", ctx do
      {:ok, :created, _snapshot} =
        GoodFlows.SpecsSnapshots.upload(ctx.project, ctx.key, %{
          "commit" => ChangeValidationFixture.commit(),
          "archived" => ["add-stored-changes"],
          "files" => ChangeValidationFixture.specs()
        })

      files = ChangeValidationFixture.change("ed-big")
      stored!(ctx, "ed-big", files)
      view = open_editor(ctx, "ed-big")

      timings =
        for i <- 1..5 do
          text = files["change.md"] <> "\nEdit #{i}.\n"

          {preview_us, _} =
            :timer.tc(fn ->
              view
              |> form("#draft-form", %{"path" => "change.md", "text" => text})
              |> render_change()
            end)

          {validate_us, _} = :timer.tc(fn -> settle(view) end)

          {save_us, _} =
            :timer.tc(fn ->
              view |> element("#editor-save") |> render_click()
              settle(view)
            end)

          view |> element("#edit-content") |> render_click()
          {preview_us, validate_us, save_us}
        end

      median = fn list -> list |> Enum.sort() |> Enum.at(2) end
      assert median.(Enum.map(timings, &elem(&1, 0))) < 1_000_000
      assert median.(Enum.map(timings, &elem(&1, 1))) < 1_000_000
      assert median.(Enum.map(timings, &elem(&1, 2))) < 2_000_000
      assert versions(ctx, "ed-big") == 6
    end
  end
end
