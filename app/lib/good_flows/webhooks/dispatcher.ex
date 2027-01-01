defmodule GoodFlows.Webhooks.Dispatcher do
  @moduledoc """
  Delivers webhooks from this node. Every `interval_ms` (default 1,000)
  it fans committed outbox rows out to deliveries
  (`GoodFlows.Webhooks.fan_out/1`), then leases webhooks with a due
  delivery (`GoodFlows.Webhooks.claim/3`) up to its free capacity and runs
  `GoodFlows.Webhooks.deliver/2` for each in its own task, so a slow
  receiver holds only its own task. It also leases service subscriptions
  whose verification ping is due (`GoodFlows.ServiceWebhooks.claim_probes/3`)
  and sends each ping the same way (`GoodFlows.ServiceWebhooks.probe/2`). Capacity is
  `config :good_flows, :webhook_max_concurrency` (default 20) per node.

  Every node runs one; outbox rows are taken with `SKIP LOCKED` and
  webhooks are leased, so nodes never send the same delivery at once. A
  lease that outlives a crashed node expires after 60 seconds. Not
  started in test (`config :good_flows, :webhook_dispatcher, false`);
  tests start one themselves.
  """
  use GenServer

  require Logger

  alias GoodFlows.ServiceWebhooks
  alias GoodFlows.Webhooks

  @default_interval_ms 1_000
  @default_max_concurrency 20

  @doc "Starts the dispatcher. Options: `:interval_ms`, `:max_concurrency`, `:name` (nil for none)."
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    case Keyword.get(opts, :name, __MODULE__) do
      nil -> GenServer.start_link(__MODULE__, opts)
      name -> GenServer.start_link(__MODULE__, opts, name: name)
    end
  end

  @impl GenServer
  def init(opts) do
    {:ok, tasks} = Task.Supervisor.start_link()

    state = %{
      interval_ms: Keyword.get(opts, :interval_ms, @default_interval_ms),
      max:
        Keyword.get_lazy(opts, :max_concurrency, fn ->
          Application.get_env(:good_flows, :webhook_max_concurrency, @default_max_concurrency)
        end),
      token: Ecto.UUID.generate(),
      tasks: tasks,
      running: %{}
    }

    schedule(state.interval_ms)
    {:ok, state}
  end

  @impl GenServer
  def handle_info(:tick, state) do
    state = dispatch(state)
    schedule(state.interval_ms)
    {:noreply, state}
  end

  def handle_info({ref, _result}, state) when is_reference(ref) do
    Process.demonitor(ref, [:flush])
    {:noreply, %{state | running: Map.delete(state.running, ref)}}
  end

  def handle_info({:DOWN, ref, :process, _pid, _reason}, state) do
    {:noreply, %{state | running: Map.delete(state.running, ref)}}
  end

  def handle_info(_message, state), do: {:noreply, state}

  defp dispatch(state) do
    now = DateTime.utc_now()
    _taken = Webhooks.fan_out(now)

    ids = Webhooks.claim(state.max - map_size(state.running), state.token, now)
    running = start(state, ids, &Webhooks.deliver/2)

    probes =
      ServiceWebhooks.claim_probes(state.max - map_size(running), state.token, now)

    running = start(%{state | running: running}, probes, &ServiceWebhooks.probe/2)

    %{state | running: running}
  rescue
    error ->
      Logger.warning("Webhook dispatch failed: #{Exception.message(error)}")
      state
  end

  defp start(state, ids, fun) do
    Enum.reduce(ids, state.running, fn id, running ->
      task = Task.Supervisor.async_nolink(state.tasks, fn -> fun.(id, state.token) end)
      Map.put(running, task.ref, id)
    end)
  end

  defp schedule(interval_ms), do: Process.send_after(self(), :tick, interval_ms)
end
