defmodule GoodFlowsWeb.Api.V1.ReleaseJSON do
  @moduledoc """
  Renders releases. Only a create response carries `uploads`, the
  presigned PUTs of a draft's files; no other response carries a URL.
  """

  alias GoodFlows.Releases.Release

  @doc "Renders one page of release summaries."
  def index(%{releases: releases, next_cursor: next_cursor}) do
    %{data: Enum.map(releases, &summary/1), next_cursor: next_cursor}
  end

  @doc "Renders one release, with `uploads` when given."
  def show(%{release: %Release{} = release} = assigns) do
    data =
      release
      |> summary()
      |> Map.merge(%{
        notes: release.notes,
        expires_at: time(release.expires_at),
        files: Enum.map(release.files, &Map.take(&1, [:name, :size, :sha256, :content_type]))
      })

    data =
      case assigns do
        %{uploads: uploads} ->
          Map.put(
            data,
            :uploads,
            Enum.map(uploads, &%{&1 | upload_url_expires_at: time(&1.upload_url_expires_at)})
          )

        _no_uploads ->
          data
      end

    %{data: data}
  end

  defp summary(%Release{} = release) do
    %{
      version: release.version,
      commit: release.commit,
      status: release.status,
      published_at: time(release.published_at),
      inserted_at: time(release.inserted_at),
      file_count: release.file_count
    }
  end

  defp time(nil), do: nil
  defp time(datetime), do: DateTime.to_iso8601(datetime)
end
