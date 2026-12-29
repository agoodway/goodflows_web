defmodule GoodFlows.CI.WorkflowTest do
  use ExUnit.Case, async: true

  @config "../goodflows.toml"

  test "the ci workflow runs both checks of the server version" do
    jobs = @config |> File.read!() |> String.split("[[workflows.ci.jobs]]\n") |> tl()

    commands =
      for job <- jobs, [_, command] <- [Regex.run(~r/^command = "(.+)"$/m, job)], do: command

    assert "mix api.version_check" in commands
    assert "mix minimum_cli.check" in commands
  end
end
