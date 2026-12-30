defmodule GoodFlowsWeb.TestReportAdmission do
  @moduledoc """
  Per-node caps on concurrent test report uploads, kept by a
  `GoodFlows.Admission` server registered under this module's name.

  A slot covers a whole upload after authentication: the body read, the
  depth scan and decode, validation and persistence. `acquire/1` returns
  `:full` when either cap is reached:

    * the node cap, `config :good_flows, :test_report_max_concurrent_uploads`
      (default 2). Each admitted upload uses at most one `GoodFlows.Repo`
      connection at a time, so this cap must stay well below the Repo
      `pool_size` (default 10) to leave connections for other traffic.
    * the per-account cap,
      `config :good_flows, :test_report_max_concurrent_uploads_per_account`
      (default 1), so one account cannot take every node slot.

  Both caps are read on every acquire.
  """

  alias GoodFlows.Admission

  @default_limit 2
  @default_account_limit 1

  @doc "The configured number of node slots."
  @spec limit() :: pos_integer()
  def limit,
    do: Application.get_env(:good_flows, :test_report_max_concurrent_uploads, @default_limit)

  @doc "The configured number of slots one account may hold at once."
  @spec account_limit() :: pos_integer()
  def account_limit do
    Application.get_env(
      :good_flows,
      :test_report_max_concurrent_uploads_per_account,
      @default_account_limit
    )
  end

  @doc """
  Takes a slot for the calling process on behalf of `account_id`, or
  returns `:full`. See `GoodFlows.Admission.acquire/3`.
  """
  @spec acquire(term()) :: {:ok, reference()} | :full
  def acquire(account_id),
    do: Admission.acquire(__MODULE__, account_id, node: limit(), account: account_limit())

  @doc "Releases a slot taken by `acquire/1`. Releasing twice is harmless."
  @spec release(reference()) :: :ok
  def release(ref), do: Admission.release(__MODULE__, ref)

  @doc "Number of slots currently held."
  @spec in_use() :: non_neg_integer()
  def in_use, do: Admission.in_use(__MODULE__)
end
