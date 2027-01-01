defmodule GoodFlows.MCP.CurrentTool do
  @moduledoc """
  The name of the MCP tool being called, for checks that depend on it
  inside a handler, such as a service grant's per-project scope.
  `GoodFlows.MCP.Result` runs every call of a tool module that declares it
  inside `within/2`, so `name/0` answers there.
  """

  @key {__MODULE__, :name}

  @doc "Runs `fun` with `name` as the current tool."
  @spec within(String.t(), (-> result)) :: result when result: term()
  def within(name, fun) do
    previous = Process.put(@key, name)

    try do
      fun.()
    after
      if previous, do: Process.put(@key, previous), else: Process.delete(@key)
    end
  end

  @doc "The tool being called in this process, or nil."
  @spec name() :: String.t() | nil
  def name, do: Process.get(@key)
end
