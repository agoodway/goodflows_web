defmodule GoodFlowsWeb.StoredChangeOrchestratorLiveTest do
  @moduledoc """
  The approving move of the project's orchestrator on the Changes board and
  a change's page: a change its limit refuses stays where it was, and the
  page stays up and names the policy setting. The signed-in user is a plain
  member, whom `orchestrate!/2` names as the orchestrator. A refusal that
  arrives after its dialog was closed is in `StoredChangeBoardGateLiveTest`.
  """
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query, only: [from: 2]
  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.Accounts.AccountUser
  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Repo
  alias GoodFlows.ReviewPolicies
  alias GoodFlows.StoredChangeFixtures
  alias GoodFlows.StoredChanges

  setup :register_and_log_in_user

  setup %{user: user} do
    account = account_fixture()
    member = account_user_fixture(account, user, :member)
    owner = account_user_fixture(account, user_fixture(), :owner)
    {key, _token} = api_key_fixture(owner, %{type: :private})
    project = project_fixture(account, %{slug: "web"})

    ctx = %{
      user: user,
      account: account,
      member: member,
      owner: owner,
      key: key,
      project: project,
      board: "/dashboard/accounts/#{account.slug}/projects/web/changes"
    }

    orchestrate!(ctx)
    store!(ctx, "risky", "one_way")
    store!(ctx, "plain", "two_way")
    ctx
  end

  defp orchestrate!(ctx, limits \\ %{}) do
    {:ok, :created, _version} =
      ReviewPolicies.write(ctx.project, ctx.owner, ctx.key, %{
        "previous_version" => ReviewPolicies.current(ctx.project).version,
        "policy" => %{
          "format" => "review-policy/1",
          "orchestrator" => Map.put(limits, "user_id", ctx.user.id)
        }
      })
  end

  defp store!(ctx, id, door) do
    StoredChangeFixtures.store_change!(ctx.project, ctx.key, id,
      files: %{
        "change.md" => StoredChangeFixtures.change_md(id, "size: project\ndoor: #{door}\n"),
        "qa-scenarios.md" => StoredChangeFixtures.qa_md(id)
      }
    )
  end

  # Everything a refused move must leave alone.
  defp stored(ctx, id) do
    {:ok, %{change: change}} = StoredChanges.get(ctx.project, id)
    {:ok, %{transitions: moves}} = StoredChanges.list_transitions(ctx.project, id, %{})

    %{
      state: change.state,
      approved_version: change.approved_version,
      rank: change.rank,
      moves: length(moves),
      events: Repo.aggregate(from(e in Event, where: e.project_id == ^ctx.project.id), :count)
    }
  end

  defp open(ctx, path \\ "") do
    {:ok, view, _html} = live(ctx.conn, ctx.board <> path)
    view
  end

  defp confirm(view) do
    view |> form("#move-dialog-form", move: %{note: "Go"}) |> render_submit()
    render_async(view, 5_000)
  end

  defp assert_refused(view, setting) do
    assert has_element?(view, "#move-dialog-error", setting)
    assert has_element?(view, "#move-dialog-error", "ask another member to decide")
    assert has_element?(view, "#move-dialog-confirm:not([disabled])", "Approve version 1")
  end

  test "a change's page refuses a one-way change and approves a two-way one", ctx do
    before = stored(ctx, "risky")
    assert %{state: "backlog", approved_version: nil} = before
    view = open(ctx, "/risky")
    view |> element("#approve") |> render_click()
    confirm(view)

    assert_refused(view, "orchestrator.approve_changes is two_way")
    assert stored(ctx, "risky") == before

    view |> element("#move-dialog-cancel") |> render_click()
    refute has_element?(view, "#move-dialog")
    assert has_element?(view, "#change-state", "Backlog")
    assert has_element?(view, "#no-approval")

    view = open(ctx, "/plain")
    view |> element("#approve") |> render_click()
    confirm(view)

    refute has_element?(view, "#move-dialog")
    assert has_element?(view, "#change-state", "Ready for agent")
    assert %{state: "ready_for_agent", approved_version: 1} = stored(ctx, "plain")
  end

  test "the board's card menu refuses a one-way change and approves a two-way one", ctx do
    before = stored(ctx, "risky")
    view = open(ctx)
    view |> element("#card-risky-move-ready_for_agent") |> render_click()
    confirm(view)

    assert_refused(view, "orchestrator.approve_changes is two_way")
    assert has_element?(view, "#column-backlog-cards #card-risky")
    assert stored(ctx, "risky") == before

    view |> element("#move-dialog-cancel") |> render_click()
    view |> element("#card-plain-move-ready_for_agent") |> render_click()
    confirm(view)

    assert has_element?(view, "#column-ready_for_agent-cards #card-plain")
    assert %{state: "ready_for_agent", approved_version: 1} = stored(ctx, "plain")
  end

  test "a refused drop at a spot in Ready for agent neither moves nor places the card", ctx do
    {:ok, _change} =
      StoredChanges.move(ctx.project, ctx.key, "plain", %{
        "to" => "ready_for_agent",
        "version" => 1
      })

    {:ok, _change} =
      StoredChanges.move(ctx.project, ctx.key, "risky", %{"to" => "ready_for_human"})

    before = stored(ctx, "risky")
    view = open(ctx)

    view
    |> element("#board")
    |> render_hook("drop", %{"id" => "risky", "to" => "ready_for_agent", "before" => "plain"})

    confirm(view)

    assert_refused(view, "orchestrator.approve_changes is two_way")
    assert has_element?(view, "#column-ready_for_human-cards #card-risky")
    assert stored(ctx, "risky") == before
  end

  test "a limit tightened while the dialog is open refuses the move", ctx do
    before = stored(ctx, "plain")
    view = open(ctx, "/plain")
    view |> element("#approve") |> render_click()
    orchestrate!(ctx, %{"approve_changes" => "none"})
    confirm(view)

    assert_refused(view, "orchestrator.approve_changes is none")
    assert %{before | events: before.events + 1} == stored(ctx, "plain")
  end

  test "an orchestrator that became an admin is refused by orchestrator.user_id", ctx do
    orchestrate!(ctx, %{"approve_changes" => "any"})
    Repo.update_all(from(a in AccountUser, where: a.id == ^ctx.member.id), set: [role: :admin])
    before = stored(ctx, "plain")

    for {path, approve} <- [
          {"", "#card-plain-move-ready_for_agent"},
          {"/plain", "#approve"}
        ] do
      view = open(ctx, path)
      view |> element(approve) |> render_click()
      confirm(view)
      assert_refused(view, "orchestrator.user_id")
    end

    assert stored(ctx, "plain") == before
  end

  test "the limit binds no other member and none of the orchestrator's other moves", ctx do
    view = open(ctx)
    view |> element("#card-risky-move-ready_for_human") |> render_click()
    render_async(view, 5_000)
    assert %{state: "ready_for_human"} = stored(ctx, "risky")

    other = user_fixture()
    account_user_fixture(ctx.account, other, :member)
    view = open(%{ctx | conn: log_in_user(build_conn(), other)}, "/risky")
    view |> element("#approve") |> render_click()
    confirm(view)
    assert %{state: "ready_for_agent", approved_version: 1} = stored(ctx, "risky")
  end
end
