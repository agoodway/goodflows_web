defmodule GoodFlowsWeb.Api.V1.MergeApprovalJSON do
  @moduledoc "Renders a change request's merge approval (private keys only)."

  alias GoodFlows.OrchestratorDecisions.MergeApproval

  @doc "Renders the approval, or null."
  def show(%{approval: nil}), do: %{data: nil}

  def show(%{approval: %MergeApproval{} = approval}) do
    %{
      data: %{
        approved_by: %{
          user_id: approval.account_user && approval.account_user.user_id,
          key_id: approval.api_key_id
        },
        approved_at: DateTime.to_iso8601(approval.approved_at),
        note: approval.note
      }
    }
  end
end
