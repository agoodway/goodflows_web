defmodule GoodFlowsWeb.Api.V1.MergeLeaseJSON do
  @moduledoc "Renders merge leases, with the change request as its number."

  alias GoodFlows.MergeLeases.{Lease, Resolution}

  @doc "Renders one lease."
  def show(%{lease: %Lease{} = lease, number: number}) do
    %{
      data: %{
        id: lease.id,
        change_request: number,
        target_branch: lease.target_branch,
        head: lease.head,
        base: lease.base,
        state: lease.state,
        release_reason: lease.release_reason,
        acquired_at: DateTime.to_iso8601(lease.acquired_at),
        expires_at: DateTime.to_iso8601(lease.expires_at)
      }
    }
  end

  @doc "Renders a merge conflict resolution."
  def resolution(%{resolution: %Resolution{} = resolution, number: number}) do
    %{
      data: %{
        lease_id: resolution.lease_id,
        change_request: number,
        head: resolution.head,
        base: resolution.base,
        commit: resolution.commit,
        paths: resolution.paths,
        patch_id: resolution.patch_id,
        reported_at: DateTime.to_iso8601(resolution.reported_at)
      }
    }
  end
end
