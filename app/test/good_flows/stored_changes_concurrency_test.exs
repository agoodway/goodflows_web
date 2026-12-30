defmodule GoodFlows.StoredChangesConcurrencyTest do
  # Not async and outside the SQL sandbox: each racer needs its own
  # connection, or the locks would never contend. Racers check out their
  # connection after the barrier, so more racers than the pool holds
  # queue for one instead of deadlocking. Rows are committed and
  # deleted in on_exit.
  use ExUnit.Case, async: false

  import Ecto.Query
  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures

  alias Ecto.Adapters.SQL.Sandbox
  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.{Account, User}
  alias GoodFlows.Caches.ObjectStore.Fake
  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.ChangeValidationFixture, as: Fixture
  alias GoodFlows.Repo
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.{Change, Version}

  setup do
    ctx =
      unboxed(fn ->
        user = user_fixture()
        {:ok, account} = Accounts.create_account(user, %{name: "Race #{System.unique_integer()}"})
        account_user = Accounts.get_account_user(user, account)
        {api_key, _token} = api_key_fixture(account_user, %{type: :private})
        %{account: account, user: user, api_key: api_key, project: project_fixture(account)}
      end)

    on_exit(fn ->
      unboxed(fn ->
        project_id = Ecto.UUID.dump!(ctx.project.id)
        Repo.delete_all(from p in "stored_change_pushes", where: p.project_id == ^project_id)
        Repo.delete_all(from c in Change, where: c.project_id == ^ctx.project.id)
        Repo.delete_all(from o in "stored_change_objects", where: o.project_id == ^project_id)

        # The delete trigger queued those objects; committed queue rows would
        # reach other tests' cache sweeps.
        Repo.delete_all(
          from d in "cache_object_deletions",
            where: like(d.object_key, ^"stored-changes/#{ctx.project.id}/%")
        )

        Repo.delete_all(from c in ChangeRequest, where: c.account_id == ^ctx.account.id)
        Repo.delete_all(from a in Account, where: a.id == ^ctx.account.id)
        Repo.delete_all(from u in User, where: u.id == ^ctx.user.id)
      end)
    end)

    ctx
  end

  defp unboxed(fun), do: Sandbox.unboxed_run(Repo, fun)

  defp race(count, fun) do
    parent = self()

    tasks =
      for i <- 1..count do
        Task.async(fn -> await_go(parent, fun, i) end)
      end

    pids = for _ <- tasks, do: receive(do: ({:ready, pid} -> pid))
    Enum.each(pids, &send(&1, :go))
    Task.await_many(tasks, 15_000)
  end

  defp await_go(parent, fun, i) do
    send(parent, {:ready, self()})
    receive do: (:go -> unboxed(fn -> fun.(i) end))
  end

  defp body(id, text, base \\ 0) do
    %{
      "files" => %{
        "change.md" => GoodFlows.StoredChangeFixtures.change_md(id) <> "#{text}\n",
        "qa-scenarios.md" => GoodFlows.StoredChangeFixtures.qa_md(id)
      },
      "source" => %{"commit" => nil, "branch" => nil, "dirty" => true},
      "base_version" => base
    }
  end

  defp create!(ctx, id \\ "add-login") do
    {:ok, _change} =
      unboxed(fn ->
        StoredChanges.create(ctx.project, ctx.api_key, %{"id" => id, "title" => id})
      end)
  end

  defp push(ctx, body), do: StoredChanges.push(ctx.project, ctx.api_key, "add-login", body)

  test "scenario 3: concurrent pushes from one base store one version", ctx do
    create!(ctx)
    {:ok, :created, _v1, nil} = unboxed(fn -> push(ctx, body("add-login", "v1")) end)

    results = race(10, &push(ctx, body("add-login", "#{&1}", 1)))

    assert [{:ok, :created, winner, 1}] =
             Enum.filter(results, &match?({:ok, :created, _version, _replaced}, &1))

    assert Enum.count(results, &match?({:error, {:version_conflict, %Version{version: 2}}}, &1)) ==
             9

    versions =
      unboxed(fn ->
        Repo.all(from v in Version, order_by: v.version, select: {v.version, v.files})
      end)

    assert [{1, _}, {2, files}] = versions
    assert files == winner.files
  end

  test "an approving move that commits after a push of a newer version is a conflict", ctx do
    create!(ctx)
    {:ok, :created, _v1, nil} = unboxed(fn -> push(ctx, body("add-login", "v1")) end)

    lock = hold(fn -> ChangeRequests.lock_change_id(ctx.project.id, "add-login") end)
    pushed = start(fn -> push(ctx, body("add-login", "v2", 1)) end)
    assert blocked?(pushed)

    moved =
      start(fn ->
        StoredChanges.move(ctx.project, ctx.api_key, "add-login", %{
          "to" => "ready_for_agent",
          "version" => 1
        })
      end)

    assert blocked?(moved)
    release(lock)

    assert {:ok, :created, %Version{version: 2}, 1} = Task.await(elem(pushed, 0), 15_000)
    assert {:error, {:version_conflict, 2}} = Task.await(elem(moved, 0), 15_000)

    change = unboxed(fn -> Repo.get_by!(Change, project_id: ctx.project.id) end)
    assert {change.state, change.approved_version} == {"backlog", nil}
  end

  # A plain member the project's policy names as its orchestrator, with its key.
  defp orchestrator!(ctx) do
    {bot, key} =
      unboxed(fn ->
        user = user_fixture()
        bot = account_user_fixture(ctx.account, user, :member)
        {key, _token} = api_key_fixture(bot, %{type: :private})
        owner = Accounts.get_account_user(ctx.user, ctx.account)

        {:ok, :created, _policy} =
          GoodFlows.ReviewPolicies.write(ctx.project, owner, ctx.api_key, %{
            "previous_version" => 0,
            "policy" => %{
              "format" => "review-policy/1",
              "orchestrator" => %{"user_id" => user.id}
            }
          })

        {bot, key}
      end)

    on_exit(fn ->
      unboxed(fn -> Repo.delete_all(from u in User, where: u.id == ^bot.user_id) end)
    end)

    key
  end

  for {first, second} <- [{"two_way", "one_way"}, {"one_way", "two_way"}] do
    test "an orchestrator approving a #{first} version as a #{second} one is pushed approves neither",
         ctx do
      key = orchestrator!(ctx)
      create!(ctx)

      versioned = fn door, base ->
        change_md = GoodFlows.StoredChangeFixtures.change_md("add-login", "door: #{door}\n")
        put_in(body("add-login", "", base), ["files", "change.md"], change_md)
      end

      {:ok, :created, _v1, nil} = unboxed(fn -> push(ctx, versioned.(unquote(first), 0)) end)

      lock = hold(fn -> ChangeRequests.lock_change_id(ctx.project.id, "add-login") end)
      pushed = start(fn -> push(ctx, versioned.(unquote(second), 1)) end)
      assert blocked?(pushed)

      moved =
        start(fn ->
          StoredChanges.move(ctx.project, key, "add-login", %{
            "to" => "ready_for_agent",
            "version" => 1
          })
        end)

      assert blocked?(moved)
      release(lock)

      assert {:ok, :created, %Version{version: 2}, 1} = Task.await(elem(pushed, 0), 15_000)

      # The limit is judged on the version pushed meanwhile, not the one read before the lock.
      expected =
        if unquote(second) == "one_way",
          do: {:orchestrator_forbidden, {:approve_changes, "two_way"}},
          else: {:version_conflict, 2}

      assert {:error, ^expected} = Task.await(elem(moved, 0), 15_000)

      change = unboxed(fn -> Repo.get_by!(Change, project_id: ctx.project.id) end)
      assert {change.state, change.approved_version} == {"backlog", nil}
    end
  end

  test "a move to ready_for_human naming no version is a conflict after an invalid push", ctx do
    create!(ctx)
    {:ok, :created, v1, nil} = unboxed(fn -> push(ctx, body("add-login", "v1")) end)
    assert v1.validation["valid"]

    lock = hold(fn -> ChangeRequests.lock_change_id(ctx.project.id, "add-login") end)
    pushed = start(fn -> push(ctx, body("add-login", "TBD", 1)) end)
    assert blocked?(pushed)

    moved =
      start(fn ->
        StoredChanges.move(ctx.project, ctx.api_key, "add-login", %{"to" => "ready_for_human"})
      end)

    assert blocked?(moved)
    release(lock)

    assert {:ok, :created, %Version{version: 2, validation: pushed_result}, 1} =
             Task.await(elem(pushed, 0), 15_000)

    assert pushed_result["valid"] == false
    assert {:error, {:version_conflict, 2}} = Task.await(elem(moved, 0), 15_000)

    change = unboxed(fn -> Repo.get_by!(Change, project_id: ctx.project.id) end)
    assert change.state == "backlog"
    v2 = unboxed(fn -> Repo.get_by!(Version, stored_change_id: change.id, version: 2) end)
    assert v2.validation == pushed_result
  end

  test "a push read as locked is validated once a restore lets it store", ctx do
    create!(ctx)
    {:ok, :created, _v1, nil} = unboxed(fn -> push(ctx, body("add-login", "v1")) end)

    {:ok, _change} =
      unboxed(fn ->
        StoredChanges.move(ctx.project, ctx.api_key, "add-login", %{"to" => "abandoned"})
      end)

    lock = hold(fn -> ChangeRequests.lock_change_id(ctx.project.id, "add-login") end)

    restored =
      start(fn ->
        StoredChanges.move(ctx.project, ctx.api_key, "add-login", %{"to" => "backlog"})
      end)

    assert blocked?(restored)
    pushed = start(fn -> push(ctx, body("add-login", "v2", 1)) end)
    assert blocked?(pushed)
    release(lock)

    assert {:ok, %Change{state: "backlog"}} = Task.await(elem(restored, 0), 15_000)

    assert {:ok, :created, %Version{version: 2, validation: %{"valid" => true}}, 1} =
             Task.await(elem(pushed, 0), 15_000)
  end

  test "an archive push checks the approval snapshot the change has under the locks", ctx do
    upload = fn files, commit ->
      {:ok, :created, snapshot} =
        unboxed(fn ->
          GoodFlows.SpecsSnapshots.upload(ctx.project, ctx.api_key, %{
            "commit" => commit,
            "files" => files,
            "archived" => []
          })
        end)

      snapshot
    end

    approved = upload.(Fixture.specs(), Fixture.commit())

    broken =
      Map.update!(Fixture.specs(), "goodflows/specs/stored-changes/spec.md", fn text ->
        Regex.replace(
          ~r/### Requirement: The push source is stored as given\n.*?(?=\n### )/s,
          text,
          ""
        )
      end)

    upload.(broken, "abcdef1")
    create!(ctx)
    files = Fixture.change("add-login")
    {:ok, :created, _v1, nil} = unboxed(fn -> push(ctx, Fixture.push_body(files)) end)

    # Approved before validation existed: no approval snapshot to fall back on yet.
    unboxed(fn ->
      Repo.update_all(where(Change, project_id: ^ctx.project.id),
        set: [state: "in_progress", approved_version: 1, approval_snapshot_id: nil]
      )
    end)

    stamp =
      "---\nformat: goodflows-verification/1\nchange: add-login\n" <>
        "base: 0123456789abcdef0123456789abcdef01234567\ndeltas: {}\nfiles: {}\nopen: []\n---\n"

    body =
      files
      |> Map.put("verification.md", stamp)
      |> Fixture.push_body(1)
      |> Map.put("archive", true)

    lock = hold(fn -> ChangeRequests.lock_change_id(ctx.project.id, "add-login") end)
    pushed = start(fn -> push(ctx, body) end)
    assert blocked?(pushed)

    # An approval against the snapshot the version passes on lands while
    # the push, already checked against the broken one, waits for the lock.
    unboxed(fn ->
      Repo.update_all(where(Change, project_id: ^ctx.project.id),
        set: [approval_snapshot_id: approved.id]
      )
    end)

    release(lock)

    assert {:ok, :created, %Version{version: 2, archived: true, validation: validation}, 1} =
             Task.await(elem(pushed, 0), 15_000)

    assert %{"valid" => true, "specs_commit" => "5b5e2a6"} = validation
  end

  test "an archive push whose approval snapshot keeps changing stops after 3 runs", ctx do
    upload = fn files, commit ->
      {:ok, :created, snapshot} =
        unboxed(fn ->
          GoodFlows.SpecsSnapshots.upload(ctx.project, ctx.api_key, %{
            "commit" => commit,
            "files" => files,
            "archived" => []
          })
        end)

      snapshot
    end

    approved = upload.(Fixture.specs(), Fixture.commit())

    broken =
      upload.(
        Map.update!(Fixture.specs(), "goodflows/specs/stored-changes/spec.md", fn text ->
          Regex.replace(
            ~r/### Requirement: The push source is stored as given\n.*?(?=\n### )/s,
            text,
            ""
          )
        end),
        "abcdef1"
      )

    create!(ctx)
    files = Fixture.change("add-login")
    {:ok, :created, _v1, nil} = unboxed(fn -> push(ctx, Fixture.push_body(files)) end)

    set_approval = fn id ->
      unboxed(fn ->
        Repo.update_all(where(Change, project_id: ^ctx.project.id),
          set: [state: "in_progress", approved_version: 1, approval_snapshot_id: id]
        )
      end)
    end

    set_approval.(nil)

    stamp =
      "---\nformat: goodflows-verification/1\nchange: add-login\n" <>
        "base: 0123456789abcdef0123456789abcdef01234567\ndeltas: {}\nfiles: {}\nopen: []\n---\n"

    body =
      files
      |> Map.put("verification.md", stamp)
      |> Fixture.push_body(1)
      |> Map.put("archive", true)

    lock_id = fn -> ChangeRequests.lock_change_id(ctx.project.id, "add-login") end
    lock = hold(lock_id)
    pushed = start(fn -> push(ctx, body) end)

    # Each run is checked, then waits for the lock. The approval snapshot
    # changes while it waits, and the next holder queues behind the push,
    # so it holds the lock again before the push's next run reaches it.
    lock =
      Enum.reduce([approved.id, broken.id], lock, fn id, lock ->
        assert blocked?(pushed)
        set_approval.(id)
        next = queue_hold(lock_id)
        release(lock)
        assert_receive :held, 5_000
        next
      end)

    assert blocked?(pushed)
    set_approval.(approved.id)
    release(lock)

    assert Task.await(elem(pushed, 0), 15_000) == {:error, :validation_unfinished}

    change = unboxed(fn -> Repo.get_by!(Change, project_id: ctx.project.id) end)

    assert {change.state, change.latest_version, change.approved_version,
            change.approval_snapshot_id} == {"in_progress", 1, 1, approved.id}

    assert unboxed(fn ->
             Repo.all(
               from v in Version, where: v.stored_change_id == ^change.id, select: v.version
             )
           end) == [1]
  end

  test "a push that commits after an approving move sends the change to ready_for_human", ctx do
    create!(ctx)
    {:ok, :created, _v1, nil} = unboxed(fn -> push(ctx, body("add-login", "v1")) end)

    lock = hold(fn -> ChangeRequests.lock_change_id(ctx.project.id, "add-login") end)

    moved =
      start(fn ->
        StoredChanges.move(ctx.project, ctx.api_key, "add-login", %{
          "to" => "ready_for_agent",
          "version" => 1
        })
      end)

    assert blocked?(moved)
    pushed = start(fn -> push(ctx, body("add-login", "v2", 1)) end)
    assert blocked?(pushed)
    release(lock)

    assert {:ok, %Change{state: "ready_for_agent", approved_version: 1}} =
             Task.await(elem(moved, 0), 15_000)

    assert {:ok, :created, %Version{version: 2}, 1} = Task.await(elem(pushed, 0), 15_000)

    change = unboxed(fn -> Repo.get_by!(Change, project_id: ctx.project.id) end)
    assert {change.state, change.approved_version} == {"ready_for_human", nil}
  end

  test "concurrent commits of pending pushes from one base store one version", ctx do
    create!(ctx)

    pending =
      for i <- 1..5 do
        bytes = "artifact #{i}"
        digest = :sha256 |> :crypto.hash(bytes) |> Base.encode16(case: :lower)

        artifact = %{
          "path" => "artifacts/shot-#{i}.png",
          "size" => byte_size(bytes),
          "content_type" => "image/png",
          "sha256" => digest
        }

        push = Map.put(body("add-login", "same text"), "artifacts", [artifact])

        {:ok, :pending, %{push_id: push_id, uploads: [upload]}} =
          unboxed(fn -> push(ctx, push) end)

        :ok = Fake.put(upload.url, upload.headers, bytes)
        push_id
      end

    results =
      race(5, fn i -> StoredChanges.commit(ctx.project, ctx.api_key, Enum.at(pending, i - 1)) end)

    assert [{:ok, :created, %Version{version: 1}, nil}] =
             Enum.filter(results, &match?({:ok, :created, _version, _replaced}, &1))

    assert Enum.count(results, &match?({:error, {:version_conflict, %Version{version: 1}}}, &1)) ==
             4

    numbers =
      unboxed(fn -> Repo.all(from v in Version, order_by: v.version, select: v.version) end)

    assert numbers == [1]

    ended =
      for {{:error, _conflict}, push_id} <- Enum.zip(results, pending),
          do: unboxed(fn -> StoredChanges.commit(ctx.project, ctx.api_key, push_id) end)

    assert Enum.all?(ended, &(&1 == {:error, :not_found}))
  end

  # Each racer reports its backend pid, so the test can wait until
  # Postgres shows it blocked on a lock instead of guessing with sleeps.
  defp start(fun) do
    parent = self()

    task =
      Task.async(fn ->
        unboxed(fn ->
          %{rows: [[pid]]} = Repo.query!("SELECT pg_backend_pid()")
          send(parent, {:backend, self(), pid})
          fun.()
        end)
      end)

    receive do: ({:backend, _task_pid, pid} -> {task, pid})
  end

  defp hold(fun) do
    parent = self()

    start(fn ->
      Repo.transaction(fn ->
        fun.()
        send(parent, :held)
        receive do: (:release -> :ok)
      end)
    end)
    |> tap(fn _ -> assert_receive :held, 5_000 end)
  end

  # Like hold/1, but queues for a lock another transaction holds: returns
  # once Postgres shows it waiting, and sends `:held` when it gets the lock.
  defp queue_hold(fun) do
    parent = self()

    holder =
      start(fn ->
        Repo.transaction(fn ->
          fun.()
          send(parent, :held)
          receive do: (:release -> :ok)
        end)
      end)

    assert blocked?(holder)
    holder
  end

  defp release({task, _pid}) do
    send(task.pid, :release)
    Task.await(task, 15_000)
  end

  defp open_change_request(ctx) do
    ChangeRequests.create(ctx.account, ctx.project, ctx.api_key, %{
      "title" => "Login",
      "source_branch" => "feat/login",
      "change_id" => "add-login"
    })
  end

  # True once `pid` waits on a lock, false if `task` finished first.
  defp blocked?({task, pid}, tries \\ 500) do
    waiting =
      unboxed(fn ->
        Repo.exists?(from l in "pg_locks", where: l.pid == ^pid and not l.granted)
      end)

    cond do
      waiting -> true
      Task.yield(task, 0) != nil or tries == 0 -> false
      true -> Process.sleep(10) && blocked?({task, pid}, tries - 1)
    end
  end

  # A change request opens only for an approved change.
  defp approve!(ctx) do
    unboxed(fn ->
      Repo.update_all(
        from(c in Change, where: c.project_id == ^ctx.project.id and c.change_id == "add-login"),
        set: [state: "ready_for_agent", approved_version: 1]
      )
    end)
  end

  defp stored?(ctx) do
    unboxed(fn -> Repo.exists?(from c in Change, where: c.project_id == ^ctx.project.id) end)
  end

  test "a change request open waits for a delete that has checked the links", ctx do
    create!(ctx)
    {:ok, :created, _version, nil} = unboxed(fn -> push(ctx, body("add-login", "v1")) end)
    approve!(ctx)

    # A row lock stops the delete after its link check, before it commits.
    row =
      hold(fn ->
        Repo.query!("SELECT 1 FROM stored_changes WHERE project_id = $1 FOR UPDATE", [
          Ecto.UUID.dump!(ctx.project.id)
        ])
      end)

    delete = start(fn -> StoredChanges.delete(ctx.project, ctx.api_key, "add-login") end)
    assert blocked?(delete)

    # Without the per-id lock the open would commit now, before the delete,
    # and the delete would still succeed with a change request linking it.
    # With it, the open runs after the delete and finds no stored change.
    open = start(fn -> open_change_request(ctx) end)
    assert blocked?(open), "the change request committed while the delete held the id"

    release(row)
    assert Task.await(elem(delete, 0), 15_000) == :ok
    assert {:error, {:change_not_found, "add-login"}} = Task.await(elem(open, 0), 15_000)
    refute stored?(ctx)
    refute unboxed(fn -> Repo.exists?(where(ChangeRequest, project_id: ^ctx.project.id)) end)
  end

  test "a change request committed before the delete commits makes it 409", ctx do
    create!(ctx)
    {:ok, :created, _version, nil} = unboxed(fn -> push(ctx, body("add-login", "v1")) end)
    approve!(ctx)

    # Postgres grants a held advisory lock to its waiters in queue order,
    # so the open, queued first, commits before the delete runs.
    lock = hold(fn -> ChangeRequests.lock_change_id(ctx.project.id, "add-login") end)

    open = start(fn -> open_change_request(ctx) end)
    assert blocked?(open)

    delete = start(fn -> StoredChanges.delete(ctx.project, ctx.api_key, "add-login") end)
    assert blocked?(delete), "the delete ran while another transaction held the id"

    release(lock)
    assert {:ok, %ChangeRequest{number: number}} = Task.await(elem(open, 0), 15_000)

    assert Task.await(elem(delete, 0), 15_000) ==
             {:error, {:stored_change_linked, [%{number: number, state: "draft"}]}}

    assert stored?(ctx)
  end
end
