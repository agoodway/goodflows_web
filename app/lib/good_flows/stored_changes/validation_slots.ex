defmodule GoodFlows.StoredChanges.ValidationSlots do
  @moduledoc """
  Bounds how many stored change validations run at once on this node:
  `:stored_change_validation_slots`, default the number of schedulers.

  `acquire/0` blocks the calling process until it holds a slot. The slot
  is released when the process exits, so a validation task that is killed
  at its time limit, waiting or running, frees its slot or its place in
  the queue. Waiters are served in arrival order.
  """
  use GenServer

  @doc false
  def start_link(opts),
    do: GenServer.start_link(__MODULE__, :ok, Keyword.put_new(opts, :name, __MODULE__))

  @doc "The configured number of slots."
  @spec limit() :: pos_integer()
  def limit,
    do:
      Application.get_env(
        :good_flows,
        :stored_change_validation_slots,
        System.schedulers_online()
      )

  @doc "Blocks until the calling process holds a slot; it holds it until it exits."
  @spec acquire() :: :ok
  def acquire, do: GenServer.call(__MODULE__, {:acquire, self()}, :infinity)

  @impl GenServer
  def init(:ok), do: {:ok, %{holders: MapSet.new(), queue: :queue.new()}}

  @impl GenServer
  def handle_call({:acquire, pid}, from, state) do
    ref = Process.monitor(pid)

    if MapSet.size(state.holders) < limit(),
      do: {:reply, :ok, %{state | holders: MapSet.put(state.holders, ref)}},
      else: {:noreply, %{state | queue: :queue.in({ref, from}, state.queue)}}
  end

  @impl GenServer
  def handle_info({:DOWN, ref, :process, _pid, _reason}, state) do
    if MapSet.member?(state.holders, ref) do
      {:noreply, grant(%{state | holders: MapSet.delete(state.holders, ref)})}
    else
      {:noreply, %{state | queue: :queue.filter(fn {r, _from} -> r != ref end, state.queue)}}
    end
  end

  defp grant(state) do
    if MapSet.size(state.holders) < limit() do
      case :queue.out(state.queue) do
        {{:value, {ref, from}}, queue} ->
          GenServer.reply(from, :ok)
          grant(%{state | holders: MapSet.put(state.holders, ref), queue: queue})

        {:empty, _queue} ->
          state
      end
    else
      state
    end
  end
end
