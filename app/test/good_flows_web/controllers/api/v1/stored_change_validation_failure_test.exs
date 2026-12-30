defmodule GoodFlowsWeb.Api.V1.StoredChangeValidationFailureTest do
  # A validation that crashes or runs past its time limit never loses a
  # push, and never lets a gate or the validate route pass. The validator
  # and the time limit are application settings, so these run alone.
  use GoodFlowsWeb.ConnCase, async: false

  import ExUnit.CaptureLog
  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.Caches.ObjectStore.Fake
  alias GoodFlows.ChangeValidationFixture, as: Fixture
  alias GoodFlows.Repo
  alias GoodFlows.StoredChangeFixtures
  alias GoodFlows.StoredChanges.{Change, ValidationSlots}

  defmodule Crashing do
    def check(_input), do: raise("validator bug")
  end

  defmodule Slow do
    alias GoodFlows.StoredChanges.Validator

    def check(input) do
      Process.sleep(300)
      Validator.check(input)
    end
  end

  setup :api_setup

  setup ctx do
    on_exit(fn ->
      Application.delete_env(:good_flows, :stored_change_validator)
      Application.delete_env(:good_flows, :stored_change_validation_timeout_ms)
    end)

    project = project_fixture(ctx.account)
    base = "/api/v1/projects/#{project.slug}"
    files = Fixture.change("fail-one")
    ctx.sk_conn |> post_json(base <> "/changes", %{"id" => "fail-one", "title" => "t"})
    %{project: project, base: base, files: files}
  end

  defp use_validator(module, timeout \\ 5_000) do
    Application.put_env(:good_flows, :stored_change_validator, module)
    Application.put_env(:good_flows, :stored_change_validation_timeout_ms, timeout)
  end

  for {name, module, timeout} <- [{"crashes", Crashing, 5_000}, {"times out", Slow, 50}] do
    test "a validation that #{name} still stores the push, and the gates answer 503", ctx do
      use_validator(unquote(module), unquote(timeout))

      log =
        capture_log(fn ->
          pushed =
            ctx.sk_conn
            |> post_json(ctx.base <> "/changes/fail-one/versions", Fixture.push_body(ctx.files))
            |> json_response(201)

          assert %{"valid" => false, "errors" => [%{"path" => nil, "message" => message}]} =
                   pushed["data"]["validation"]

          assert message =~ "could not finish"

          moved =
            ctx.sk_conn
            |> post_json(ctx.base <> "/changes/fail-one/state", %{"to" => "ready_for_human"})

          assert json_response(moved, 503)["errors"]["detail"] ==
                   "Validating the change could not finish; nothing was changed, so retry the request"

          assert get_resp_header(moved, "retry-after") == ["1"]

          assert Repo.get_by!(Change, project_id: ctx.project.id, change_id: "fail-one").state ==
                   "backlog"

          checked =
            ctx.sk_conn
            |> post_json(ctx.base <> "/changes/validate", %{"files" => ctx.files})

          assert json_response(checked, 503)
          assert get_resp_header(checked, "retry-after") == ["1"]
        end)

      assert log =~ "stored change validation of fail-one"
    end
  end

  test "an account holding half of the slots waits out its budget; another account does not",
       ctx do
    Application.put_env(:good_flows, :stored_change_validation_slots, 2)
    Application.put_env(:good_flows, :stored_change_validation_timeout_ms, 300)
    on_exit(fn -> Application.delete_env(:good_flows, :stored_change_validation_slots) end)

    ctx.sk_conn
    |> put_json(ctx.base <> "/specs", %{
      "commit" => Fixture.commit(),
      "files" => Fixture.specs(),
      "archived" => []
    })
    |> json_response(201)

    test = self()

    holder =
      spawn(fn ->
        send(test, {:held, ValidationSlots.acquire(ctx.account.id)})
        Process.sleep(:infinity)
      end)

    assert_receive {:held, :ok}

    log =
      capture_log(fn ->
        pushed =
          ctx.sk_conn
          |> post_json(ctx.base <> "/changes/fail-one/versions", Fixture.push_body(ctx.files))
          |> json_response(201)

        assert %{"valid" => false, "errors" => [%{"path" => nil, "message" => message}]} =
                 pushed["data"]["validation"]

        assert message =~ "could not finish"

        moved =
          ctx.sk_conn
          |> post_json(ctx.base <> "/changes/fail-one/state", %{"to" => "ready_for_human"})

        assert json_response(moved, 503)
        assert get_resp_header(moved, "retry-after") == ["1"]

        checked =
          ctx.sk_conn |> post_json(ctx.base <> "/changes/validate", %{"files" => ctx.files})

        assert json_response(checked, 503)
        assert get_resp_header(checked, "retry-after") == ["1"]
      end)

    assert log =~ "stored change validation of fail-one took longer than 300 ms"

    Application.delete_env(:good_flows, :stored_change_validation_timeout_ms)
    other = project_fixture(ctx.other_account)

    other_checked =
      ctx.other_conn
      |> post_json("/api/v1/projects/#{other.slug}/changes/validate", %{"files" => ctx.files})
      |> json_response(200)

    refute Enum.any?(other_checked["data"]["errors"], &(&1["message"] =~ "could not finish"))

    ref = Process.monitor(holder)
    Process.exit(holder, :kill)
    assert_receive {:DOWN, ^ref, :process, _pid, _reason}

    moved =
      ctx.sk_conn
      |> post_json(ctx.base <> "/changes/fail-one/state", %{"to" => "ready_for_human"})
      |> json_response(200)

    assert moved["data"]["state"] == "ready_for_human"
  end

  test "a push whose account holds its share waits and validates once that slot frees", ctx do
    Application.put_env(:good_flows, :stored_change_validation_slots, 2)
    on_exit(fn -> Application.delete_env(:good_flows, :stored_change_validation_slots) end)

    ctx.sk_conn
    |> put_json(ctx.base <> "/specs", %{
      "commit" => Fixture.commit(),
      "files" => Fixture.specs(),
      "archived" => []
    })
    |> json_response(201)

    test = self()

    holder =
      spawn(fn ->
        send(test, {:held, ValidationSlots.acquire(ctx.account.id)})
        Process.sleep(:infinity)
      end)

    assert_receive {:held, :ok}

    pushing =
      Task.async(fn ->
        ctx.sk_conn
        |> post_json(ctx.base <> "/changes/fail-one/versions", Fixture.push_body(ctx.files))
        |> json_response(201)
      end)

    refute Task.yield(pushing, 200)
    Process.exit(holder, :kill)

    pushed = Task.await(pushing)
    assert pushed["data"]["validation"]["valid"] == true
  end

  test "a push whose account holds its share and has as many waiting gets could-not-finish at once",
       ctx do
    Application.put_env(:good_flows, :stored_change_validation_slots, 2)
    on_exit(fn -> Application.delete_env(:good_flows, :stored_change_validation_slots) end)

    test = self()

    for _ <- 1..2 do
      pid =
        spawn(fn ->
          send(test, {:held, ValidationSlots.acquire(ctx.account.id)})
          Process.sleep(:infinity)
        end)

      on_exit(fn -> Process.exit(pid, :kill) end)
    end

    assert_receive {:held, :ok}
    refute_receive {:held, _answer}, 100

    log =
      capture_log(fn ->
        {micros, pushed} =
          :timer.tc(fn ->
            ctx.sk_conn
            |> post_json(ctx.base <> "/changes/fail-one/versions", Fixture.push_body(ctx.files))
            |> json_response(201)
          end)

        assert micros < 2_000_000

        assert %{"valid" => false, "errors" => [%{"path" => nil, "message" => message}]} =
                 pushed["data"]["validation"]

        assert message =~ "could not finish"

        checked =
          ctx.sk_conn |> post_json(ctx.base <> "/changes/validate", %{"files" => ctx.files})

        assert json_response(checked, 503)
        assert get_resp_header(checked, "retry-after") == ["1"]
      end)

    assert log =~ "stored change validation of fail-one could not start"
  end

  defmodule Probe do
    alias GoodFlows.StoredChanges.Validator

    def check(input) do
      send(:validation_probe, {:validated, input.id})
      Validator.check(input)
    end
  end

  test "a duplicate, pending, locked or archived push takes no validation until it stores", ctx do
    use_validator(Probe)
    Process.register(self(), :validation_probe)
    path = ctx.base <> "/changes/fail-one/versions"
    edited = Map.update!(ctx.files, "change.md", &(&1 <> "\nEdited.\n"))

    ctx.sk_conn |> post_json(path, Fixture.push_body(ctx.files)) |> json_response(201)
    assert_received {:validated, "fail-one"}

    ctx.sk_conn |> post_json(path, Fixture.push_body(ctx.files)) |> json_response(200)
    refute_received {:validated, _id}

    bytes = "pending shot"

    artifact = %{
      "path" => "artifacts/shot.png",
      "size" => byte_size(bytes),
      "content_type" => "image/png",
      "sha256" => :sha256 |> :crypto.hash(bytes) |> Base.encode16(case: :lower)
    }

    pending_files = Map.update!(ctx.files, "change.md", &(&1 <> "\nPending.\n"))
    pending_body = Map.put(Fixture.push_body(pending_files, 1), "artifacts", [artifact])
    pending = ctx.sk_conn |> post_json(path, pending_body) |> json_response(202)
    refute_received {:validated, _id}

    [upload] = pending["data"]["uploads"]
    :ok = Fake.put(upload["url"], upload["headers"], bytes)
    commit = ctx.base <> "/changes/pushes/#{pending["data"]["push_id"]}/commit"
    ctx.sk_conn |> post_json(commit, %{}) |> json_response(201)
    assert_received {:validated, "fail-one"}
    refute_received {:validated, _id}

    Repo.update_all(where(Change, project_id: ^ctx.project.id), set: [state: "in_progress"])
    locked = ctx.sk_conn |> post_json(path, Fixture.push_body(edited, 1)) |> json_response(409)
    assert locked["errors"]["error"] == "change_locked"
    refute_received {:validated, _id}

    Repo.update_all(GoodFlows.StoredChanges.Version, set: [archived: true])
    Repo.update_all(where(Change, project_id: ^ctx.project.id), set: [state: "done"])
    archived = ctx.sk_conn |> post_json(path, Fixture.push_body(edited, 1)) |> json_response(409)
    assert archived["errors"]["error"] == "change_archived"
    refute_received {:validated, _id}
  end

  defmodule Held do
    alias GoodFlows.StoredChanges.Validator

    def check(input) do
      send(:validation_probe, {:validating, self()})

      receive do
        :go -> Validator.check(input)
      after
        4_000 -> raise "the test never let the validation finish"
      end
    end
  end

  test "an approval approves no change created again under its id while it validates", ctx do
    path = ctx.base <> "/changes/fail-one"
    qa = StoredChangeFixtures.qa_md("fail-one")

    feature = %{
      "change.md" => StoredChangeFixtures.change_md("fail-one"),
      "qa-scenarios.md" => qa
    }

    chore = %{
      feature
      | "change.md" => StoredChangeFixtures.change_md("fail-one", "type: chore\n")
    }

    ctx.sk_conn
    |> post_json(path <> "/versions", Fixture.push_body(feature))
    |> json_response(201)

    use_validator(Held)
    Process.register(self(), :validation_probe)

    approving =
      Task.async(fn ->
        post_json(ctx.member_sk_conn, path <> "/state", %{
          "to" => "ready_for_agent",
          "version" => 1
        })
      end)

    assert_receive {:validating, validator}, 2_000
    Application.delete_env(:good_flows, :stored_change_validator)

    ctx.sk_conn |> delete(path) |> response(204)
    ctx.sk_conn |> post_json(ctx.base <> "/changes", %{"id" => "fail-one", "title" => "t"})

    replacement =
      ctx.sk_conn
      |> post_json(path <> "/versions", Fixture.push_body(chore))
      |> json_response(201)

    assert %{"version" => 1, "validation" => %{"valid" => false} = validation} =
             replacement["data"]

    send(validator, :go)
    refused = approving |> Task.await() |> json_response(409)

    assert %{"error" => "version_conflict", "latest_version" => 1, "detail" => detail} =
             refused["errors"]

    assert detail =~ "was replaced; review version 1"

    change = Repo.get_by!(Change, project_id: ctx.project.id, change_id: "fail-one")
    assert {change.state, change.approved_version, change.valid} == {"backlog", nil, false}

    stored = ctx.sk_conn |> get(path <> "/versions/1") |> json_response(200)
    assert stored["data"]["validation"] == validation
  end

  test "an archive push whose validation cannot finish is 503 and stores nothing", ctx do
    ctx.sk_conn
    |> post_json(ctx.base <> "/changes/fail-one/versions", Fixture.push_body(ctx.files))
    |> json_response(201)

    Repo.update_all(where(Change, project_id: ^ctx.project.id),
      set: [state: "in_progress", approved_version: 1]
    )

    use_validator(Crashing)

    stamp =
      "---\nformat: goodflows-verification/1\nchange: fail-one\n" <>
        "base: 0123456789abcdef0123456789abcdef01234567\ndeltas: {}\nfiles: {}\nopen: []\n---\n"

    body =
      Map.put(Fixture.push_body(Map.put(ctx.files, "verification.md", stamp), 1), "archive", true)

    capture_log(fn ->
      refused = ctx.sk_conn |> post_json(ctx.base <> "/changes/fail-one/versions", body)
      assert json_response(refused, 503)
      assert get_resp_header(refused, "retry-after") == ["1"]
    end)

    assert Repo.get_by!(Change, project_id: ctx.project.id).latest_version == 1
  end

  test "a pending archive push whose validation crashes at commit stays committable", ctx do
    ctx.sk_conn
    |> put_json(ctx.base <> "/specs", %{
      "commit" => Fixture.commit(),
      "files" => Fixture.specs(),
      "archived" => []
    })
    |> json_response(201)

    ctx.sk_conn
    |> post_json(ctx.base <> "/changes/fail-one/versions", Fixture.push_body(ctx.files))
    |> json_response(201)

    Repo.update_all(where(Change, project_id: ^ctx.project.id),
      set: [state: "in_progress", approved_version: 1]
    )

    stamp =
      "---\nformat: goodflows-verification/1\nchange: fail-one\n" <>
        "base: 0123456789abcdef0123456789abcdef01234567\ndeltas: {}\nfiles: {}\nopen: []\n---\n"

    bytes = "archive shot"

    artifact = %{
      "path" => "artifacts/shot.png",
      "size" => byte_size(bytes),
      "content_type" => "image/png",
      "sha256" => :sha256 |> :crypto.hash(bytes) |> Base.encode16(case: :lower)
    }

    body =
      Fixture.push_body(Map.put(ctx.files, "verification.md", stamp), 1)
      |> Map.merge(%{"archive" => true, "artifacts" => [artifact]})

    pending =
      ctx.sk_conn
      |> post_json(ctx.base <> "/changes/fail-one/versions", body)
      |> json_response(202)

    [upload] = pending["data"]["uploads"]
    :ok = Fake.put(upload["url"], upload["headers"], bytes)
    commit = ctx.base <> "/changes/pushes/#{pending["data"]["push_id"]}/commit"
    use_validator(Crashing)

    capture_log(fn ->
      refused = ctx.sk_conn |> post_json(commit, %{})
      assert json_response(refused, 503)
      assert get_resp_header(refused, "retry-after") == ["1"]
    end)

    assert Repo.get_by!(Change, project_id: ctx.project.id).latest_version == 1

    Application.delete_env(:good_flows, :stored_change_validator)
    stored = ctx.sk_conn |> post_json(commit, %{}) |> json_response(201)
    assert %{"version" => 2, "archived" => true} = stored["data"]
  end
end
