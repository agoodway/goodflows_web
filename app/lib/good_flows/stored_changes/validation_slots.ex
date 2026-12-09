defmodule GoodFlows.StoredChanges.ValidationSlots do
  @moduledoc """
  Bounds how many stored change validations run at once on this node:
  `:stored_change_validation_slots`, default the number of schedulers.
  One account holds at most half of them, and at least 1.

  `acquire/1` blocks the calling process until it holds a slot for the
  account, or answers `:busy` at once when the account already holds its
  share. The slot is released when the process exits, so a validation
  task that is killed at its time limit, waiting or running, frees its
  slot or its place in the queue. Waiters are served in arrival order,
  passing over a waiter whose account holds its share when a slot frees.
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

  @doc "The number of slots one account may hold: half of `limit/0`, and at least 1."
  @spec account_limit() :: pos_integer()
  def account_limit, do: max(div(limit(), 2), 1)

  @doc """
  Blocks until the calling process holds a slot for `account_id`, which
  it holds until it exits, or returns `:busy` when the account already
  holds `account_limit/0` slots.
  """
  @spec acquire(Ecto.UUID.t()) :: :ok | :busy
  def acquire(account_id),
    do: GenServer.call(__MODULE__, {:acquire, self(), account_id}, :infinity)

  @impl GenServer
  def init(:ok), do: {:ok, %{holders: %{}, held: %{}, queue: []}}

  @impl GenServer
  def handle_call({:acquire, pid, account_id}, from, state) do
    cond do
      held(state, account_id) >= account_limit() ->
        {:reply, :busy, state}

      map_size(state.holders) < limit() ->
        ref = Process.monitor(pid)
        {:reply, :ok, hold(state, ref, account_id)}

      true ->
        ref = Process.monitor(pid)
        {:noreply, %{state | queue: state.queue ++ [{ref, account_id, from}]}}
    end
  end

  @impl GenServer
  def handle_info({:DOWN, ref, :process, _pid, _reason}, state) do
    case Map.pop(state.holders, ref) do
      {nil, _holders} ->
        {:noreply, %{state | queue: Enum.reject(state.queue, &match?({^ref, _, _}, &1))}}

      {account_id, holders} ->
        held =
          case held(state, account_id) do
            1 -> Map.delete(state.held, account_id)
            n -> Map.put(state.held, account_id, n - 1)
          end

        {:noreply, grant(%{state | holders: holders, held: held})}
    end
  end

  defp held(state, account_id), do: Map.get(state.held, account_id, 0)

  defp hold(state, ref, account_id) do
    %{
      state
      | holders: Map.put(state.holders, ref, account_id),
        held: Map.update(state.held, account_id, 1, &(&1 + 1))
    }
  end

  defp grant(state) do
    share = account_limit()

    with true <- map_size(state.holders) < limit(),
         {ref, account_id, from} = waiter <-
           Enum.find(state.queue, fn {_ref, account_id, _from} ->
             held(state, account_id) < share
           end) do
      GenServer.reply(from, :ok)
      grant(hold(%{state | queue: List.delete(state.queue, waiter)}, ref, account_id))
    else
      _none -> state
    end
  end
end
