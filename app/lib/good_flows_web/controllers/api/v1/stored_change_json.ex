defmodule GoodFlowsWeb.Api.V1.StoredChangeJSON do
  @moduledoc """
  Renders stored changes and their versions. Only the change read and
  the version read carry `links`; push results and both lists do not.
  Public keys (`redact?:
  true`) see `pushed_by` null and, in the versions list, only the
  version number, status, `pushed_at`, `source` and `latest`; they never
  reach a render with files.
  """

  alias GoodFlows.Accounts.AccountUser
  alias GoodFlows.StoredChanges.{Change, Version}

  @public_version_fields [:version, :status, :pushed_at, :source, :pushed_by]

  @doc "Renders a push result."
  def push(%{version: %Version{} = version, duplicate: duplicate, replaced: replaced}) do
    %{
      data:
        version
        |> data(false)
        |> Map.merge(%{duplicate: duplicate, replaced_version: replaced})
    }
  end

  @doc "Renders a pending push: its id, expiry and one upload per missing digest."
  def pending(%{pending: pending}) do
    %{
      data: %{
        push_id: pending.push_id,
        expires_at: DateTime.to_iso8601(pending.expires_at),
        uploads: Enum.map(pending.uploads, &Map.take(&1, [:sha256, :paths, :url, :headers]))
      }
    }
  end

  @doc "Renders one page of stored changes."
  def index(%{changes: changes, change_requests: links, next_cursor: next_cursor}) do
    %{
      data:
        Enum.map(changes, fn change ->
          change |> listed() |> Map.put(:change_requests, Map.get(links, change.change_id, []))
        end),
      next_cursor: next_cursor
    }
  end

  @doc "Renders a change's latest version with its files and linked change requests."
  def show(%{version: %Version{} = version, change_requests: change_requests}) do
    %{
      data:
        version
        |> data(false)
        |> Map.merge(%{
          links: version.links,
          files: files(version),
          artifacts: artifacts(version),
          change_requests: change_requests
        })
    }
  end

  @doc "Renders one page of versions."
  def versions(%{versions: versions, next_cursor: next_cursor, redact?: redact?}) do
    %{
      data:
        Enum.map(versions, fn version ->
          version
          |> data(redact?)
          |> then(&if redact?, do: Map.take(&1, @public_version_fields), else: &1)
          |> Map.put(:latest, version.version == version.stored_change.latest_version)
        end),
      next_cursor: next_cursor
    }
  end

  @doc "Renders one version with its files and the change's latest status."
  def show_version(%{version: %Version{} = version}) do
    %{
      data:
        version
        |> data(false)
        |> Map.merge(%{
          links: version.links,
          files: files(version),
          artifacts: artifacts(version),
          latest_status: version.stored_change.status
        })
    }
  end

  defp listed(%Change{} = change) do
    %{
      change_id: change.change_id,
      version: change.latest_version,
      status: change.status,
      size: change.size,
      door: change.door,
      capabilities: change.capabilities,
      depends_on: change.depends_on,
      last_pushed_at: DateTime.to_iso8601(change.last_pushed_at)
    }
  end

  defp data(%Version{} = version, redact?) do
    %{
      change_id: version.stored_change.change_id,
      version: version.version,
      status: version.status,
      size: version.size,
      door: version.door,
      capabilities: version.capabilities,
      depends_on: version.depends_on,
      pushed_at: DateTime.to_iso8601(version.inserted_at),
      source: %{commit: version.commit, branch: version.branch, dirty: version.dirty},
      pushed_by: pushed_by(version.account_user, redact?)
    }
  end

  defp pushed_by(_account_user, true), do: nil
  defp pushed_by(%AccountUser{user_id: id}, false), do: %{user_id: id}
  defp pushed_by(_account_user, false), do: %{user_id: nil}

  # Each digest is listed with the size and content type the project stores it with.
  defp artifacts(%Version{artifacts: artifacts}) do
    artifacts
    |> Enum.sort_by(& &1.path)
    |> Enum.map(fn artifact ->
      %{
        path: artifact.path,
        size: artifact.object.size,
        content_type: artifact.object.content_type,
        sha256: artifact.object.sha256
      }
    end)
  end

  defp files(%Version{files: files}) do
    files |> Enum.sort() |> Enum.map(fn {path, text} -> %{path: path, text: text} end)
  end
end
