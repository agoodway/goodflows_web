defmodule GoodFlowsWeb.PublicDownloadLimiter do
  @moduledoc """
  Node-local fixed windows shared by public downloads. One owner serializes
  admission at the capacity boundary. Equal window lengths let us prune in
  insertion order without scanning the table when full.
  """
  use GenServer

  @doc "Starts the ETS owner with the configured request budget and window."
  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  @doc "Consumes one request or returns seconds until admission can be retried."
  def check(ip, server \\ __MODULE__), do: GenServer.call(server, ip)

  @impl true
  def init(opts) do
    opts = Keyword.merge(Application.fetch_env!(:good_flows, __MODULE__), opts)

    state = %{
      max: Keyword.fetch!(opts, :max),
      window: Keyword.fetch!(opts, :window_seconds) * 1000,
      capacity: Keyword.get(opts, :capacity, 100_000),
      now: Keyword.get(opts, :now, fn -> System.monotonic_time(:millisecond) end),
      table: :ets.new(__MODULE__, [:private]),
      expiry: :queue.new()
    }

    schedule(state)
    {:ok, state}
  end

  @impl true
  def handle_call(ip, _from, state) do
    now = state.now.()
    state = prune(state, now)

    case :ets.lookup(state.table, ip) do
      [] ->
        admit(state, ip, now)

      [{_, count, until}] when count >= state.max ->
        limited(state, until - now)

      _ ->
        :ets.update_counter(state.table, ip, {2, 1})
        {:reply, :ok, state}
    end
  end

  defp admit(state, ip, now) do
    if :ets.info(state.table, :size) < state.capacity do
      until = now + state.window
      :ets.insert(state.table, {ip, 1, until})
      {:reply, :ok, %{state | expiry: :queue.in({until, ip}, state.expiry)}}
    else
      {until, _} = :queue.get(state.expiry)
      limited(state, until - now)
    end
  end

  defp limited(state, ms), do: {:reply, {:limited, div(ms + 999, 1000)}, state}

  @impl true
  def handle_info(:prune, state) do
    schedule(state)
    {:noreply, prune(state, state.now.())}
  end

  defp schedule(state), do: Process.send_after(self(), :prune, min(state.window, 60_000))

  defp prune(state, now) do
    case :queue.peek(state.expiry) do
      {:value, {until, ip}} when until <= now ->
        :ets.delete(state.table, ip)
        prune(%{state | expiry: :queue.drop(state.expiry)}, now)

      _ ->
        state
    end
  end
end
