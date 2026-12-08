defmodule GoodFlows.StoredChangeFixtures do
  @moduledoc """
  HTTP helpers for stored change tests: `push_stored_change/4` creates the
  change named by `change.md`'s `id` when the project lacks it, then pushes
  the body to `/changes/:id/versions` against the latest version.
  """

  import Ecto.Query, only: [where: 2]
  import Phoenix.ConnTest
  import GoodFlows.ChangeRequestFixtures, only: [post_json: 3]

  @endpoint GoodFlowsWeb.Endpoint

  @doc """
  Creates the change if needed (title = id) and pushes `body` with
  `base_version` set to the latest version, unless `body` has one or the
  option `:base` is given. Returns the push's conn. The id comes from the
  option `:id`, else from `change.md`'s front matter.
  """
  def push_stored_change(conn, slug, body, opts \\ []) do
    id = opts[:id] || change_id(body)
    base = "/api/v1/projects/#{slug}/changes"
    post_json(conn, base, %{"id" => id, "title" => id})

    body =
      Map.put_new_lazy(body, "base_version", fn ->
        Keyword.get_lazy(opts, :base, fn -> latest(conn, base <> "/" <> id) end)
      end)

    post_json(conn, base <> "/#{id}/versions", body)
  end

  @doc "The change's latest version number, 0 when it has none or cannot be read."
  def latest(conn, path) do
    case get(conn, path) do
      %{status: 200} = read -> json_response(read, 200)["data"]["version"] || 0
      _other -> 0
    end
  end

  @doc """
  Creates the change `id` in `project` and stores `files` (default: a bare
  `change.md`) as its first version through `GoodFlows.StoredChanges`.
  Options: `:state` sets the change's state afterwards, `:approved` true
  sets its `approved_version` to that version, and `:archived` true marks
  the version archived, each written directly as a later step of the
  board would leave them. Returns the version.
  """
  def store_change!(project, api_key, id, opts \\ []) do
    alias GoodFlows.Repo
    alias GoodFlows.StoredChanges
    alias GoodFlows.StoredChanges.{Change, Version}

    files = Keyword.get_lazy(opts, :files, fn -> %{"change.md" => change_md(id)} end)

    {:ok, _change} = StoredChanges.create(project, api_key, %{"id" => id, "title" => id})

    {:ok, :created, version, _replaced} =
      StoredChanges.push(project, api_key, id, %{
        "files" => files,
        "source" => %{"commit" => nil, "branch" => nil, "dirty" => false},
        "base_version" => 0
      })

    changes =
      [state: opts[:state], approved_version: if(opts[:approved], do: version.version)]
      |> Enum.reject(fn {_key, value} -> is_nil(value) end)

    if changes != [],
      do: Repo.update_all(where(Change, id: ^version.stored_change_id), set: changes)

    if opts[:archived],
      do: Repo.update_all(where(Version, id: ^version.id), set: [archived: true])

    version
  end

  @doc """
  Stores the change `id` in `project` in `ready_for_agent`, its first
  version approved (`store_change!/4`), unless the project already has it,
  so a change request can link it.
  """
  def approved_change!(project, api_key, id) do
    unless GoodFlows.Repo.get_by(GoodFlows.StoredChanges.Change,
             project_id: project.id,
             change_id: id
           ),
           do: store_change!(project, api_key, id, state: "ready_for_agent", approved: true)

    :ok
  end

  @doc "A `goodflows-change/2` `change.md` for `id`, with `extra` front matter lines."
  def change_md(id, extra \\ ""),
    do: "---\nformat: goodflows-change/2\nid: #{id}\n#{extra}---\n\n## Why\n\nBecause.\n"

  @doc "The well-formed `id` in the body's `change.md` front matter, or nil."
  def change_id(%{"files" => %{"change.md" => text}}) when is_binary(text) do
    case Regex.run(~r/^id: *"?([a-z0-9][a-z0-9-]{0,63})"?\s*$/m, text) do
      [_all, id] -> id
      nil -> nil
    end
  end

  def change_id(_body), do: nil
end
