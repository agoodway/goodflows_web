defmodule GoodFlows.BoundedReadHelpers do
  @moduledoc """
  What the tests of the reads that go through `GoodFlows.BoundedRead` share.
  Every function changes global state, so a test that uses one is not async.
  """

  import ExUnit.Assertions
  import ExUnit.Callbacks, only: [on_exit: 1]

  alias GoodFlows.Admission
  alias GoodFlows.Repo

  @doc "Sets `config :good_flows, key` until the test ends."
  def put_config(key, value) do
    previous = Application.fetch_env(:good_flows, key)
    Application.put_env(:good_flows, key, value)

    on_exit(fn ->
      case previous do
        {:ok, previous} -> Application.put_env(:good_flows, key, previous)
        :error -> Application.delete_env(:good_flows, key)
      end
    end)
  end

  @doc "Holds a slot of `account_id` for `kind` from another process, which is returned."
  def hold_slot(kind, account_id) do
    test = self()

    holder =
      spawn(fn ->
        {:ok, _slot} = Admission.acquire(kind, account_id, node: 1_000, account: 1_000)
        send(test, :holding)
        Process.sleep(:infinity)
      end)

    on_exit(fn -> Process.exit(holder, :kill) end)
    assert_receive :holding
    holder
  end

  @doc "Ends a `hold_slot/2` process and waits until `left` slots are held."
  def free_slot(kind, holder, left) do
    Process.exit(holder, :kill)
    assert eventually_in_use(kind, left)
  end

  @doc "Whether `kind` comes to hold `expected` slots within a second."
  def eventually_in_use(kind, expected, attempts \\ 100) do
    cond do
      Admission.in_use(kind) == expected ->
        true

      attempts == 0 ->
        false

      true ->
        Process.sleep(10)
        eventually_in_use(kind, expected, attempts - 1)
    end
  end

  @doc "Runs `fun` while every read and write of `table` waits for a lock."
  def while_locked(table \\ "test_reports", fun) do
    {:ok, locker} =
      Repo.config()
      |> Keyword.take([:username, :password, :hostname, :port, :database])
      |> Postgrex.start_link()

    Postgrex.transaction(locker, fn conn ->
      Postgrex.query!(conn, "LOCK TABLE #{table} IN ACCESS EXCLUSIVE MODE", [])
      fun.()
    end)
  end

  @doc """
  Makes reads of test reports fail with an error that is not transient, until
  the test ends and its transaction is rolled back.
  """
  def break_reads, do: Repo.query!("ALTER TABLE test_reports RENAME COLUMN payload TO broken")

  @doc "The `statement_timeout`s, in milliseconds, that queries set while `fun` runs."
  def statement_timeouts(fun) do
    test = self()
    handler = make_ref()

    :telemetry.attach(
      handler,
      [:good_flows, :repo, :query],
      fn _event, _measurements, metadata, _config ->
        with ["statement_timeout", limit] <- metadata.params, do: send(test, {handler, limit})
      end,
      nil
    )

    fun.()
    :telemetry.detach(handler)
    received(handler)
  end

  defp received(handler) do
    receive do
      {^handler, limit} -> [limit | received(handler)]
    after
      0 -> []
    end
  end

  @doc "Runs `fun` with a pool of connections to a database that cannot be reached."
  def without_database(fun) do
    options = [
      name: nil,
      pool: DBConnection.ConnectionPool,
      pool_size: 1,
      hostname: "127.0.0.1",
      port: 1,
      queue_target: 10,
      queue_interval: 50
    ]

    pool = ExUnit.Callbacks.start_supervised!({Repo, options})
    default = Repo.put_dynamic_repo(pool)

    try do
      fun.()
    after
      Repo.put_dynamic_repo(default)
    end
  end
end
