defmodule GoodFlowsWeb.StoredChangeBoardGateLiveTest do
  @moduledoc """
  The board while a gated move waits on the server or its validation can
  not finish (add-change-board, D28). The validator is an application
  setting, so these run alone.
  """
  use GoodFlowsWeb.ConnCase, async: false

  import ExUnit.CaptureLog
  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.ReviewPolicies
  alias GoodFlows.StoredChangeFixtures
  alias GoodFlows.StoredChanges

  # Tells the test it is validating, then waits for the test to send `:go`
  # (validate) or `:crash`, so the move stays pending as long as the test
  # needs.
  defmodule Gated do
    alias GoodFlows.StoredChanges.Validator

    def check(input) do
      send(:persistent_term.get({__MODULE__, :test}), {:validating, self()})

      receive do
        :go -> Validator.check(input)
        :crash -> raise "validator bug"
      after
        10_000 -> raise "the test never released the validator"
      end
    end
  end

  defmodule Crashing do
    def check(_input), do: raise("validator bug")
  end

  setup :register_and_log_in_user

  setup %{user: user} do
    :persistent_term.put({Gated, :test}, self())

    on_exit(fn ->
      Application.delete_env(:good_flows, :stored_change_validator)
      :persistent_term.erase({Gated, :test})
    end)

    account = account_fixture()
    account_user_fixture(account, user, :member)
    owner = account_user_fixture(account, user_fixture(), :owner)
    {key, _token} = api_key_fixture(owner, %{type: :private})
    project = project_fixture(account, %{slug: "web"})
    {:ok, _change} = StoredChanges.create(project, key, %{"id" => "g-one", "title" => "G"})

    {:ok, :created, _version, _replaced} =
      StoredChanges.push(project, key, "g-one", %{
        "files" => %{
          "change.md" => StoredChangeFixtures.change_md("g-one"),
          "qa-scenarios.md" => StoredChangeFixtures.qa_md("g-one")
        },
        "source" => %{"commit" => nil, "branch" => nil, "dirty" => false},
        "base_version" => 0
      })

    %{
      project: project,
      owner: owner,
      key: key,
      path: "/dashboard/accounts/#{account.slug}/projects/web/changes"
    }
  end

  defp moves(ctx) do
    {:ok, %{transitions: moves}} = StoredChanges.list_transitions(ctx.project, "g-one", %{})
    moves
  end

  defp state(ctx) do
    {:ok, %{change: change}} = StoredChanges.get(ctx.project, "g-one")
    change.state
  end

  test "a move waiting on the server is sent once, and closing its dialog frees the board",
       ctx do
    Application.put_env(:good_flows, :stored_change_validator, Gated)
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    count = length(moves(ctx))

    view |> element("#card-g-one-move-ready_for_agent") |> render_click()
    view |> form("#move-dialog-form", move: %{note: ""}) |> render_submit()
    assert_receive {:validating, validator}, 5_000
    assert has_element?(view, "#move-dialog-confirm[disabled]")
    assert has_element?(view, "#move-dialog-cancel:not([disabled])", "Close")

    view |> form("#move-dialog-form", move: %{note: "again"}) |> render_submit()
    render_hook(view, "cancel_dialog", %{})
    refute has_element?(view, "#move-dialog")
    assert has_element?(view, "#flash-info", "was already sent, so it was not cancelled")
    assert has_element?(view, "#column-backlog-cards #card-g-one")

    view
    |> element("#board")
    |> render_hook("drop", %{"id" => "g-one", "to" => "ready_for_human"})

    assert has_element?(view, "#flash-error", "still waiting on the server")
    refute has_element?(view, "#move-dialog")

    send(validator, :go)
    render_async(view, 5_000)
    assert state(ctx) == "ready_for_agent"
    assert length(moves(ctx)) == count + 1
    refute_received {:validating, _}
    assert has_element?(view, "#flash-info", "g-one moved to Ready for agent.")
    assert has_element?(view, "#column-ready_for_agent-cards #card-g-one")
    refute_push_event view, "focus_card", %{id: "g-one"}
  end

  test "an approval refused for a newer version after its dialog was closed names the change",
       ctx do
    Application.put_env(:good_flows, :stored_change_validator, Gated)
    {:ok, view, _html} = live(ctx.conn, ctx.path)

    view |> element("#card-g-one-move-ready_for_agent") |> render_click()
    view |> form("#move-dialog-form", move: %{note: ""}) |> render_submit()
    assert_receive {:validating, validator}, 5_000
    render_hook(view, "cancel_dialog", %{})

    push =
      Task.async(fn ->
        StoredChanges.push(ctx.project, ctx.key, "g-one", %{
          "files" => %{
            "change.md" => StoredChangeFixtures.change_md("g-one") <> "\nMore.\n",
            "qa-scenarios.md" => StoredChangeFixtures.qa_md("g-one")
          },
          "source" => %{"commit" => nil, "branch" => nil, "dirty" => false},
          "base_version" => 1
        })
      end)

    assert_receive {:validating, push_validator}, 5_000
    send(push_validator, :go)
    assert {:ok, :created, _version, _replaced} = Task.await(push, 5_000)

    send(validator, :go)
    render_async(view, 5_000)

    assert has_element?(
             view,
             "#flash-error",
             "g-one: version 2 was pushed meanwhile and is now the latest, so it was not " <>
               "approved; read it, then approve it again from its menu or detail page."
           )

    refute has_element?(view, "#move-dialog")
    assert state(ctx) == "backlog"
  end

  test "a move refused after its dialog was closed is reported by flash", ctx do
    Application.put_env(:good_flows, :stored_change_validator, Gated)
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    count = length(moves(ctx))

    view |> element("#card-g-one-move-ready_for_agent") |> render_click()
    view |> form("#move-dialog-form", move: %{note: ""}) |> render_submit()
    assert_receive {:validating, validator}, 5_000
    render_hook(view, "cancel_dialog", %{})
    refute has_element?(view, "#move-dialog")

    capture_log(fn ->
      send(validator, :crash)
      render_async(view, 5_000)
    end)

    assert has_element?(view, "#flash-error", "g-one was not moved: Validating the change")
    assert has_element?(view, "#flash-error", "temporary failure; try again")
    refute has_element?(view, "#move-dialog")
    assert state(ctx) == "backlog"
    assert length(moves(ctx)) == count
  end

  test "an approval the orchestrator's limit refuses after its dialog was closed names the setting",
       ctx do
    Application.put_env(:good_flows, :stored_change_validator, Gated)
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    count = length(moves(ctx))

    view |> element("#card-g-one-move-ready_for_agent") |> render_click()
    view |> form("#move-dialog-form", move: %{note: ""}) |> render_submit()
    assert_receive {:validating, validator}, 5_000
    render_hook(view, "cancel_dialog", %{})

    {:ok, :created, _version} =
      ReviewPolicies.write(ctx.project, ctx.owner, ctx.key, %{
        "previous_version" => 0,
        "policy" => %{
          "format" => "review-policy/1",
          "orchestrator" => %{"user_id" => ctx.user.id, "approve_changes" => "none"}
        }
      })

    send(validator, :go)
    render_async(view, 5_000)

    assert has_element?(
             view,
             "#flash-error",
             "g-one was not moved: The review policy's orchestrator.approve_changes is none"
           )

    refute has_element?(view, "#move-dialog")
    assert has_element?(view, "#column-backlog-cards #card-g-one")
    assert state(ctx) == "backlog"
    assert length(moves(ctx)) == count
  end

  test "a change deleted while its closed move waits is named once in the flash", ctx do
    Application.put_env(:good_flows, :stored_change_validator, Gated)
    {:ok, view, _html} = live(ctx.conn, ctx.path)

    view |> element("#card-g-one-move-ready_for_agent") |> render_click()
    view |> form("#move-dialog-form", move: %{note: ""}) |> render_submit()
    assert_receive {:validating, validator}, 5_000
    render_hook(view, "cancel_dialog", %{})

    assert :ok = StoredChanges.delete(ctx.project, ctx.key, "g-one")

    send(validator, :go)
    render_async(view, 5_000)

    flash = view |> element("#flash-error") |> render()
    assert flash =~ "g-one was deleted, so it was not moved."
    assert length(String.split(flash, "g-one")) == 2
    refute has_element?(view, "#move-dialog")
  end

  test "a validation that can't finish is a temporary failure that changes nothing", ctx do
    Application.put_env(:good_flows, :stored_change_validator, Crashing)
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    count = length(moves(ctx))

    capture_log(fn ->
      view |> element("#card-g-one-move-ready_for_human") |> render_click()
      render_async(view, 5_000)
    end)

    assert has_element?(view, "#flash-error", "temporary failure; try again")
    assert state(ctx) == "backlog"
    assert length(moves(ctx)) == count
    assert has_element?(view, "#column-backlog-cards #card-g-one")
  end
end
