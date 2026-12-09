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
  # keeps what it got until it is stopped.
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
    pid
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

  test "an account holds at most half of the slots; one more is refused at once" do
    slots(4)
    a = Ecto.UUID.generate()
    b = Ecto.UUID.generate()

    [a1, a2] = for _ <- 1..2, do: holder(a)
    assert answer(a1) == :ok
    assert answer(a2) == :ok

    assert answer(holder(a)) == :busy

    b1 = holder(b)
    assert answer(b1) == :ok

    stop(a1)
    assert answer(holder(a)) == :ok
  end

  test "an account holds at least 1 slot when the server has 1" do
    slots(1)
    a = Ecto.UUID.generate()
    b = Ecto.UUID.generate()

    a1 = holder(a)
    assert answer(a1) == :ok
    assert answer(holder(a)) == :busy

    b1 = holder(b)
    refute_receive {:acquired, ^b1, _answer}, 100

    stop(a1)
    assert answer(b1) == :ok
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
