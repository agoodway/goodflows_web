defmodule GoodFlows.DeploymentsConcurrencyTest do
  # Not async and outside the SQL sandbox: each start needs its own
  # connection. Rows are committed and deleted in on_exit.
  use ExUnit.Case, async: false

  import Ecto.Query
  import ExUnit.CaptureLog
  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures, only: [post_json: 3]
  import GoodFlows.SpryFixtures
  import GoodFlowsWeb.ConnCase, only: [api_conn: 1]
  import Phoenix.ConnTest
  import Plug.Conn, only: [get_resp_header: 2, put_req_header: 3]

  alias Ecto.Adapters.SQL.Sandbox
  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.{Account, User}
  alias GoodFlows.Deployments
  alias GoodFlows.Deployments.Deployment
  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Releases
  alias GoodFlows.Releases.Release
  alias GoodFlows.Repo

  @endpoint GoodFlowsWeb.Endpoint
  @body %{"version" => "1.0.0", "environment" => "production", "external_id" => "race:1"}

  defp unboxed(fun), do: Sandbox.unboxed_run(Repo, fun)

  setup do
    ctx =
      unboxed(fn ->
        user = user_fixture()

        {:ok, account} =
          Accounts.create_account(user, %{name: "DRace #{System.unique_integer()}"})

        {key, token} =
          api_key_fixture(Accounts.get_account_user(user, account), %{type: :private})

        project = project_fixture(account)

        {:ok, _created} =
          Releases.create(project, key, %{
            "version" => "1.0.0",
            "commit" => String.duplicate("a", 40),
            "files" => []
          })

        {:ok, _release} = Releases.publish(project, key, "1.0.0")
        %{account: account, user: user, key: key, token: token, project: project}
      end)

    on_exit(fn ->
      unboxed(fn ->
        Repo.delete_all(from d in Deployment, where: d.project_id == ^ctx.project.id)
        Repo.delete_all(from r in Release, where: r.project_id == ^ctx.project.id)
        Repo.delete_all(from a in Account, where: a.id == ^ctx.account.id)
        Repo.delete_all(from u in User, where: u.id == ^ctx.user.id)
      end)
    end)

    ctx
  end

  # Starts a deployment and keeps its transaction open until it is told
  # to `:commit` or `:rollback`.
  defp hold_start(ctx, body) do
    parent = self()

    holder = Task.async(fn -> unboxed(fn -> start_and_hold(parent, ctx, body) end) end)
    assert_receive {:held, id}, 5_000
    {holder, id}
  end

  defp start_and_hold(parent, ctx, body) do
    Repo.transaction(fn ->
      {:ok, %{created: true, deployment: deployment}} =
        Deployments.start(ctx.project, ctx.key, body)

      send(parent, {:held, deployment.id})

      receive do
        :commit -> :ok
        :rollback -> Repo.rollback(:given_up)
      end
    end)
  end

  defp commit(holder) do
    send(holder.pid, :commit)
    assert {:ok, :ok} = Task.await(holder)
  end

  # Starts a deployment on its own connection and returns once PostgreSQL
  # reports that connection waiting for a lock.
  defp blocked_start(ctx, body) do
    parent = self()

    waiter =
      Task.async(fn ->
        unboxed(fn ->
          %{rows: [[backend]]} = Repo.query!("SELECT pg_backend_pid()")
          send(parent, {:backend, self(), backend})
          Deployments.start(ctx.project, ctx.key, body)
        end)
      end)

    pid = waiter.pid
    assert_receive {:backend, ^pid, backend}, 5_000
    await_lock(backend, System.monotonic_time(:millisecond) + 5_000)
    waiter
  end

  defp await_lock(backend, deadline) do
    %{rows: rows} =
      unboxed(fn ->
        Repo.query!("SELECT wait_event_type FROM pg_stat_activity WHERE pid = $1", [backend])
      end)

    cond do
      rows == [["Lock"]] ->
        :ok

      System.monotonic_time(:millisecond) >= deadline ->
        flunk("the second start did not wait for the first: #{inspect(rows)}")

      true ->
        await_lock(backend, deadline)
    end
  end

  defp stored_ids(ctx) do
    unboxed(fn ->
      Repo.all(from d in Deployment, where: d.project_id == ^ctx.project.id, select: d.id)
    end)
  end

  defp event_ids(ctx) do
    unboxed(fn ->
      Repo.all(
        from e in Event,
          where: e.project_id == ^ctx.project.id and e.type == "deployment_status_changed",
          select: fragment("?->>'deployment_id'", e.data)
      )
    end)
  end

  test "a start waits for an open one with its external_id, then repeats it", ctx do
    {holder, id} = hold_start(ctx, @body)
    same = blocked_start(ctx, @body)
    also_same = blocked_start(ctx, @body)
    commit(holder)

    for waiter <- [same, also_same],
        do: assert({:ok, %{created: false, deployment: %{id: ^id}}} = Task.await(waiter))

    assert stored_ids(ctx) == [id]
    assert event_ids(ctx) == [id]
  end

  test "simultaneous starts with different urls store one, and the rest conflict", ctx do
    url = &Map.put(@body, "url", "https://#{&1}.example.com")
    {holder, id} = hold_start(ctx, url.("a"))
    waiters = for name <- ["b", "c"], do: blocked_start(ctx, url.(name))
    commit(holder)

    for waiter <- waiters,
        do: assert({:error, {:external_id_conflict, ^id, ["url"]}} = Task.await(waiter))

    assert stored_ids(ctx) == [id]
    assert event_ids(ctx) == [id]
  end

  # The others wait for the open start because events of a project are
  # recorded one transaction at a time, not because of its external_id.
  test "simultaneous starts with one external_id in different environments all store", ctx do
    {holder, id} = hold_start(ctx, @body)

    waiters =
      for name <- ["staging", "qa"],
          do: {name, blocked_start(ctx, %{@body | "environment" => name})}

    commit(holder)

    others =
      for {name, waiter} <- waiters do
        assert {:ok, %{created: true, deployment: %{environment: ^name, id: other}}} =
                 Task.await(waiter)

        other
      end

    ids = Enum.sort([id | others])
    assert ids == Enum.uniq(ids)
    assert Enum.sort(stored_ids(ctx)) == ids
    assert Enum.sort(event_ids(ctx)) == ids
  end

  test "a start that waited for one that rolls back stores its own", ctx do
    {holder, rolled_back} = hold_start(ctx, @body)
    waiter = blocked_start(ctx, @body)
    send(holder.pid, :rollback)
    assert {:error, :given_up} = Task.await(holder)

    assert {:ok, %{created: true, deployment: %{id: id}}} = Task.await(waiter)
    assert id != rolled_back
    assert stored_ids(ctx) == [id]
    assert event_ids(ctx) == [id]
  end

  # A pool like the application's: outside the sandbox, with its own options.
  defp start_pool(opts) do
    start_supervised!(
      {Repo, [name: nil, pool: DBConnection.ConnectionPool, pool_size: 1] ++ opts}
    )
  end

  defp on_pool(repo, fun) do
    previous = Repo.put_dynamic_repo(repo)

    try do
      fun.()
    after
      Repo.put_dynamic_repo(previous)
    end
  end

  defp post_start(ctx, repo, body, path \\ "/deployments") do
    on_pool(repo, fn ->
      ctx.token
      |> api_conn()
      |> post_json("/api/v1/projects/#{ctx.project.slug}#{path}", body)
    end)
  end

  defp get_with_body(ctx, repo, body, path) do
    on_pool(repo, fn ->
      ctx.token
      |> api_conn()
      |> put_req_header("content-type", "application/json")
      |> get("/api/v1/projects/#{ctx.project.slug}#{path}", Jason.encode!(body))
    end)
  end

  defp assert_unavailable(conn) do
    assert json_response(conn, 503) == %{
             "errors" => %{
               "detail" =>
                 "The database did not answer in time, so the deployment may or may not be " <>
                   "stored; send the same body again, which never stores a second one"
             }
           }

    assert get_resp_header(conn, "retry-after") == ["1"]
  end

  describe "a database call that times out" do
    # The default timeout is 1 second instead of 15.
    setup do
      %{impatient: start_pool(timeout: 1_000)}
    end

    test "is 503 with retry-after, and the same body is safe to send again", ctx do
      {holder, id} = hold_start(ctx, @body)

      started = System.monotonic_time(:millisecond)
      {conn, _log} = with_log(fn -> post_start(ctx, ctx.impatient, @body) end)
      elapsed = System.monotonic_time(:millisecond) - started

      assert_unavailable(conn)
      # The pool's 1 second applies: the start sets no longer timeout of its own.
      assert elapsed < 5_000

      commit(holder)

      assert %{"data" => %{"id" => ^id}} =
               ctx |> post_start(ctx.impatient, @body) |> json_response(200)

      assert stored_ids(ctx) == [id]
      assert event_ids(ctx) == [id]
    end

    test "stays 500 for a start without an external_id", ctx do
      {holder, _id} = hold_start(ctx, @body)
      body = Map.delete(@body, "external_id")

      capture_log(fn ->
        assert_error_sent 500, fn -> post_start(ctx, ctx.impatient, body) end
      end)

      commit(holder)
    end

    test "the application's pool gives up after 15 seconds" do
      assert Keyword.get(Repo.config(), :timeout, 15_000) <= 15_000
    end
  end

  describe "another transient failure while a start is stored" do
    test "a dropped connection is 503 with an external_id", ctx do
      {holder, id} = hold_start(ctx, @body)
      ports = Port.list()
      pool = start_pool([])
      %{rows: [[backend]]} = on_pool(pool, fn -> Repo.query!("SELECT pg_backend_pid()") end)
      [socket] = for port <- Port.list() -- ports, {:ok, _} <- [:inet.peername(port)], do: port

      {conn, _log} =
        with_log(fn ->
          request = Task.async(fn -> post_start(ctx, pool, @body) end)
          await_lock(backend, System.monotonic_time(:millisecond) + 5_000)
          # Closing our end is a DBConnection.ConnectionError. Terminating the
          # backend would be SQLSTATE 57P01.
          :ok = :gen_tcp.shutdown(socket, :read_write)
          Task.await(request)
        end)

      assert_unavailable(conn)
      commit(holder)
      assert stored_ids(ctx) == [id]
    end

    test "a deadlock is 503 with an external_id", ctx do
      # The trigger lives in a sandbox transaction, which rolls it back.
      :ok = Sandbox.checkout(Repo)

      Repo.query!("""
      CREATE FUNCTION deployment_test_deadlock() RETURNS trigger AS $$
      BEGIN RAISE EXCEPTION 'forced deadlock' USING ERRCODE = '40P01'; END $$ LANGUAGE plpgsql
      """)

      Repo.query!("""
      CREATE TRIGGER deployment_test_deadlock BEFORE INSERT ON deployments
      FOR EACH ROW EXECUTE FUNCTION deployment_test_deadlock()
      """)

      conn = post_start(ctx, Repo, @body)
      :ok = Sandbox.checkin(Repo)

      assert_unavailable(conn)
      assert stored_ids(ctx) == []
    end
  end

  # Locks `table` in `mode` on its own connection until `release_lock/1`.
  defp hold_lock(table, mode) do
    parent = self()
    holder = Task.async(fn -> unboxed(fn -> lock_and_hold(parent, table, mode) end) end)
    assert_receive :locked, 5_000
    holder
  end

  defp lock_and_hold(parent, table, mode) do
    Repo.transaction(fn ->
      Repo.query!("LOCK TABLE #{table} IN #{mode} MODE")
      send(parent, :locked)

      receive do
        :release -> :ok
      end
    end)
  end

  defp release_lock(holder) do
    send(holder.pid, :release)
    assert {:ok, :ok} = Task.await(holder)
  end

  defp assert_raises_500(ctx, pool, body, path \\ "/deployments"),
    do: assert_error_sent(500, fn -> post_start(ctx, pool, body, path) end)

  describe "a database failure before the start is stored" do
    @unnamed Map.delete(@body, "external_id")

    # SHARE lets the key be read and stops the update of its last_used_at.
    for {lookup, table, mode} <- [
          {"key lookup", "api_keys", "ACCESS EXCLUSIVE"},
          {"key's last use", "api_keys", "SHARE"},
          {"project lookup", "projects", "ACCESS EXCLUSIVE"}
        ],
        # The wait for the lock ends with SQLSTATE 55P03 or 57014.
        setting <- [:lock_timeout, :statement_timeout] do
      test "in the #{lookup} by #{setting} is 503 only with an external_id", ctx do
        pool = start_pool(parameters: [{unquote(setting), "50ms"}])
        holder = hold_lock(unquote(table), unquote(mode))

        capture_log(fn ->
          ctx |> post_start(pool, @body) |> assert_unavailable()

          for body <- [@unnamed, Map.put(@body, "external_id", nil), "{", [@body]],
              do: assert_raises_500(ctx, pool, body)

          # Every other route keeps its 500, whatever its body holds.
          for path <- ["/releases", "/deployments/#{Ecto.UUID.generate()}/status"],
              do: assert_raises_500(ctx, pool, @body, path)

          assert_error_sent 500, fn -> get_with_body(ctx, pool, @body, "/deployments") end
        end)

        release_lock(holder)
        assert stored_ids(ctx) == []
        # Off the pool, whose statement timeout could stop a slow start.
        assert unboxed(fn -> post_start(ctx, Repo, @body) end) |> json_response(201)
      end
    end

    test "is 503 only with an external_id when no connection can be made", ctx do
      capture_log(fn ->
        pool = start_pool(hostname: "127.0.0.1", port: 1, queue_target: 10, queue_interval: 50)
        ctx |> post_start(pool, @body) |> assert_unavailable()
        assert_raises_500(ctx, pool, @unnamed)
      end)
    end

    test "stays 500 with an external_id when the failure is not transient", ctx do
      # Without the public schema, the key lookup is SQLSTATE 42P01.
      pool = start_pool(parameters: [search_path: "pg_catalog"])
      capture_log(fn -> assert_raises_500(ctx, pool, @body) end)
    end
  end
end
