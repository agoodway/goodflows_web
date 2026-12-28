defmodule GoodFlows.CI.CommandTest do
  use ExUnit.Case, async: true

  alias GoodFlows.CI.Command

  @sh System.find_executable("sh")

  test "returns the output of a command that passes" do
    assert {:ok, "out\nerr\n"} = Command.run(@sh, ["-c", "echo out; echo err >&2"])
  end

  test "names the exit status and output of one that fails" do
    assert {:error, "exited 3: boom"} = Command.run(@sh, ["-c", "echo boom; exit 3"])
  end

  # Compares names only: a failure must not print the caller's secrets.
  test "passes only the environment it is given" do
    env = System.find_executable("env")
    assert {:ok, output} = Command.run(env, [], env: %{"ONLY" => "this"})

    names = for line <- String.split(output, "\n", trim: true), do: hd(String.split(line, "="))
    assert names == ["ONLY"]
    assert output == "ONLY=this\n"
  end

  @tag :tmp_dir
  test "kills a command that does not finish", %{tmp_dir: dir} do
    pid_file = Path.join(dir, "pid")
    stuck = "echo $$ > #{pid_file}; echo waiting; exec sleep 300"

    assert {:error, message} = Command.run(@sh, ["-c", stuck], timeout: 500)
    assert message =~ "did not finish within 0.5 s"
    assert message =~ "waiting"

    pid = pid_file |> File.read!() |> String.trim()
    assert {_, 1} = System.cmd("ps", ["-p", pid])
  end
end
