defmodule GoodFlowsWeb.Api.V1.MergeQueueJSON do
  @moduledoc "Renders merge queue entries, with the change request as its number."

  @doc "Renders one entry, or null."
  def show(%{entry: entry}), do: %{data: entry && data(entry)}

  @doc "Renders a project's entries."
  def index(%{entries: entries}), do: %{data: Enum.map(entries, &data/1)}

  defp data(entry) do
    %{
      entry_id: entry.entry_id,
      change_request: entry.change_request,
      head: entry.head,
      target_branch: entry.target_branch,
      position: entry.position,
      state: entry.state,
      claim_by: entry.claim_by && DateTime.to_iso8601(entry.claim_by)
    }
  end
end
