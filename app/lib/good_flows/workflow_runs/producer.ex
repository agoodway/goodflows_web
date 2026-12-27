defmodule GoodFlows.WorkflowRuns.Producer do
  @moduledoc """
  Strict evidence (`evidence.required_jobs`) counts a run only when this
  binding verifies its producer. A project write key proves only that the
  caller may submit; no client field (`ci`, a flag, a claim of trust) is
  ever read as proof; only this server-controlled binding is.
  `verify/1` runs on every evaluation, so a binding
  that is revoked or expires stops counting at once.

  The binding comes from `config :good_flows, :workflow_run_producer`
  (default `GoodFlows.WorkflowRuns.Producer.Unbound`, which verifies
  nothing). With it, strict merge authorization is unavailable: a strict
  workflow shows its assessment but never satisfies the gate. A binding
  also reports through `strict_available?/0` whether it provides the
  contract's freshness safeguard (a reliable latest-attempt signal);
  without it the gate stays closed too.

  A verified run carries the CI `lineage` (one CI run, such as a GitHub
  Actions run id) and its `attempt`, which order attempts within that
  lineage only.
  """

  alias GoodFlows.WorkflowRuns.Run

  @typedoc "A verified producer's CI lineage and attempt, each nil when unknown."
  @type verified :: %{lineage: String.t() | nil, attempt: pos_integer() | nil}

  @doc "Verifies the producer of a stored run."
  @callback verify(Run.t()) :: {:verified, verified()} | :unknown

  @doc "Whether the binding provides both producer and freshness safeguards."
  @callback strict_available?() :: boolean()

  @doc "Verifies `run`'s producer with the configured binding."
  @spec verify(Run.t()) :: {:verified, verified()} | :unknown
  def verify(%Run{} = run), do: impl().verify(run)

  @doc "Whether strict merge authorization is available on this server."
  @spec strict_available?() :: boolean()
  def strict_available?, do: impl().strict_available?()

  defp impl,
    do: Application.get_env(:good_flows, :workflow_run_producer, __MODULE__.Unbound)
end
