defmodule GoodFlows.AdmissionTest do
  use ExUnit.Case, async: true

  alias GoodFlows.Admission

  defmodule LateServer do
    # An admission server that grants a slot inside `around`, a function that
    # gets the grant as a function and can pause or exit before or after it.
    use GenServer

    @impl GenServer
    def init({name, around}) do
      {:ok, state} = Admission.init(name)
      {:ok, {state, around}}
    end

    @impl GenServer
    def handle_call(:in_use = request, from, {state, around}) do
      {:reply, reply, state} = Admission.handle_call(request, from, state)
      {:reply, reply, {state, around}}
    end

    def handle_call(request, from, {state, around}) do
      # The deadline was checked before the pause.
      request = put_elem(request, tuple_size(request) - 1, :infinity)

      {:reply, {:ok, _slot} = reply, state} =
        around.(fn -> Admission.handle_call(request, from, state) end)

      {:reply, reply, {state, around}}
    end

    @impl GenServer
    def handle_cast(request, {state, around}) do
      {:noreply, state} = Admission.handle_cast(request, state)
      {:noreply, {state, around}}
    end
  end

  @caps [node: 3, account: 2]

  setup ctx do
    %{name: Module.concat(__MODULE__, "Slots#{ctx.line}")}
  end

  # Holds a slot from another process, which is returned with the slot.
  defp hold(name, account) do
    test = self()

    holder =
      spawn_link(fn ->
        send(test, {:slot, Admission.acquire(name, account, @caps)})
        Process.sleep(:infinity)
      end)

    assert_receive {:slot, {:ok, slot}}
    Process.unlink(holder)
    on_exit(fn -> Process.exit(holder, :kill) end)
    {holder, slot}
  end

  defp kill(pid) do
    monitor = Process.monitor(pid)
    Process.exit(pid, :kill)
    assert_receive {:DOWN, ^monitor, :process, ^pid, _reason}
  end

  defp restarted?(name, old), do: eventually(fn -> Process.whereis(name) not in [nil, old] end)

  defp eventually(fun, attempts \\ 100) do
    cond do
      fun.() ->
        true

      attempts == 0 ->
        false

      true ->
        Process.sleep(10)
        eventually(fun, attempts - 1)
    end
  end

  test "a restarted server counts the holders that are alive, and frees their slots", %{
    name: name
  } do
    server = start_supervised!({Admission, name: name})
    {_first, first_slot} = hold(name, "a")
    {second, _slot} = hold(name, "a")
    {third, _slot} = hold(name, "b")

    # Suspended, the supervisor starts no new server until it is resumed.
    supervisor = server |> Process.info(:links) |> elem(1) |> hd()
    :sys.suspend(supervisor)
    kill(server)
    assert Admission.acquire(name, "c", @caps) == :full
    :sys.resume(supervisor)
    assert restarted?(name, server)

    assert Admission.in_use(name) == 3
    assert Admission.acquire(name, "c", @caps) == :full

    kill(third)
    assert eventually(fn -> Admission.in_use(name) == 2 end)
    assert Admission.acquire(name, "a", @caps) == :full
    assert {:ok, slot} = Admission.acquire(name, "c", @caps)
    Admission.release(name, slot)

    Admission.release(name, first_slot)
    assert Admission.in_use(name) == 1
    assert Process.info(Process.whereis(name), :monitors) == {:monitors, [process: second]}
    kill(second)
    assert eventually(fn -> Admission.in_use(name) == 0 end)
  end

  test "slots that end while the server is down are free after its restart", %{name: name} do
    server = start_supervised!({Admission, name: name})
    {holder, _slot} = hold(name, "a")
    {:ok, slot} = Admission.acquire(name, "a", @caps)

    supervisor = server |> Process.info(:links) |> elem(1) |> hd()
    :sys.suspend(supervisor)
    kill(server)
    kill(holder)
    Admission.release(name, slot)
    :sys.resume(supervisor)

    assert restarted?(name, server)
    assert eventually(fn -> Admission.in_use(name) == 0 end)
  end

  describe "a grant the caller is not told of is given back" do
    # The table outlives the real server, whose name the late one takes.
    defp start_late(name, around) do
      {:ok, server} = Admission.start_link(name: name)
      GenServer.stop(server)
      {:ok, late} = GenServer.start(LateServer, {name, around}, name: name)
      on_exit(fn -> Process.exit(late, :kill) end)
      late
    end

    test "when the call times out after the grant", %{name: name} do
      start_late(name, fn grant ->
        granted = grant.()
        Process.sleep(1_200)
        granted
      end)

      assert Admission.acquire(name, "a", @caps) == :full
      # Answered once the late reply and the release are done.
      assert Admission.in_use(name) == 0
    end

    test "when the call times out before the grant", %{name: name} do
      start_late(name, fn grant ->
        Process.sleep(1_200)
        grant.()
      end)

      assert Admission.acquire(name, "a", @caps) == :full
      assert Admission.in_use(name) == 0
    end

    @tag :capture_log
    test "when the server crashes", %{name: name} do
      late =
        start_late(name, fn grant ->
          grant.()
          exit(:crash)
        end)

      monitor = Process.monitor(late)
      assert Admission.acquire(name, "a", @caps) == :full
      assert_receive {:DOWN, ^monitor, :process, ^late, _reason}, 5_000
      {:ok, _server} = Admission.start_link(name: name)
      assert Admission.in_use(name) == 0
    end
  end
end
