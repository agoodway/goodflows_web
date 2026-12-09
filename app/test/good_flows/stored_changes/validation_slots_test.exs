defmodule GoodFlows.StoredChanges.ValidationSlotsTest do
  # The slots are one node-wide server sized by an application setting,
  # so these run alone.
  use ExUnit.Case, async: false

  alias GoodFlows.StoredChanges.ValidationSlots

  setup do
    on_exit(fn -> Application.delete_env(:good_flows, :stored_change_validation_slots) end)
  end

  defp slots(n), do: Application.put_env(:good_flows, :stored_change_validation_slots, n)

  # A process that asks for a slot for `account`, reports the answer and
  # keeps what it got until it is stopped. It returns once the server has
  # handled the request, so holders started one after another arrive in
  # that order.
  defp holder(account) do
    test = self()

    pid =
      spawn(fn ->
        answer = ValidationSlots.acquire(account)
        send(test, {:acquired, self(), answer})

        receive do
          :stop -> :ok
        end
      end)

    on_exit(fn -> Process.exit(pid, :kill) end)
    await_arrival(pid)
    pid
  end

  # The server monitors every caller it grants or queues; a `:busy` caller
  # is answered without a monitor.
  defp await_arrival(pid) do
    {:monitors, monitors} = Process.info(Process.whereis(ValidationSlots), :monitors)
    {:messages, messages} = Process.info(self(), :messages)

    unless {:process, pid} in monitors or
             Enum.any?(messages, &match?({:acquired, ^pid, _answer}, &1)) do
      Process.sleep(1)
      await_arrival(pid)
    end
  end

  defp answer(pid) do
    assert_receive {:acquired, ^pid, answer}, 1_000
    answer
  end

  defp stop(pid) do
    ref = Process.monitor(pid)
    send(pid, :stop)
    assert_receive {:DOWN, ^ref, :process, ^pid, _reason}
  end

  # Kills a waiter and returns once the server has seen it exit.
  defp kill(pid) do
    ref = Process.monitor(pid)
    Process.exit(pid, :kill)
    assert_receive {:DOWN, ^ref, :process, ^pid, _reason}
    await_departure(pid)
  end

  defp await_departure(pid) do
    {:monitors, monitors} = Process.info(Process.whereis(ValidationSlots), :monitors)

    if {:process, pid} in monitors do
      Process.sleep(1)
      await_departure(pid)
    end
  end

  test "an account holds at most half of the slots; one more waits for its own slot" do
    slots(4)
    a = Ecto.UUID.generate()
    b = Ecto.UUID.generate()

    [a1, a2] = for _ <- 1..2, do: holder(a)
    assert answer(a1) == :ok
    assert answer(a2) == :ok

    a3 = holder(a)
    refute_receive {:acquired, ^a3, _answer}, 100

    b1 = holder(b)
    assert answer(b1) == :ok

    stop(a1)
    assert answer(a3) == :ok
  end

  test "an account at its share with as many waiting gets :busy at once; others are served" do
    slots(2)
    [a, b, c] = for _ <- 1..3, do: Ecto.UUID.generate()

    a1 = holder(a)
    assert answer(a1) == :ok
    a2 = holder(a)
    refute_receive {:acquired, ^a2, _answer}, 100

    assert answer(holder(a)) == :busy

    b1 = holder(b)
    assert answer(b1) == :ok
    c1 = holder(c)
    refute_receive {:acquired, _pid, _answer}, 100

    stop(b1)
    assert answer(c1) == :ok
    refute_receive {:acquired, ^a2, _answer}, 100

    stop(a1)
    assert answer(a2) == :ok

    a4 = holder(a)
    refute_receive {:acquired, ^a4, _answer}, 100
    stop(a2)
    assert answer(a4) == :ok
  end

  test "an account holding no slot while every slot is taken gets :busy past its share waiting" do
    slots(4)
    [a, b, c] = for _ <- 1..3, do: Ecto.UUID.generate()

    [b1, b2, c1, _c2] = for account <- [b, b, c, c], do: holder(account)
    refute_receive {:acquired, _pid, :busy}, 100

    [a1, a2] = for _ <- 1..2, do: holder(a)
    refute_receive {:acquired, ^a1, _answer}, 100
    refute_receive {:acquired, ^a2, _answer}, 0

    assert answer(holder(a)) == :busy
    assert answer(holder(a)) == :busy

    stop(b1)
    assert answer(a1) == :ok
    a3 = holder(a)
    assert answer(holder(a)) == :busy

    stop(b2)
    assert answer(a2) == :ok
    stop(c1)
    refute_receive {:acquired, ^a3, _answer}, 100

    stop(a1)
    assert answer(a3) == :ok
  end

  test "with 3 slots an account holds 1; its second waits while slots are free" do
    slots(3)
    a = Ecto.UUID.generate()
    b = Ecto.UUID.generate()

    a1 = holder(a)
    assert answer(a1) == :ok

    a2 = holder(a)
    refute_receive {:acquired, ^a2, _answer}, 100

    b1 = holder(b)
    assert answer(b1) == :ok

    stop(a1)
    assert answer(a2) == :ok
  end

  test "an account holds at least 1 slot when the server has 1" do
    slots(1)
    a = Ecto.UUID.generate()
    b = Ecto.UUID.generate()

    a1 = holder(a)
    assert answer(a1) == :ok
    a2 = holder(a)
    refute_receive {:acquired, ^a2, _answer}, 100

    stop(a1)
    assert answer(a2) == :ok

    b1 = holder(b)
    refute_receive {:acquired, ^b1, _answer}, 100

    stop(a2)
    assert answer(b1) == :ok
  end

  test "a waiter at its account's share is passed over for another account's waiter" do
    slots(3)
    [a, b, c, d] = for _ <- 1..4, do: Ecto.UUID.generate()

    a1 = holder(a)
    assert answer(a1) == :ok
    a2 = holder(a)
    refute_receive {:acquired, ^a2, _answer}, 100

    [b1, c1] = for account <- [b, c], do: holder(account)
    for pid <- [b1, c1], do: assert(answer(pid) == :ok)

    d1 = holder(d)
    refute_receive {:acquired, _pid, _answer}, 100

    stop(b1)
    assert answer(d1) == :ok
    refute_receive {:acquired, ^a2, _answer}, 100

    stop(a1)
    assert answer(a2) == :ok
  end

  test "a waiter that exits leaves the queue" do
    slots(1)
    a = Ecto.UUID.generate()
    b = Ecto.UUID.generate()

    a1 = holder(a)
    assert answer(a1) == :ok
    a2 = holder(a)
    b1 = holder(b)
    refute_receive {:acquired, _pid, _answer}, 100

    kill(a2)

    stop(a1)
    assert answer(b1) == :ok
  end

  test "a waiter that exits stops counting toward its account's waiting callers" do
    slots(4)
    a = Ecto.UUID.generate()

    [a1, a2] = for _ <- 1..2, do: holder(a)
    for pid <- [a1, a2], do: assert(answer(pid) == :ok)
    [a3, a4] = for _ <- 1..2, do: holder(a)
    assert answer(holder(a)) == :busy

    kill(a4)

    a5 = holder(a)
    refute_receive {:acquired, _pid, _answer}, 100

    stop(a1)
    assert answer(a3) == :ok
    stop(a2)
    assert answer(a5) == :ok
  end

  test "waiters that exit from anywhere in the queue are passed over in arrival order" do
    slots(6)
    [a, b, c, d] = for _ <- 1..4, do: Ecto.UUID.generate()

    [a1, a2, a3 | ds] = for account <- [a, a, a, d, d, d], do: holder(account)
    for pid <- [a1, a2, a3 | ds], do: assert(answer(pid) == :ok)

    [b1, c1, b2, b3] = for account <- [b, c, b, b], do: holder(account)
    refute_receive {:acquired, _pid, _answer}, 100

    kill(b1)
    kill(b3)

    stop(a1)
    assert answer(c1) == :ok
    stop(a2)
    assert answer(b2) == :ok

    state = :sys.get_state(ValidationSlots)
    refute Map.has_key?(state.waiting, b)
    refute Map.has_key?(state.queued, b)

    b4 = holder(b)
    refute_receive {:acquired, ^b4, _answer}, 100
    stop(a3)
    assert answer(b4) == :ok
  end

  test "a freed slot passes over a waiting account that holds its half" do
    slots(4)
    [a, b, c] = for _ <- 1..3, do: Ecto.UUID.generate()

    [a1, b1, b2, c1] = for account <- [a, b, b, c], do: holder(account)
    for pid <- [a1, b1, b2, c1], do: assert(answer(pid) == :ok)

    a2 = holder(a)
    a3 = holder(a)
    c2 = holder(c)
    refute_receive {:acquired, _pid, _answer}, 100

    stop(b1)
    assert answer(a2) == :ok

    stop(b2)
    assert answer(c2) == :ok
    refute_receive {:acquired, ^a3, _answer}, 100

    stop(a1)
    assert answer(a3) == :ok
  end
end
