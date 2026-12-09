defmodule GoodFlowsWeb.Api.V1.SpecsSnapshotJSON do
  @moduledoc "Renders specs snapshots."

  alias GoodFlows.SpecsSnapshots.Snapshot

  @doc "Renders an upload result; `unchanged` is true when it matched the current snapshot."
  def upload(%{snapshot: %Snapshot{} = snapshot, unchanged: unchanged}) do
    %{
      data: %{
        commit: snapshot.commit,
        file_count: snapshot.file_count,
        uploaded_at: DateTime.to_iso8601(snapshot.inserted_at),
        unchanged: unchanged
      }
    }
  end

  @doc "Renders the current snapshot with its files."
  def show(%{snapshot: %Snapshot{} = snapshot}) do
    %{
      data: %{
        commit: snapshot.commit,
        file_count: snapshot.file_count,
        uploaded_at: DateTime.to_iso8601(snapshot.inserted_at),
        files: snapshot.files,
        archived: snapshot.archived
      }
    }
  end
end
