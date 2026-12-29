defmodule GoodFlows.MixCommand do
  @moduledoc """
  Runs a Mix task the way a shell does, in a process of its own.

  The process gets only the variables named here, so what it prints cannot
  hold a secret of whoever runs the tests.
  """

  alias GoodFlows.CI.Command

  @doc """
  Runs `mix` with `args`. Options: `:cd`, `:env` (a map of more variables) and
  `:code_paths`, directories of compiled modules to add.
  """
  @spec run([String.t()], keyword()) :: {:ok, String.t()} | {:error, String.t()}
  def run(args, opts) do
    code_paths = opts |> Keyword.get(:code_paths, []) |> Enum.flat_map(&["-pa", &1])

    env = %{
      "PATH" => System.fetch_env!("PATH"),
      "HOME" => System.user_home!(),
      # Named, so a test can give the process another home.
      "MIX_HOME" => Mix.Utils.mix_home(),
      "HEX_HOME" => System.get_env("HEX_HOME") || Path.expand("~/.hex"),
      "HEX_OFFLINE" => "1",
      "MIX_ENV" => "test",
      "LANG" => "C.UTF-8"
    }

    Command.run(System.find_executable("elixir"), code_paths ++ ["-S", "mix" | args],
      cd: Keyword.get(opts, :cd, File.cwd!()),
      env: Map.merge(env, Keyword.get(opts, :env, %{}))
    )
  end
end
