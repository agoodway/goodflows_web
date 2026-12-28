defmodule GoodFlows.Deployments.StorageError do
  @moduledoc """
  Raised by `GoodFlows.Deployments.start/3` for a start with an
  `external_id` in place of an unexpected `Postgrex.Error`. Only the
  SQLSTATE and the constraint name are kept.
  """
  defexception [:sqlstate, :constraint]

  @impl Exception
  def message(%__MODULE__{sqlstate: sqlstate}),
    do: "deployment storage failed (SQLSTATE #{sqlstate || "unknown"})"
end
