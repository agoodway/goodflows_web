defmodule GoodFlows.CI.Command do
  @moduledoc """
  Runs a command that must not see this process's environment and must not
  hang, which `System.cmd/3` can do neither of.
  """

  @timeout to_timeout(minute: 1)
  @shown_bytes 2_000

  @doc """
  Runs `executable`, an absolute path. Returns its output, or why it failed.

  Options: `:cd`, `:env` (a map, the whole environment; default empty) and
  `:timeout` in milliseconds (default a minute), after which it is killed.
  """
  @spec run(Path.t(), [String.t()], keyword()) :: {:ok, String.t()} | {:error, String.t()}
  def run(executable, args, opts \\ []) do
    timeout = Keyword.get(opts, :timeout, @timeout)

    port =
      Port.open({:spawn_executable, executable}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        args: args,
        cd: Keyword.get(opts, :cd, File.cwd!()),
        env: only(Keyword.get(opts, :env, %{}))
      ])

    # nil when the command has already ended.
    os_pid = Port.info(port, :os_pid)

    case collect(port, "", System.monotonic_time(:millisecond) + timeout) do
      {:exited, 0, output} ->
        {:ok, output}

      {:exited, status, output} ->
        {:error, "exited #{status}: #{tail(output)}"}

      {:stuck, output} ->
        with {:os_pid, pid} <- os_pid,
             do: System.cmd("kill", ["-KILL", to_string(pid)], stderr_to_stdout: true)

        {:error, "did not finish within #{timeout / 1000} s and was stopped: #{tail(output)}"}
    end
  end

  defp collect(port, output, deadline) do
    receive do
      {^port, {:data, data}} -> collect(port, output <> data, deadline)
      {^port, {:exit_status, status}} -> {:exited, status, output}
    after
      max(deadline - System.monotonic_time(:millisecond), 0) -> {:stuck, output}
    end
  end

  # A port adds to this process's environment, so every other name is unset.
  defp only(env) do
    unset = for {name, _value} <- System.get_env(), do: {to_charlist(name), false}
    set = for {name, value} <- env, do: {to_charlist(name), to_charlist(value)}
    unset ++ set
  end

  defp tail(output) do
    output = String.trim(output)

    if byte_size(output) > @shown_bytes,
      do: "…" <> String.slice(output, -@shown_bytes..-1//1),
      else: output
  end
end
