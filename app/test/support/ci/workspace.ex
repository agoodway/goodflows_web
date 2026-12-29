defmodule GoodFlows.CI.Workspace do
  @moduledoc """
  A scratch directory of one CI check under this checkout's build directory,
  removed when the check ends.

  goodflows stops a job with SIGKILL, so a check cannot always clean up after
  itself. Its name holds the check's OS process id, and the next check of this
  checkout sweeps what a dead one left behind.
  """

  @doc "Runs `fun` with the path of a new, empty directory for `check`."
  @spec with_dir(String.t(), (Path.t() -> result)) :: result when result: var
  def with_dir(check, fun) do
    root = Path.join([Mix.Project.build_path(), "ci", check])

    root
    |> Path.join("*")
    |> Path.wildcard()
    |> Enum.filter(&abandoned?/1)
    |> Enum.each(&File.rm_rf!/1)

    dir = Path.join(root, System.pid())
    File.rm_rf!(dir)
    File.mkdir_p!(dir)

    try do
      fun.(dir)
    after
      File.rm_rf!(dir)
    end
  end

  @doc """
  Whether the process that `name`, a path or a database name, ends in is gone.
  """
  @spec abandoned?(String.t()) :: boolean()
  def abandoned?(name) do
    [pid] = Regex.run(~r/\d*\z/, name)
    pid != "" and match?({_, 1}, System.cmd("ps", ["-p", pid], stderr_to_stdout: true))
  end
end
