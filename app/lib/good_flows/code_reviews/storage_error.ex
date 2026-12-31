defmodule GoodFlows.CodeReviews.StorageError do
  @moduledoc """
  Raised by `GoodFlows.CodeReviews.post/3` in place of a `Postgrex.Error`,
  whose message and detail can quote the submitted review. Only the
  SQLSTATE and the constraint name are kept.
  """
  defexception [:sqlstate, :constraint]

  @impl Exception
  def exception(%Postgrex.Error{postgres: postgres}) do
    postgres = postgres || %{}
    %__MODULE__{sqlstate: postgres[:pg_code], constraint: postgres[:constraint]}
  end

  @impl Exception
  def message(%__MODULE__{sqlstate: sqlstate, constraint: constraint}),
    do:
      "code review storage failed (SQLSTATE #{sqlstate || "unknown"}, " <>
        "constraint #{constraint || "none"})"
end
