defmodule GoodFlowsWeb.Api.V1.StoredChangeJSON do
  @moduledoc """
  Renders stored changes and their versions. Only the change read and
  the version read carry `links`; push results and both lists do not.
  Public keys (`redact?:
  true`) see `pushed_by` null and, in the versions list, only the
  version number, `valid`, `archived`, `approved`, `pushed_at`, `source`
  and `latest`; they never reach a render with files. No render carries
  `status`.

  The change read, the field edit's answer and list rows carry the work
  fields: `assignee` (`{user_id, email}` or null; `email` null for public
  keys), `priority`, `tags` (`name` and `color`, by name ignoring case)
  and `updated_at`. No render carries the board rank.
  """

  alias GoodFlows.Accounts.{AccountUser, User}
  alias GoodFlows.StoredChanges.{Change, Version}

  @public_version_fields [:version, :valid, :archived, :approved, :pushed_at, :source, :pushed_by]
  @version_fields [
    :version,
    :archived,
    :approved,
    :type,
    :size,
    :door,
    :capabilities,
    :depends_on,
    :pushed_at,
    :source,
    :pushed_by,
    :validation
  ]

  @doc "Renders a push result."
  def push(%{version: %Version{} = version, duplicate: duplicate, replaced: replaced}) do
    %{
      data:
        version
        |> data(false)
        |> Map.merge(%{duplicate: duplicate, replaced_version: replaced})
        |> Map.merge(change_state(version.stored_change))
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
  def index(%{changes: changes, change_requests: links, next_cursor: next_cursor} = assigns) do
    redact? = Map.get(assigns, :redact?, false)

    %{
      data:
        Enum.map(changes, fn change ->
          change
          |> listed()
          |> Map.merge(work_fields(change, redact?))
          |> Map.put(:change_requests, Map.get(links, change.change_id, []))
        end),
      next_cursor: next_cursor
    }
  end

  @doc """
  Renders a change's state, title and approval, its latest version with
  its files, and its linked change requests. A change with no version has
  the type it was created with, every other version field null and no files.
  """
  def show(%{change: %Change{} = change, version: nil, change_requests: change_requests}) do
    %{
      data:
        @version_fields
        |> Map.new(&{&1, nil})
        |> Map.merge(change_state(change))
        |> Map.merge(work_fields(change, false))
        |> Map.merge(%{
          change_id: change.change_id,
          type: Change.type(change),
          title: change.title,
          description: change.description,
          links: nil,
          files: [],
          artifacts: [],
          change_requests: change_requests
        })
    }
  end

  def show(%{change: %Change{} = change, version: %Version{} = version} = assigns) do
    %{
      data:
        version
        |> data(false)
        |> Map.merge(change_state(change))
        |> Map.merge(work_fields(change, false))
        |> Map.merge(%{
          title: change.title,
          description: change.description,
          links: version.links,
          files: files(version),
          artifacts: artifacts(version),
          change_requests: assigns.change_requests
        })
    }
  end

  @doc "Renders the change after a field edit: the change read without its files."
  def edited(assigns), do: Map.update!(show(assigns), :data, &Map.delete(&1, :files))

  @doc "Renders the change after a move."
  def change(%{change: %Change{} = change}) do
    %{data: Map.merge(change_state(change), %{change_id: change.change_id, title: change.title})}
  end

  @doc "Renders one page of a change's recorded moves."
  def transitions(%{transitions: transitions, next_cursor: next_cursor}) do
    %{
      data:
        Enum.map(transitions, fn transition ->
          %{
            from: transition.from_state,
            to: transition.to_state,
            cause: transition.cause,
            version: transition.version,
            note: transition.note,
            change_request_number: transition.change_request_number,
            verdict_state: transition.verdict_state,
            member: member(transition.account_user),
            key_id: transition.api_key_id,
            moved_at: DateTime.to_iso8601(transition.inserted_at)
          }
        end),
      next_cursor: next_cursor
    }
  end

  defp member(%AccountUser{user_id: id}), do: %{user_id: id}
  defp member(_account_user), do: nil

  defp work_fields(%Change{} = change, redact?) do
    %{
      assignee: assignee(change.assignee, redact?),
      priority: Atom.to_string(change.priority),
      tags:
        change.tags
        |> Enum.sort_by(&{String.downcase(&1.name), &1.name})
        |> Enum.map(&%{name: &1.name, color: &1.color}),
      updated_at: DateTime.to_iso8601(change.updated_at)
    }
  end

  defp assignee(nil, _redact?), do: nil

  defp assignee(%AccountUser{user: %User{} = user}, redact?),
    do: %{user_id: user.id, email: if(redact?, do: nil, else: user.email)}

  defp change_state(%Change{} = change),
    do: %{state: change.state, approved_version: change.approved_version}

  @doc "Renders one page of versions."
  def versions(%{versions: versions, next_cursor: next_cursor, redact?: redact?}) do
    %{
      data:
        Enum.map(versions, fn version ->
          version
          |> data(redact?)
          |> Map.put(:valid, version.validation && version.validation["valid"])
          |> Map.delete(:validation)
          |> then(&if redact?, do: Map.take(&1, @public_version_fields), else: &1)
          |> Map.put(:latest, version.version == version.stored_change.latest_version)
        end),
      next_cursor: next_cursor
    }
  end

  @doc "Renders one version with its files and the change's state."
  def show_version(%{version: %Version{} = version}) do
    %{
      data:
        version
        |> data(false)
        |> Map.merge(%{
          links: version.links,
          files: files(version),
          artifacts: artifacts(version),
          state: version.stored_change.state
        })
    }
  end

  defp listed(%Change{} = change) do
    %{
      change_id: change.change_id,
      state: change.state,
      title: change.title,
      valid: change.valid,
      approved_version: change.approved_version,
      version: change.latest_version,
      type: Change.type(change),
      size: change.size,
      door: change.door,
      capabilities: change.capabilities,
      depends_on: change.depends_on,
      last_pushed_at: change.last_pushed_at && DateTime.to_iso8601(change.last_pushed_at)
    }
  end

  defp data(%Version{} = version, redact?) do
    %{
      change_id: version.stored_change.change_id,
      version: version.version,
      archived: version.archived,
      approved: version.version == version.stored_change.approved_version,
      type: Change.type(version),
      size: version.size,
      door: version.door,
      capabilities: version.capabilities,
      depends_on: version.depends_on,
      pushed_at: DateTime.to_iso8601(version.inserted_at),
      source: %{commit: version.commit, branch: version.branch, dirty: version.dirty},
      pushed_by: pushed_by(version.account_user, redact?),
      validation: version.validation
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
