defmodule GoodFlows.TrustedProducer do
  @moduledoc """
  The test suite's producer binding (`config :good_flows,
  :workflow_run_producer`). It verifies a run stored through an active,
  unexpired key of the run's own project whose name starts with
  `#{"trusted-producer"}`, with lineage `ci.run_id` and attempt
  `ci.attempt`. Revoking the key stops it counting. Production uses
  `GoodFlows.WorkflowRuns.Producer.Unbound`.
  """
  @behaviour GoodFlows.WorkflowRuns.Producer

  alias GoodFlows.Accounts.ApiKey
  alias GoodFlows.Repo

  @doc "The key name this binding trusts for `project_id`."
  def name_for(project_id), do: "trusted-producer:" <> project_id

  @impl true
  def verify(%{api_key_id: nil}), do: :unknown

  def verify(run) do
    now = DateTime.utc_now()

    case Repo.get(ApiKey, run.api_key_id) do
      %ApiKey{status: :active} = key ->
        if key.name == name_for(run.project_id) and
             (is_nil(key.expires_at) or DateTime.after?(key.expires_at, now)),
           do: {:verified, %{lineage: ci(run, "run_id"), attempt: ci(run, "attempt")}},
           else: :unknown

      _other ->
        :unknown
    end
  end

  @impl true
  def strict_available?, do: true

  defp ci(%{ci: ci}, key) when is_map(ci), do: Map.get(ci, key)
  defp ci(_run, _key), do: nil
end
