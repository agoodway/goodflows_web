defmodule GoodFlows.StoredChanges.ValidationSlots do
  @moduledoc """
  Bounds how many stored change validations run at once on this node:
  `:stored_change_validation_slots`, default the number of schedulers.
  One account holds at most half of them, and at least 1.

  `acquire/1` blocks the calling process until it holds a slot for the
  account. A caller whose account already holds its share waits like one
  that finds every slot taken, unless its account already has as many
  callers waiting as it may hold slots, whatever it holds: then it gets
  `:busy` at once, since it could start only after those callers had
  started and its account held its share. One account flooding the
  server therefore never has more than its share waiting.
  The slot is released when the process exits, so a validation task that
  is killed at its time limit, waiting or running, frees its slot or its
  place in the queue. Waiters are served in arrival order, passing over a
  waiter whose account holds its share when a slot frees.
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
  it holds until it exits. While the account holds `account_limit/0`
  slots, or every slot is taken, the caller waits; it gets `:busy` at
  once when the account already has `account_limit/0` callers waiting.
  """
  @spec acquire(Ecto.UUID.t()) :: :ok | :busy
  def acquire(account_id),
    do: GenServer.call(__MODULE__, {:acquire, self(), account_id}, :infinity)

  # `waiting` keeps one FIFO of `{seq, ref, from}` per account, `waiters`
  # maps a live waiter's monitor ref to its account, and `queued` counts
  # each account's live waiters. A waiter that exits only leaves `waiters`
  # and `queued`: its entry stays in the queue until it reaches the head,
  # so a DOWN costs O(1) however long the queue is. A queue's head is
  # always a live waiter, and an account with no live waiter has no queue.
  @impl GenServer
  def init(:ok),
    do: {:ok, %{holders: %{}, held: %{}, waiting: %{}, waiters: %{}, queued: %{}, seq: 0}}

  @impl GenServer
  def handle_call({:acquire, pid, account_id}, from, state) do
    share = account_limit()

    cond do
      map_size(state.holders) < limit() and held(state, account_id) < share ->
        {:reply, :ok, hold(state, Process.monitor(pid), account_id)}

      waiting(state, account_id) >= share ->
        {:reply, :busy, state}

      true ->
        {:noreply, enqueue(state, Process.monitor(pid), account_id, from)}
    end
  end

  @impl GenServer
  def handle_info({:DOWN, ref, :process, _pid, _reason}, state) do
    case Map.pop(state.holders, ref) do
      {nil, _holders} ->
        {:noreply, leave(state, ref)}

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

  defp waiting(state, account_id), do: Map.get(state.queued, account_id, 0)

  defp hold(state, ref, account_id) do
    %{
      state
      | holders: Map.put(state.holders, ref, account_id),
        held: Map.update(state.held, account_id, 1, &(&1 + 1))
    }
  end

  defp enqueue(state, ref, account_id, from) do
    entry = {state.seq, ref, from}

    %{
      state
      | waiting:
          Map.update(state.waiting, account_id, :queue.from_list([entry]), &:queue.in(entry, &1)),
        waiters: Map.put(state.waiters, ref, account_id),
        queued: Map.update(state.queued, account_id, 1, &(&1 + 1)),
        seq: state.seq + 1
    }
  end

  defp leave(state, ref) do
    case Map.pop(state.waiters, ref) do
      {nil, _waiters} -> state
      {account_id, waiters} -> unqueue(%{state | waiters: waiters}, account_id)
    end
  end

  # Takes one live waiter off `account_id`'s count after it left `waiters`,
  # and drops the dead entries at the head of the account's queue.
  defp unqueue(state, account_id) do
    case waiting(state, account_id) do
      1 ->
        %{
          state
          | waiting: Map.delete(state.waiting, account_id),
            queued: Map.delete(state.queued, account_id)
        }

      n ->
        queue = drop_dead(Map.fetch!(state.waiting, account_id), state.waiters)

        %{
          state
          | waiting: Map.put(state.waiting, account_id, queue),
            queued: Map.put(state.queued, account_id, n - 1)
        }
    end
  end

  defp drop_dead(queue, waiters) do
    {:value, {_seq, ref, _from}} = :queue.peek(queue)

    if Map.has_key?(waiters, ref),
      do: queue,
      else: drop_dead(:queue.drop(queue), waiters)
  end

  # Grants free slots to the earliest waiter, by arrival, whose account
  # holds less than its share.
  defp grant(state) do
    share = account_limit()

    next =
      if map_size(state.holders) < limit() do
        state.waiting
        |> Enum.filter(fn {account_id, _queue} -> held(state, account_id) < share end)
        |> Enum.map(fn {account_id, queue} -> {:queue.get(queue), account_id} end)
        |> Enum.min_by(fn {{seq, _ref, _from}, _account_id} -> seq end, fn -> nil end)
      end

    case next do
      nil ->
        state

      {{_seq, ref, from}, account_id} ->
        GenServer.reply(from, :ok)
        state = unqueue(%{state | waiters: Map.delete(state.waiters, ref)}, account_id)
        grant(hold(state, ref, account_id))
    end
  end
end
