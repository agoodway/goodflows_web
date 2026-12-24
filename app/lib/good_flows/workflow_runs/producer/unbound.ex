defmodule GoodFlows.WorkflowRuns.Producer.Unbound do
  @moduledoc """
  The default producer binding: it verifies no run, so strict evidence is
  advisory and never authorizes a merge.
  """
  @behaviour GoodFlows.WorkflowRuns.Producer

  @impl true
  def verify(_run), do: :unknown

  @impl true
  def strict_available?, do: false
end
