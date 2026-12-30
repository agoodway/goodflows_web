defmodule GoodFlowsWeb.StoredChangeBoardLiveTest do
  @moduledoc """
  The Changes board and the dashboard's writes (add-change-board QA 1 to
  9, 11 and 12): the six columns, moves from the card menu, by a drop and
  from the detail page, the approve dialog, board order, inline field
  edits, New change, and the credit of every write to the signed-in
  member with no key.
  """
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query, only: [from: 2]
  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.ChangeTags
  alias GoodFlows.ProjectEvents
  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Repo
  alias GoodFlows.StoredChangeFixtures
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.{Change, Transition}

  setup :register_and_log_in_user

  setup %{user: user} do
    account = account_fixture()
    member = account_user_fixture(account, user, :member)

    owner_user =
      user_fixture(%{email: "pusher-#{System.unique_integer([:positive])}@example.com"})

    owner = account_user_fixture(account, owner_user, :owner)
    {key, _token} = api_key_fixture(owner, %{type: :private})
    {member_key, _token} = api_key_fixture(member, %{type: :private})
    project = project_fixture(account, %{slug: "web"})

    %{
      account: account,
      member: member,
      owner: owner,
      owner_email: owner_user.email,
      email: user.email,
      key: key,
      member_key: member_key,
      project: project
    }
  end

  defp board_path(ctx, query \\ ""),
    do: "/dashboard/accounts/#{ctx.account.slug}/projects/web/changes#{query}"

  defp show_path(ctx, id),
    do: "/dashboard/accounts/#{ctx.account.slug}/projects/web/changes/#{id}"

  defp create!(ctx, id, title \\ nil) do
    {:ok, _change} =
      StoredChanges.create(ctx.project, ctx.key, %{"id" => id, "title" => title || id})

    :ok
  end

  # Pushes a version that validates, with its qa-scenarios.md, by `key`.
  defp push_version!(ctx, id, key \\ nil, files \\ nil) do
    files =
      files ||
        %{
          "change.md" =>
            StoredChangeFixtures.change_md(id) <>
              "\nPush #{System.unique_integer([:positive])}.\n",
          "qa-scenarios.md" => StoredChangeFixtures.qa_md(id)
        }

    {:ok, %{change: change}} = StoredChanges.get(ctx.project, id)

    {:ok, :created, version, _replaced} =
      StoredChanges.push(ctx.project, key || ctx.key, id, %{
        "files" => files,
        "source" => %{"commit" => nil, "branch" => nil, "dirty" => false},
        "base_version" => change.latest_version || 0
      })

    version
  end

  defp tag!(ctx, name, color \\ "blue") do
    {:ok, tag} = ChangeTags.create(ctx.project, ctx.key, %{"name" => name, "color" => color})
    tag
  end

  defp edit!(ctx, id, body) do
    {:ok, change} = StoredChanges.update(ctx.project, ctx.key, id, body)
    change
  end

  defp api_move!(ctx, id, body) do
    {:ok, change} = StoredChanges.move(ctx.project, ctx.key, id, body)
    change
  end

  defp change!(ctx, id) do
    {:ok, %{change: change}} = StoredChanges.get(ctx.project, id)
    change
  end

  defp moves(ctx, id) do
    {:ok, %{transitions: moves}} = StoredChanges.list_transitions(ctx.project, id, %{})
    moves
  end

  defp rank_ids(ctx) do
    {:ok, page} = StoredChanges.list(ctx.project, %{"sort" => "rank", "limit" => "200"})
    Enum.map(page.changes, & &1.change_id)
  end

  defp policy!(ctx, approver) do
    {:ok, :created, _} =
      GoodFlows.ReviewPolicies.write(ctx.project, ctx.owner, ctx.key, %{
        "previous_version" => GoodFlows.ReviewPolicies.current(ctx.project).version,
        "policy" => %{"format" => "review-policy/1", "scenarios" => %{"approver" => approver}}
      })
  end

  defp cr!(ctx, change_id, state) do
    {:ok, cr} =
      ChangeRequests.create(ctx.account, ctx.project, ctx.key, %{
        "title" => "Change #{System.unique_integer([:positive])}",
        "source_branch" => "feat/#{System.unique_integer([:positive])}"
      })

    Repo.update_all(from(c in ChangeRequest, where: c.id == ^cr.id),
      set: [state: state, change_id: change_id]
    )

    cr
  end

  defp card_ids(view, state) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#column-#{state}-cards > [data-change-id]")
    |> LazyHTML.attribute("data-change-id")
  end

  defp text(view, selector) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(selector)
    |> LazyHTML.text()
  end

  defp drop(view, params), do: view |> element("#board") |> render_hook("drop", params)

  defp project_event(view, ctx) do
    :erlang.trace(view.pid, true, [:receive])

    Phoenix.PubSub.broadcast(
      GoodFlows.PubSub,
      ProjectEvents.topic(ctx.project.id),
      {:project_event, ctx.project.id}
    )

    assert_receive {:trace, _pid, :receive, :refresh}, 2_000
    :erlang.trace(view.pid, false, [:receive])
  end

  # Runs `move` once, right after `view` reads its Backlog column and before
  # it reads the next one.
  defp move_after_backlog_read(view, move) do
    id = "board-read-#{System.unique_integer([:positive])}"
    config = %{id: id, test: self(), view: view.pid, move: move}
    :ok = :telemetry.attach(id, [:good_flows, :repo, :query], &__MODULE__.query_sent/4, config)
    on_exit(fn -> :telemetry.detach(id) end)
  end

  def query_sent(_event, _measurements, %{source: "stored_changes", params: params}, config) do
    if self() == config.view and Enum.any?(params, &(&1 in ["backlog", ["backlog"]])) do
      :telemetry.detach(config.id)
      config.move.()
      send(config.test, :moved_between_reads)
    end
  end

  def query_sent(_event, _measurements, _metadata, _config), do: :ok

  # b-one: no version, title <b>bold</b>, tag ui. b-two: a valid version,
  # assigned to the signed-in member, high. b-gone: abandoned.
  defp setup_b!(ctx) do
    create!(ctx, "b-one", "<b>bold</b>")
    create!(ctx, "b-two")
    push_version!(ctx, "b-two")
    create!(ctx, "b-gone")
    api_move!(ctx, "b-gone", %{"to" => "abandoned"})
    tag!(ctx, "ui", "purple")
    edit!(ctx, "b-one", %{"tags" => ["ui"]})
    edit!(ctx, "b-two", %{"assignee" => ctx.email, "priority" => "high"})
    :ok
  end

  describe "the board (QA 1)" do
    test "a project with no changes shows the list's empty state with New change", ctx do
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))
      assert has_element?(view, "#changes-empty")
      assert has_element?(view, "#changes-empty-new-change")
      refute has_element?(view, "#board")
    end

    test "six columns hold the changes; cards show their fields as plain text", ctx do
      setup_b!(ctx)
      cr = cr!(ctx, "b-two", "draft")
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))

      for state <- ~w(backlog ready_for_human ready_for_agent in_progress in_review done),
          do: assert(has_element?(view, "#column-#{state}"))

      refute has_element?(view, "#column-abandoned")
      assert card_ids(view, "backlog") == ~w(b-one b-two)
      refute has_element?(view, "#column-backlog.board-column-rail")
      assert has_element?(view, "#column-done.board-column-rail", "Done")
      refute has_element?(view, "#card-b-gone")

      assert text(view, "#card-b-one-title") =~ "<b>bold</b>"
      assert has_element?(view, "#card-b-one-tags .change-tag[data-color='purple']", "ui")
      assert has_element?(view, "#card-b-one-validity.sr-only", "Not validated")
      assert has_element?(view, "#card-b-one-assignee.sr-only", "Unassigned")
      assert has_element?(view, "#card-b-one-priority.sr-only", "None")
      assert has_element?(view, "#card-b-one", "No content yet")
      assert has_element?(view, "#card-b-two-assignee", ctx.email)
      assert has_element?(view, "#card-b-two-priority", "High")
      assert has_element?(view, "#card-b-two-validity", "Valid")
      assert has_element?(view, "#card-b-two-cr-#{cr.number}", "##{cr.number}")
      assert has_element?(view, "a#card-b-two-link[href='#{show_path(ctx, "b-two")}']")
      assert has_element?(view, "button#card-b-two-copy[data-copy-value='b-two']")
      refute has_element?(view, "a button")
    end

    test "?view=list shows the list; the board takes the filters in the URL", ctx do
      setup_b!(ctx)
      {:ok, list, _html} = live(ctx.conn, board_path(ctx, "?view=list"))
      assert has_element?(list, "#changes-row-b-one")
      assert has_element?(list, "button#change-copy-b-one[data-copy-value='b-one']")
      refute has_element?(list, "a button")
      refute has_element?(list, "#board")

      {:ok, view, _html} = live(ctx.conn, board_path(ctx, "?tag=ui"))
      assert card_ids(view, "backlog") == ~w(b-one)

      {:ok, view, _html} = live(ctx.conn, board_path(ctx, "?priority=urgent"))
      assert has_element?(view, "#column-backlog")
      assert card_ids(view, "backlog") == []
      assert has_element?(view, "#board-filter-empty", "Urgent")
      refute has_element?(view, ".board-column-rail")

      {:ok, view, _html} = live(ctx.conn, board_path(ctx, "?view=other"))
      assert has_element?(view, "#board")
    end

    test "each column shows 50 cards with Load more", ctx do
      for i <- 1..51, do: create!(ctx, "c-#{String.pad_leading("#{i}", 2, "0")}")
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))
      assert length(card_ids(view, "backlog")) == 50
      view |> element("#column-backlog-more") |> render_click()
      assert length(card_ids(view, "backlog")) == 51
      refute has_element?(view, "#column-backlog-more")
    end

    test "Done shows the changes most recently moved into done first", ctx do
      for id <- ~w(d-old d-new d-mid), do: create!(ctx, id)
      now = DateTime.utc_now()

      for {id, ago} <- [{"d-old", 300}, {"d-new", 10}, {"d-mid", 100}] do
        Repo.update_all(
          from(c in Change, where: c.project_id == ^ctx.project.id and c.change_id == ^id),
          set: [state: "done"]
        )

        Repo.update_all(
          from(c in Change, where: c.project_id == ^ctx.project.id and c.change_id == ^id),
          set: [done_at: DateTime.add(now, -ago, :second)]
        )
      end

      {:ok, view, _html} = live(ctx.conn, board_path(ctx))
      assert card_ids(view, "done") == ~w(d-new d-mid d-old)
      refute has_element?(view, "#card-d-new-up")
      refute has_element?(view, "#card-d-new-down")

      rank_before = change!(ctx, "d-old").rank
      drop(view, %{"id" => "d-old", "to" => "done", "before" => "d-new"})
      assert card_ids(view, "done") == ~w(d-new d-mid d-old)
      assert has_element?(view, "#flash-error", "can't be reordered")
      assert change!(ctx, "d-old").rank == rank_before
      assert events(ctx, "change_updated") == []
    end
  end

  describe "moving changes (QA 2)" do
    setup ctx do
      setup_b!(ctx)
      ctx
    end

    test "Move to offers only the moves the server allows; a menu move is made", ctx do
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))

      for to <- ~w(ready_for_human ready_for_agent abandoned),
          do: assert(has_element?(view, "#card-b-two-move-#{to}"))

      for to <- ~w(in_progress in_review done backlog),
          do: refute(has_element?(view, "#card-b-two-move-#{to}"))

      refute has_element?(view, "#card-b-one-move-ready_for_human")
      refute has_element?(view, "#card-b-one-move-ready_for_agent")

      view |> element("#card-b-two-move-ready_for_human") |> render_click()
      render_async(view)
      assert change!(ctx, "b-two").state == "ready_for_human"
      assert card_ids(view, "ready_for_human") == ~w(b-two)
      assert_push_event view, "focus_card", %{id: "b-two"}
    end

    test "a change moved while the board reads its columns shows once", ctx do
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))

      move_after_backlog_read(view, fn ->
        api_move!(ctx, "b-two", %{"to" => "ready_for_human"})
      end)

      project_event(view, ctx)
      assert card_ids(view, "backlog") == ~w(b-one)
      assert card_ids(view, "ready_for_human") == ~w(b-two)
      assert_received :moved_between_reads
      refute has_element?(view, "#card-b-one-down")
    end

    test "a move event naming a move Move to does not offer sends nothing", ctx do
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))
      count = length(moves(ctx, "b-two"))

      for {to, message} <- [
            {"in_progress", "Change requests drive"},
            {"backlog", "pick a move its menu offers"}
          ] do
        render_hook(view, "move", %{"id" => "b-two", "to" => to})
        assert has_element?(view, "#flash-error", message)
        refute has_element?(view, "#move-dialog")
      end

      render_hook(view, "move", %{"id" => "b-one", "to" => "ready_for_agent"})
      assert has_element?(view, "#flash-error", "no content yet")
      refute has_element?(view, "#move-dialog")
      render_async(view)
      assert {change!(ctx, "b-two").state, change!(ctx, "b-one").state} == {"backlog", "backlog"}
      assert length(moves(ctx, "b-two")) == count
    end

    test "a drop into a change request column sends nothing", ctx do
      api_move!(ctx, "b-two", %{"to" => "ready_for_human"})
      count = length(moves(ctx, "b-two"))
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))

      drop(view, %{"id" => "b-two", "to" => "in_review"})
      assert has_element?(view, "#flash-error", "Change requests drive")
      assert card_ids(view, "ready_for_human") == ~w(b-two)
      assert length(moves(ctx, "b-two")) == count
    end

    test "a drop out of a change request column sends nothing", ctx do
      Repo.update_all(
        from(c in Change, where: c.project_id == ^ctx.project.id and c.change_id == "b-two"),
        set: [state: "in_progress"]
      )

      count = length(moves(ctx, "b-two"))
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))

      drop(view, %{"id" => "b-two", "to" => "backlog", "before" => "b-one"})

      assert has_element?(
               view,
               "#flash-error",
               "b-two is in In progress, so it was not moved: change requests drive In " <>
                 "progress, In review and Done. To take it out, close its change request, " <>
                 "then abandon it from its menu."
             )

      refute has_element?(view, "#move-dialog")
      assert card_ids(view, "in_progress") == ~w(b-two)
      assert change!(ctx, "b-two").state == "in_progress"
      assert length(moves(ctx, "b-two")) == count
    end

    test "a drag of a change with no version into Ready for human sends nothing", ctx do
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))
      drop(view, %{"id" => "b-one", "to" => "ready_for_human"})
      assert has_element?(view, "#flash-error", "no content yet")
      assert change!(ctx, "b-one").state == "backlog"
      assert length(moves(ctx, "b-one")) == 1

      drop(view, %{"id" => "b-one", "to" => "ready_for_agent"})
      assert has_element?(view, "#flash-error", "no content yet")
      refute has_element?(view, "#move-dialog")
      assert change!(ctx, "b-one").state == "backlog"
      assert length(moves(ctx, "b-one")) == 1
    end

    test "sending back from Ready for agent takes a note and moves only on confirm", ctx do
      api_move!(ctx, "b-two", %{"to" => "ready_for_agent", "version" => 1})
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))

      view |> element("#card-b-two-move-ready_for_human") |> render_click()
      assert has_element?(view, "#move-dialog")
      assert change!(ctx, "b-two").state == "ready_for_agent"

      view |> form("#move-dialog-form", move: %{note: "needs another look"}) |> render_submit()
      render_async(view)

      [newest | _] = moves(ctx, "b-two")

      assert {newest.from_state, newest.to_state, newest.note} ==
               {"ready_for_agent", "ready_for_human", "needs another look"}

      assert change!(ctx, "b-two").approved_version == nil
      refute has_element?(view, "#move-dialog")
    end

    test "abandon and restore from the detail page, each with a note", ctx do
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "b-two"))
      view |> element("#move-abandoned") |> render_click()
      view |> form("#move-dialog-form", move: %{note: "not now"}) |> render_submit()
      render_async(view)
      assert change!(ctx, "b-two").state == "abandoned"

      {:ok, board, _html} = live(ctx.conn, board_path(ctx))
      refute has_element?(board, "#card-b-two")

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "b-two"))
      refute has_element?(view, "#move-abandoned")
      view |> element("#move-backlog") |> render_click()
      view |> form("#move-dialog-form", move: %{note: ""}) |> render_submit()
      render_async(view)
      assert change!(ctx, "b-two").state == "backlog"

      [restore, abandon | _] = moves(ctx, "b-two")
      assert {abandon.to_state, abandon.cause, abandon.note} == {"abandoned", "person", "not now"}
      assert {restore.to_state, restore.cause, restore.note} == {"backlog", "person", nil}
    end

    test "no Abandon while a change request is draft or open", ctx do
      cr!(ctx, "b-two", "open")
      cr!(ctx, "b-one", "draft")
      create!(ctx, "b-three")
      cr!(ctx, "b-three", "closed")
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))
      refute has_element?(view, "#card-b-two-move-abandoned")
      refute has_element?(view, "#card-b-one-move-abandoned")
      assert has_element?(view, "#card-b-three-move-abandoned")
    end

    test "a refused move changes nothing and says which rule refused it", ctx do
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))
      view |> element("#card-b-one-move-abandoned") |> render_click()
      cr!(ctx, "b-one", "open")
      view |> form("#move-dialog-form", move: %{note: ""}) |> render_submit()
      render_async(view)
      assert change!(ctx, "b-one").state == "backlog"
      assert has_element?(view, "#move-dialog-error", "still work on b-one")
    end
  end

  describe "approving (QA 3)" do
    setup ctx do
      policy!(ctx, "other_member")
      create!(ctx, "ap")
      push_version!(ctx, "ap")
      ctx
    end

    test "the dialog names the version and asks again after a newer push", ctx do
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))
      drop(view, %{"id" => "ap", "to" => "ready_for_agent"})
      assert has_element?(view, "#move-dialog-version", "1")
      assert has_element?(view, "#move-dialog-validity", "Valid")
      assert change!(ctx, "ap").state == "backlog"

      push_version!(ctx, "ap")
      view |> form("#move-dialog-form", move: %{note: ""}) |> render_submit()
      render_async(view)
      assert has_element?(view, "#move-dialog-version", "2")
      assert has_element?(view, "#move-dialog-error")
      assert %{state: "backlog", approved_version: nil} = change!(ctx, "ap")

      view |> form("#move-dialog-form", move: %{note: ""}) |> render_submit()
      render_async(view)
      assert %{state: "ready_for_agent", approved_version: 2} = change!(ctx, "ap")
      [approval | _] = moves(ctx, "ap")
      assert {approval.account_user_id, approval.api_key_id} == {ctx.member.id, nil}
      assert card_ids(view, "ready_for_agent") == ~w(ap)
    end

    test "the approver policy refusing the member keeps the change and says why", ctx do
      create!(ctx, "ap-own")
      push_version!(ctx, "ap-own", ctx.member_key)
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "ap-own"))
      view |> element("#approve") |> render_click()
      assert has_element?(view, "#move-dialog-version", "1")
      view |> form("#move-dialog-form", move: %{note: ""}) |> render_submit()
      render_async(view)
      assert has_element?(view, "#move-dialog-error", "approver")
      assert change!(ctx, "ap-own").state == "backlog"
    end

    test "an invalid version shows invalid and the refusal says why", ctx do
      create!(ctx, "ap-bad")

      push_version!(ctx, "ap-bad", nil, %{
        "change.md" => "---\nformat: goodflows-change/2\nid: ap-bad\n---\n",
        "qa-scenarios.md" => StoredChangeFixtures.qa_md("ap-bad")
      })

      {:ok, view, _html} = live(ctx.conn, board_path(ctx))
      view |> element("#card-ap-bad-move-ready_for_agent") |> render_click()
      assert has_element?(view, "#move-dialog-validity", "Invalid")
      view |> form("#move-dialog-form", move: %{note: ""}) |> render_submit()
      render_async(view)
      assert has_element?(view, "#move-dialog-error", "does not validate")
      assert change!(ctx, "ap-bad").state == "backlog"
    end

    test "a detail page showing an older version offers no Approve", ctx do
      push_version!(ctx, "ap")
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "ap") <> "?version=1")
      refute has_element?(view, "#approve")
      refute has_element?(view, "#move-ready_for_agent")
      assert has_element?(view, "#approve-latest")

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "ap"))
      assert has_element?(view, "#approve")
    end
  end

  describe "ordering (QA 4, 11)" do
    setup ctx do
      for id <- ~w(o-1 o-2 o-3), do: create!(ctx, id)
      ctx
    end

    test "Move up, a drop and a filtered drop place the card", ctx do
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))
      assert card_ids(view, "backlog") == ~w(o-1 o-2 o-3)
      refute has_element?(view, "#card-o-1-up")
      refute has_element?(view, "#card-o-3-down")

      view |> element("#card-o-3-up") |> render_click()
      view |> element("#card-o-3-up") |> render_click()
      assert card_ids(view, "backlog") == ~w(o-3 o-1 o-2)
      assert rank_ids(ctx) == ~w(o-3 o-1 o-2)

      drop(view, %{"id" => "o-2", "to" => "backlog", "before" => "o-3"})
      assert card_ids(view, "backlog") == ~w(o-2 o-3 o-1)

      view |> element("#card-o-2-down") |> render_click()
      assert rank_ids(ctx) == ~w(o-3 o-2 o-1)

      tag!(ctx, "ord")
      for id <- ~w(o-1 o-2), do: edit!(ctx, id, %{"tags" => ["ord"]})
      {:ok, view, _html} = live(ctx.conn, board_path(ctx, "?tag=ord"))
      assert card_ids(view, "backlog") == ~w(o-2 o-1)
      drop(view, %{"id" => "o-1", "to" => "backlog", "before" => "o-2"})
      ranked = rank_ids(ctx)

      assert Enum.find_index(ranked, &(&1 == "o-1")) + 1 ==
               Enum.find_index(ranked, &(&1 == "o-2"))
    end

    test "the detail page offers Move up and Move down in its column, not in Done", ctx do
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "o-1"))
      refute has_element?(view, "#move-up")
      view |> element("#move-down") |> render_click()
      assert rank_ids(ctx) == ~w(o-2 o-1 o-3)
      [placed | _] = events(ctx, "change_updated")
      assert {placed.actor_membership_id, placed.actor_channel} == {ctx.member.id, "dashboard"}

      view |> element("#move-up") |> render_click()
      assert rank_ids(ctx) == ~w(o-1 o-2 o-3)
      refute has_element?(view, "#move-up")

      Repo.update_all(
        from(c in Change, where: c.project_id == ^ctx.project.id and c.change_id == "o-2"),
        set: [state: "done"]
      )

      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "o-2"))
      refute has_element?(view, "#move-up")
      refute has_element?(view, "#move-down")
    end

    test "a drop into another column at a spot sends the move, then the placement", ctx do
      create!(ctx, "b-two")
      push_version!(ctx, "b-two")
      push_version!(ctx, "o-1")
      api_move!(ctx, "b-two", %{"to" => "ready_for_human"})
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))

      drop(view, %{"id" => "o-1", "to" => "ready_for_human", "before" => "b-two"})
      render_async(view)
      assert card_ids(view, "ready_for_human") == ~w(o-1 b-two)
      assert [%{to_state: "ready_for_human"} | _] = moves(ctx, "o-1")
      assert [%{type: "change_updated"} | _] = events(ctx, "change_updated")
    end

    test "a placement refused after the move keeps the move and the old order", ctx do
      push_version!(ctx, "o-2")
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))
      rank_before = change!(ctx, "o-2").rank

      drop(view, %{"id" => "o-2", "to" => "ready_for_human", "before" => "no-such"})
      render_async(view)
      assert change!(ctx, "o-2").state == "ready_for_human"
      assert change!(ctx, "o-2").rank == rank_before
      assert has_element?(view, "#flash-error", "could not be placed")
    end
  end

  defp events(ctx, type) do
    Repo.all(
      from e in Event,
        where: e.project_id == ^ctx.project.id and e.type == ^type,
        order_by: [desc: e.id]
    )
  end

  describe "the edit dialog (QA 5)" do
    setup ctx do
      for id <- ~w(o-1 o-2), do: create!(ctx, id)
      %{ord: tag!(ctx, "ord", "green"), ui: tag!(ctx, "ui", "purple")}
    end

    defp open_edit(ctx, id) do
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))
      view |> element("#card-#{id}-edit") |> render_click()
      view
    end

    defp draft_edit(view, fields), do: view |> form("#edit-form", edit: fields) |> render_change()
    defp save_edit(view, fields), do: view |> form("#edit-form", edit: fields) |> render_submit()

    defp picked?(view, tag), do: has_element?(view, "#edit-tag-#{tag.id}[checked]")
    defp tag_names(ctx, id), do: change!(ctx, id).tags |> Enum.map(& &1.name) |> Enum.sort()

    test "one save stores every changed field, closes the dialog and updates the card", ctx do
      view = open_edit(ctx, "o-2")

      save_edit(view, %{
        title: "Ordering two",
        description: "Why we do it",
        assignee: ctx.owner_email,
        priority: "urgent",
        tags: [ctx.ord.id]
      })

      change = change!(ctx, "o-2")

      assert {change.title, change.description, change.assignee.user.email, change.priority} ==
               {"Ordering two", "Why we do it", ctx.owner_email, :urgent}

      assert tag_names(ctx, "o-2") == ["ord"]
      assert [_one_edit] = events(ctx, "change_updated")
      refute has_element?(view, "#edit-dialog")
      assert has_element?(view, "#card-o-2-title", "Ordering two")
      assert has_element?(view, "#card-o-2-priority", "Urgent")

      view |> element("#card-o-2-edit") |> render_click()
      save_edit(view, %{description: "", assignee: "", tags: []})
      assert %{description: nil, assignee: nil, tags: []} = change!(ctx, "o-2")
    end

    test "a save sends only the fields the member changed", ctx do
      edit!(ctx, "o-2", %{"description" => "Line one\nLine two"})
      view = open_edit(ctx, "o-2")

      edit!(ctx, "o-2", %{
        "title" => "Renamed elsewhere",
        "description" => "Rewritten elsewhere",
        "assignee" => ctx.owner_email,
        "tags" => ["ui"]
      })

      save_edit(view, %{priority: "high", description: "Line one\r\nLine two"})

      change = change!(ctx, "o-2")

      assert {change.title, change.description, change.assignee.user.email, change.priority} ==
               {"Renamed elsewhere", "Rewritten elsewhere", ctx.owner_email, :high}

      assert tag_names(ctx, "o-2") == ["ui"]
    end

    test "a save with nothing changed closes the dialog and writes nothing", ctx do
      view = open_edit(ctx, "o-2")
      edit!(ctx, "o-2", %{"title" => "Renamed elsewhere"})
      view |> element("#edit-form") |> render_submit()

      refute has_element?(view, "#edit-dialog")
      assert change!(ctx, "o-2").title == "Renamed elsewhere"
      assert [_the_other_edit] = events(ctx, "change_updated")
    end

    test "a refusal keeps the dialog with everything typed and shows each error on its field",
         ctx do
      view = open_edit(ctx, "o-2")
      too_long = String.duplicate("a", 4_001)
      save_edit(view, %{title: "  ", description: too_long, priority: "high", tags: [ctx.ui.id]})

      assert has_element?(view, "#edit-title-error-0", "can't be blank")
      assert has_element?(view, "#edit-description-error-0", "at most 4000 characters")
      assert has_element?(view, "#edit-description", too_long)
      assert has_element?(view, "#edit-priority option[value=high][selected]")
      assert picked?(view, ctx.ui)
      assert %{title: "o-2", priority: :none, tags: []} = change!(ctx, "o-2")

      draft_edit(view, %{title: "Fixed"})
      refute has_element?(view, "#edit-title-error-0")
      assert has_element?(view, "#edit-description-error-0")
    end

    test "a member removed meanwhile is refused on the assignee field", ctx do
      view = open_edit(ctx, "o-2")
      Repo.delete!(ctx.owner)
      save_edit(view, %{title: "Kept", assignee: ctx.owner_email})

      assert has_element?(view, "#edit-assignee-error-0", "no longer a member")
      assert has_element?(view, "#edit-title[value=Kept]")
      assert change!(ctx, "o-2").title == "o-2"
    end

    test "more tags than a change may carry are refused on the tags", ctx do
      ids = for n <- 1..21, do: tag!(ctx, "tag-#{n}").id
      view = open_edit(ctx, "o-2")
      save_edit(view, %{tags: ids})

      assert has_element?(view, "#tag-picker-error", "at most 20 tags")
      assert tag_names(ctx, "o-2") == []
    end

    test "a change deleted meanwhile is said to be, with nothing saved", ctx do
      view = open_edit(ctx, "o-2")
      :ok = StoredChanges.delete(ctx.project, ctx.key, "o-2")
      save_edit(view, %{title: "Too late"})
      assert has_element?(view, "#edit-dialog-error", "was deleted, so nothing was saved")
    end

    test "text being written survives a refresh and creating a tag", ctx do
      view = open_edit(ctx, "o-2")
      draft_edit(view, %{title: "Half a ti", description: "Why we do it"})

      send(view.pid, :refresh)
      view |> element("#tag-picker-new") |> render_click()
      view |> form("#tag-picker-new-form", new_tag: %{name: "fresh"}) |> render_submit()

      assert has_element?(view, "#edit-title[value='Half a ti']")
      assert has_element?(view, "#edit-description", "Why we do it")
      assert %{title: "o-2", description: nil} = change!(ctx, "o-2")
    end

    test "a new tag is created at once and picked, but only a save puts it on the change", ctx do
      view = open_edit(ctx, "o-2")
      refute has_element?(view, "#tag-picker-new-name")
      view |> element("#tag-picker-new") |> render_click()

      view |> form("#tag-picker-new-form", new_tag: %{name: "a,b"}) |> render_submit()
      assert has_element?(view, "#tag-picker-new-name-error-0")

      view |> form("#tag-picker-new-form", new_tag: %{name: "fresh"}) |> render_submit()
      fresh = Enum.find(ChangeTags.list(ctx.project), &(&1.name == "fresh"))
      assert picked?(view, fresh)
      assert tag_names(ctx, "o-2") == []

      view |> element("#edit-form") |> render_submit()
      assert tag_names(ctx, "o-2") == ["fresh"]
    end

    test "a new tag named like an existing one, ignoring case, picks that one", ctx do
      view = open_edit(ctx, "o-2")
      view |> element("#tag-picker-new") |> render_click()
      view |> form("#tag-picker-new-form", new_tag: %{name: " ORD "}) |> render_submit()

      assert picked?(view, ctx.ord)
      assert length(ChangeTags.list(ctx.project)) == 2
    end

    test "a tag the server finds deleted is dropped, the rest is saved and the page names it",
         ctx do
      view = open_edit(ctx, "o-2")
      :ok = ChangeTags.delete(ctx.project, ctx.key, "ui")
      save_edit(view, %{title: "Two", tags: [ctx.ord.id, ctx.ui.id]})

      assert change!(ctx, "o-2").title == "Two"
      assert tag_names(ctx, "o-2") == ["ord"]
      refute has_element?(view, "#edit-dialog")
      assert has_element?(view, "#flash-info", "ui was deleted meanwhile")
    end

    test "a deleted tag that was the only edit closes the dialog, named, with nothing written",
         ctx do
      view = open_edit(ctx, "o-2")
      :ok = ChangeTags.delete(ctx.project, ctx.key, "ui")
      save_edit(view, %{tags: [ctx.ui.id]})

      refute has_element?(view, "#edit-dialog")
      assert has_element?(view, "#flash-info", "ui was deleted meanwhile")
      assert events(ctx, "change_updated") == []
    end

    test "a picked tag deleted before a refresh is unpicked and named, then saved without",
         ctx do
      view = open_edit(ctx, "o-2")
      draft_edit(view, %{tags: [ctx.ord.id, ctx.ui.id]})

      :ok = ChangeTags.delete(ctx.project, ctx.key, "ui")
      send(view.pid, :refresh)
      assert has_element?(view, "#tag-picker-message", "ui was deleted meanwhile")
      refute has_element?(view, "#edit-tag-#{ctx.ui.id}")
      assert picked?(view, ctx.ord)

      view |> element("#edit-form") |> render_submit()
      assert tag_names(ctx, "o-2") == ["ord"]
    end

    test "a picked tag renamed meanwhile stays picked, whether a refresh or a save finds it",
         ctx do
      {:ok, view, _html} = live(ctx.conn, show_path(ctx, "o-1"))
      view |> element("#edit-change") |> render_click()
      draft_edit(view, %{tags: [ctx.ord.id, ctx.ui.id]})

      {:ok, _tag} = ChangeTags.update(ctx.project, ctx.key, "ui", %{"name" => "interface"})
      send(view.pid, :refresh)
      assert has_element?(view, "#tag-picker label", "interface")
      assert picked?(view, ctx.ui)

      {:ok, _tag} = ChangeTags.update(ctx.project, ctx.key, "ord", %{"name" => "ordered"})
      view |> element("#edit-form") |> render_submit()
      assert tag_names(ctx, "o-1") == ~w(interface ordered)
      refute has_element?(view, "#flash-info")
    end
  end

  describe "New change (QA 7)" do
    test "refusals show on the id field; a created change opens in Backlog", ctx do
      create!(ctx, "b-one")
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))
      view |> element("#new-change") |> render_click()

      view
      |> form("#new-change-form", change: %{id: "Bad Id", title: "Bad"})
      |> render_submit()

      assert has_element?(view, "#change_id-error-0", "doesn't follow the rule above")
      assert {:error, :not_found} = StoredChanges.get(ctx.project, "Bad Id")

      view
      |> form("#new-change-form",
        change: %{id: "b-one", title: "Again", description: "Kept <b>text</b>\nLine two"}
      )
      |> render_submit()

      assert has_element?(view, "#change_id-error-0", "already has a change b-one")
      assert has_element?(view, "#new-change-form textarea", "Kept <b>text</b>")

      assert {:error, {:live_redirect, %{to: to}}} =
               view
               |> form("#new-change-form", change: %{id: "from-ui", title: "Made in the browser"})
               |> render_submit()

      assert to == show_path(ctx, "from-ui")
      assert %{state: "backlog", title: "Made in the browser"} = change!(ctx, "from-ui")

      {:ok, show, _html} = live(ctx.conn, to)
      assert has_element?(show, "#change-description", ~r/^Kept <b>text<\/b>\s+Line two$/)
      refute has_element?(show, "#change-description b")

      {:ok, list, _html} = live(ctx.conn, board_path(ctx, "?view=list"))
      assert has_element?(list, "#new-change")
    end

    test "no page offers to delete a change", ctx do
      create!(ctx, "b-one")

      for path <- [board_path(ctx), board_path(ctx, "?view=list"), show_path(ctx, "b-one")] do
        {:ok, view, _html} = live(ctx.conn, path)
        refute delete_control?(view), path
        opener = if path =~ "b-one", do: "#edit-change", else: "#new-change"
        view |> element(opener) |> render_click()
        refute delete_control?(view), path
      end
    end
  end

  # A control outside the filter bar whose text or server event deletes.
  defp delete_control?(view) do
    document = view |> render() |> LazyHTML.from_fragment()
    filter = LazyHTML.query(document, "#changes-filter [phx-click], #changes-filter button")

    controls =
      LazyHTML.query(document, "button, a, [phx-click], [phx-submit]")
      |> Enum.reject(fn control -> Enum.any?(filter, &(&1 == control)) end)

    Enum.any?(controls, fn control ->
      events =
        LazyHTML.attribute(control, "phx-click") ++ LazyHTML.attribute(control, "phx-submit")

      LazyHTML.text(control) =~ ~r/\bdelete\b/i or Enum.any?(events, &(&1 =~ ~r/delete/i))
    end)
  end

  describe "a plain member's writes (QA 8, 12)" do
    test "are credited to the membership with no key and channel dashboard", ctx do
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))
      view |> element("#changes-empty-new-change") |> render_click()

      {:error, {:live_redirect, _}} =
        view
        |> form("#new-change-form", change: %{id: "g-one", title: "G one"})
        |> render_submit()

      {:ok, view, _html} = live(ctx.conn, board_path(ctx))
      view |> element("#card-g-one-move-abandoned") |> render_click()
      view |> form("#move-dialog-form", move: %{note: "dropped"}) |> render_submit()
      render_async(view)

      assert [abandon, create] = moves(ctx, "g-one")

      for move <- [abandon, create],
          do: assert({move.account_user_id, move.api_key_id} == {ctx.member.id, nil})

      assert abandon.note == "dropped"

      for type <- ~w(change_created change_state_changed) do
        [event | _] = events(ctx, type)

        assert {event.actor_membership_id, event.actor_key_id, event.actor_channel} ==
                 {ctx.member.id, nil, "dashboard"}
      end
    end

    test "a removed member's write does nothing and goes to their accounts page", ctx do
      create!(ctx, "g-one")
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))
      Repo.delete!(ctx.member)

      view |> element("#card-g-one-move-abandoned") |> render_click()

      assert {:error, {:redirect, %{to: "/dashboard"}}} =
               view |> form("#move-dialog-form", move: %{note: ""}) |> render_submit()

      assert change!(ctx, "g-one").state == "backlog"
      assert Repo.aggregate(from(t in Transition, where: t.to_state == "abandoned"), :count) == 0
    end

    test "a removed member's field edit does nothing and goes to their accounts page", ctx do
      create!(ctx, "g-one")
      {:ok, view, _html} = live(ctx.conn, board_path(ctx))
      view |> element("#card-g-one-edit") |> render_click()
      Repo.delete!(ctx.member)

      assert {:error, {:redirect, %{to: "/dashboard"}}} =
               view |> form("#edit-form", edit: %{title: "Not mine"}) |> render_submit()

      assert change!(ctx, "g-one").title == "g-one"
    end
  end

  describe "live updates and redirects (QA 9)" do
    test "a move elsewhere leaves the open board, which keeps its filter, loaded cards and picks",
         ctx do
      ids = for i <- 1..53, do: "c-#{String.pad_leading("#{i}", 2, "0")}"
      for id <- ids, do: create!(ctx, id)
      edit!(ctx, "c-01", %{"priority" => "high"})
      tag!(ctx, "ord")
      {:ok, view, _html} = live(ctx.conn, board_path(ctx, "?priority=none"))
      refute has_element?(view, "#card-c-01")
      view |> element("#column-backlog-more") |> render_click()
      assert length(card_ids(view, "backlog")) == 52

      view |> element("#card-c-02-edit") |> render_click()
      [ord] = ChangeTags.list(ctx.project)
      view |> form("#edit-form", edit: %{tags: [ord.id]}) |> render_change()

      api_move!(ctx, "c-53", %{"to" => "abandoned"})
      push_version!(ctx, "c-03")
      project_event(view, ctx)

      assert card_ids(view, "backlog") == ids -- ~w(c-01 c-53)
      refute has_element?(view, "#card-c-01")
      assert has_element?(view, "#edit-tag-#{ord.id}[checked]")
      refute_patched(view)
    end
  end
end
