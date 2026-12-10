defmodule GoodFlowsWeb.StoredChangeEditorSettingsLiveTest do
  @moduledoc """
  The editor under application settings the other tests leave alone (so
  these run alone): no object store configured, a validator that cannot
  finish, and the pause before the draft is validated.
  """
  use GoodFlowsWeb.ConnCase, async: false

  import ExUnit.CaptureLog
  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.Caches.ObjectStore
  alias GoodFlows.Caches.ObjectStore.Fake
  alias GoodFlows.StoredChangeFixtures
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.Validator

  defmodule Crashing do
    def check(_input), do: raise("validator bug")
  end

  # Tells the test it started, with the change.md it validates, and waits
  # for the test to let it finish (`:go`) or to return what no validator
  # returns (`:crash`), which crashes the validation that called it.
  defmodule Held do
    def check(input) do
      test = Application.fetch_env!(:good_flows, :held_validator_test)
      send(test, {:validating, self(), input.files["change.md"]})

      receive do
        :go -> Validator.check(input)
        :crash -> :not_a_report
      after
        4_000 -> raise "the test never let the validation finish"
      end
    end
  end

  setup :register_and_log_in_user

  setup %{user: user} do
    account = account_fixture()
    _member = account_user_fixture(account, user, :member)
    owner = account_user_fixture(account, user_fixture(), :owner)
    {key, _token} = api_key_fixture(owner, %{type: :private})
    project = project_fixture(account, %{slug: "web"})
    {:ok, _change} = StoredChanges.create(project, key, %{"id" => "ed-set", "title" => "Set"})

    {:ok, :created, _version, _} =
      StoredChanges.push(project, key, "ed-set", %{
        "files" => %{
          "change.md" => StoredChangeFixtures.change_md("ed-set"),
          "qa-scenarios.md" => StoredChangeFixtures.qa_md("ed-set")
        },
        "source" => %{"commit" => nil, "branch" => nil, "dirty" => false},
        "base_version" => 0
      })

    on_exit(fn ->
      Application.delete_env(:good_flows, :stored_change_validator)
      Application.delete_env(:good_flows, :held_validator_test)
      Application.put_env(:good_flows, :draft_validation_delay_ms, 0)
    end)

    %{account: account, project: project}
  end

  defp open_editor(ctx) do
    path = "/dashboard/accounts/#{ctx.account.slug}/projects/web/changes/ed-set"
    {:ok, view, _html} = live(ctx.conn, path)
    view |> element("#edit-content") |> render_click()
    view
  end

  # Waits for the editor's async work: a save pressed while a validation
  # runs starts when that run ends, so a second wait covers the save.
  defp settle(view) do
    render_async(view, 5_000)
    render_async(view, 5_000)
  end

  defp edit(view, text),
    do: view |> form("#draft-form", %{"path" => "change.md", "text" => text}) |> render_change()

  test "with no object store configured the artifact controls are disabled and say why", ctx do
    config = ObjectStore.config()
    Application.put_env(:good_flows, ObjectStore, Keyword.put(config, :bucket, nil))
    on_exit(fn -> Application.put_env(:good_flows, ObjectStore, config) end)

    view = open_editor(ctx)

    assert has_element?(view, "#artifacts-disabled", "object store")
    assert has_element?(view, "#artifact-add[disabled]")
    assert has_element?(view, "#artifact-file[disabled]")
  end

  test "a validation that cannot finish shows as unavailable and does not block Save", ctx do
    Application.put_env(:good_flows, :stored_change_validator, Crashing)
    view = open_editor(ctx)

    capture_log(fn ->
      edit(view, StoredChangeFixtures.change_md("ed-set") <> "\nMore.\n")
      settle(view)
    end)

    assert has_element?(view, "#validation-unavailable")
    refute has_element?(view, "#editor-save[disabled]")
  end

  defp add_artifact(view, bytes) do
    render_hook(view, "add_artifact", %{
      "path" => "artifacts/shot.png",
      "size" => byte_size(bytes),
      "content_type" => "image/png",
      "sha256" => :sha256 |> :crypto.hash(bytes) |> Base.encode16(case: :lower)
    })
  end

  test "a save over the project's artifact storage cap shows 507 and keeps the draft", ctx do
    Application.put_env(:good_flows, :stored_change_artifact_quota_bytes, 10)
    on_exit(fn -> Application.delete_env(:good_flows, :stored_change_artifact_quota_bytes) end)

    view = open_editor(ctx)
    add_artifact(view, "more than ten bytes of PNG")
    view |> element("#editor-save") |> render_click()
    settle(view)

    assert has_element?(view, "#save-error", "507")
    assert has_element?(view, "#draft-artifacts", "artifacts/shot.png")
    refute has_element?(view, "#editor-save[disabled]")
  end

  test "a 503 from the object store at commit keeps the draft and says to save again", ctx do
    view = open_editor(ctx)
    bytes = "PNG bytes for the 503"
    add_artifact(view, bytes)
    view |> element("#editor-save") |> render_click()
    settle(view)
    assert_push_event(view, "editor:upload", %{push_id: push_id, uploads: [upload]}, 5_000)
    :ok = Fake.put(upload.url, upload.headers, bytes)

    Fake.fail(:head, "stored-changes/")
    on_exit(fn -> Fake.heal(:head, "stored-changes/") end)

    capture_log(fn ->
      render_hook(view, "uploads_finished", %{"push_id" => push_id, "failed" => []})
      render_async(view, 40_000)
    end)

    assert has_element?(view, "#save-error", "503")
    assert has_element?(view, "#draft-artifacts", "artifacts/shot.png")
  end

  # The textarea's 300 ms debounce is part of the pause: the server waits
  # the rest after the debounced change arrives (which the test sends).
  test "the draft is validated a second after the member stops typing, the debounce included",
       ctx do
    Application.put_env(:good_flows, :draft_validation_delay_ms, 1_000)
    view = open_editor(ctx)
    assert has_element?(view, ~s(#draft-text[phx-debounce="300"]))

    edit(view, String.replace(StoredChangeFixtures.change_md("ed-set"), "id: ed-set\n", ""))
    settle(view)
    refute has_element?(view, "#draft-refusals")

    Process.sleep(500)
    render(view)
    refute has_element?(view, "#draft-refusals")

    Process.sleep(350)
    render(view)
    settle(view)
    assert has_element?(view, "#draft-refusals", "change.md")
  end

  test "a draft over the body limit shows the 413 as refusing the save, and Save stays enabled",
       ctx do
    Application.put_env(:good_flows, :stored_change_max_body_bytes, 2_000)
    on_exit(fn -> Application.delete_env(:good_flows, :stored_change_max_body_bytes) end)

    view = open_editor(ctx)
    edit(view, StoredChangeFixtures.change_md("ed-set") <> String.duplicate("Long text. ", 300))
    settle(view)

    assert has_element?(view, "#draft-refusals [data-role=path]", "body")
    assert has_element?(view, "#draft-refusals [data-role=message]", "413")
    assert has_element?(view, "#draft-refusals", "Will refuse the save")
    refute has_element?(view, "#editor-save[disabled]")
  end

  test "one validation runs at a time, and a result for text the draft no longer holds is not shown",
       ctx do
    Application.put_env(:good_flows, :stored_change_validator, Held)
    Application.put_env(:good_flows, :held_validator_test, self())
    view = open_editor(ctx)

    invalid =
      StoredChangeFixtures.change_md("ed-set", "goals: [{id: G1, text: a}, {id: G1, text: b}]\n")

    valid = StoredChangeFixtures.change_md("ed-set") <> "\nMore.\n"

    edit(view, invalid)
    assert_receive {:validating, first, ^invalid}, 2_000

    edit(view, valid)
    refute_receive {:validating, _pid, _text}, 300

    send(first, :go)
    assert_receive {:validating, second, ^valid}, 2_000
    render(view)
    refute has_element?(view, "#draft-validation", "used twice")

    send(second, :go)
    settle(view)
    assert has_element?(view, "#draft-validation", "Valid")
    refute has_element?(view, "#draft-validation", "used twice")
  end

  defp stored_text(ctx) do
    {:ok, %{version: version}} = StoredChanges.get(ctx.project, "ed-set")
    {version.version, version.files["change.md"]}
  end

  test "a Save pressed while a validation runs waits for it, then validates and stores the draft",
       ctx do
    Application.put_env(:good_flows, :stored_change_validator, Held)
    Application.put_env(:good_flows, :held_validator_test, self())
    view = open_editor(ctx)
    text = StoredChangeFixtures.change_md("ed-set") <> "\nSaved mid-validation.\n"

    edit(view, text)
    assert_receive {:validating, first, ^text}, 2_000

    view |> element("#editor-save") |> render_click()
    assert has_element?(view, "#editor-saving", "Saving")
    refute_receive {:validating, _pid, _text}, 300

    send(first, :go)
    assert_receive {:validating, save_run, ^text}, 2_000
    send(save_run, :go)
    # The push validates the version it stores.
    assert_receive {:validating, push_run, ^text}, 2_000
    send(push_run, :go)
    settle(view)

    assert stored_text(ctx) == {2, text}
    refute has_element?(view, "#change-editor")
  end

  test "a Save pressed while a validation runs still stores the draft when that run crashes",
       ctx do
    Application.put_env(:good_flows, :stored_change_validator, Held)
    Application.put_env(:good_flows, :held_validator_test, self())
    view = open_editor(ctx)
    text = StoredChangeFixtures.change_md("ed-set") <> "\nSaved after a crash.\n"

    edit(view, text)
    assert_receive {:validating, first, ^text}, 2_000
    view |> element("#editor-save") |> render_click()
    refute_receive {:validating, _pid, _text}, 300

    capture_log(fn ->
      send(first, :crash)
      assert_receive {:validating, save_run, ^text}, 2_000
      send(save_run, :go)
      assert_receive {:validating, push_run, ^text}, 2_000
      send(push_run, :go)
      settle(view)
    end)

    assert stored_text(ctx) == {2, text}
    refute has_element?(view, "#change-editor")
  end
end
