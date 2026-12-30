defmodule GoodFlows.Admission do
  @moduledoc """
  Per-node caps on concurrent work of one kind, such as test report uploads.

  Each kind of work has a server of its own, started under the name that
  callers pass to `acquire/3`, so a full kind never refuses another:

      {GoodFlows.Admission, name: GoodFlows.TestReports.RunTests}

  `acquire/3` grants a slot to the calling process or returns `:full` when
  the node or the account already holds as many slots as the caps allow. It
  never waits for a slot. The caller must `release/2` the slot; a slot is
  also released when its holder process exits, so a process that dies while
  it holds one cannot keep it.

  `acquire/3` also returns `:full` when the server cannot answer within one
  second. The caller then holds no slot, even when the server grants it late.
  `release/2` does not wait for the server.

  The slots are in an ETS table named like the server. The process that calls
  `start_link/1` owns it, which is the supervisor, so when the server crashes,
  its replacement still counts the slots of the holders that are alive.
  """
  use GenServer

  # A caller that cannot get an answer this quickly is told to retry.
  @acquire_timeout_ms 1_000

  @typedoc "The most slots held at once, on this node and by one account."
  @type caps :: [node: pos_integer(), account: pos_integer()]

  @doc false
  def child_spec(opts),
    do: %{id: Keyword.fetch!(opts, :name), start: {__MODULE__, :start_link, [opts]}}

  @doc "Starts the server of one kind of work, registered under `:name`."
  @spec start_link(name: atom()) :: GenServer.on_start()
  def start_link(opts) do
    name = Keyword.fetch!(opts, :name)
    if :ets.whereis(name) == :undefined, do: :ets.new(name, [:named_table, :public])
    GenServer.start_link(__MODULE__, name, name: name)
  end

  @doc """
  Takes a slot of the kind `name` for the calling process on behalf of
  `account_id`, or returns `:full` when a cap is reached or the server is
  unavailable.
  """
  @spec acquire(atom(), term(), caps()) :: {:ok, reference()} | :full
  def acquire(name, account_id, caps) do
    slot = make_ref()
    deadline = System.monotonic_time(:millisecond) + @acquire_timeout_ms
    request = {:acquire, slot, self(), account_id, caps[:node], caps[:account], deadline}

    try do
      GenServer.call(name, request, @acquire_timeout_ms)
    catch
      :exit, _reason ->
        # The server may have granted the slot, or may be about to.
        release(name, slot)
        :full
    end
  end

  @doc "Releases a slot taken by `acquire/3`. Releasing twice is harmless."
  @spec release(atom(), reference()) :: :ok
  def release(name, slot) do
    # Deleted here too, because the cast is lost while the server restarts.
    :ets.delete(name, slot)
    GenServer.cast(name, {:release, slot})
  end

  @doc "Number of slots of the kind `name` currently held."
  @spec in_use(atom()) :: non_neg_integer()
  def in_use(name), do: GenServer.call(name, :in_use)

  # The table has one `{slot, holder, account}` per slot. The state has the
  # monitor of each slot's holder.
  @impl GenServer
  def init(name) do
    monitors =
      Map.new(:ets.tab2list(name), fn {slot, pid, _account} -> {slot, monitor(pid, slot)} end)

    {:ok, %{name: name, monitors: monitors}}
  end

  @impl GenServer
  # A request seen after its deadline has already been answered `:full` by
  # the caller's timeout.
  def handle_call({:acquire, slot, pid, account, limit, account_limit, deadline}, _from, state) do
    held = :ets.tab2list(state.name)

    if System.monotonic_time(:millisecond) >= deadline or length(held) >= limit or
         Enum.count(held, fn {_slot, _pid, holder} -> holder == account end) >= account_limit do
      {:reply, :full, state}
    else
      :ets.insert(state.name, {slot, pid, account})
      {:reply, {:ok, slot}, put_in(state.monitors[slot], monitor(pid, slot))}
    end
  end

  def handle_call(:in_use, _from, state), do: {:reply, :ets.info(state.name, :size), state}

  @impl GenServer
  def handle_cast({:release, slot}, state), do: {:noreply, drop(state, slot)}

  @impl GenServer
  def handle_info({{:DOWN, slot}, _monitor, :process, _pid, _reason}, state),
    do: {:noreply, drop(state, slot)}

  defp monitor(pid, slot), do: Process.monitor(pid, tag: {:DOWN, slot})

  defp drop(state, slot) do
    :ets.delete(state.name, slot)
    {monitor, monitors} = Map.pop(state.monitors, slot)
    if monitor, do: Process.demonitor(monitor, [:flush])
    %{state | monitors: monitors}
  end
end
