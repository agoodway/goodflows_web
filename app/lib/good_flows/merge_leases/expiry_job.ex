defmodule GoodFlows.MergeLeases.ExpiryJob do
  @moduledoc """
  PgFlow job that marks every active merge lease past its `expires_at` as
  `expired` (`GoodFlows.MergeLeases.expire_due/1`). Enqueued every 30
  seconds by `GoodFlows.MergeLeases.ExpiryScheduler`. Each lease expires
  at most once, so an overlapping or retried run is harmless. It then
  sweeps the merge lines (`GoodFlows.MergeQueue.sweep/0`): it removes
  entries that missed their turn or lost eligibility and promotes the
  next turn of every line a release or removal left waiting.
  """
  use PgFlow.Job

  alias GoodFlows.MergeLeases
  alias GoodFlows.MergeQueue

  @job queue: :merge_lease_expiry, max_attempts: 3, timeout: 120

  perform :expire do
    fn _input, _ctx ->
      %{"expired" => MergeLeases.expire_due(), "lines" => MergeQueue.sweep()}
    end
  end
end
