defmodule GoodFlows.SpecsSnapshots do
  @moduledoc """
  A project's durable specs as uploaded (the `specs-snapshots`
  capability): every `goodflows/specs/<capability>/spec.md` at a commit,
  with the ids of the changes archived in the repository. One snapshot of
  a project is current; earlier ones are kept by commit until the sweep
  deletes them.

  `upload/3` validates `{"commit", "files", "archived"}` and makes it the
  current snapshot, or answers `:unchanged` when commit, files and
  `archived` equal the current snapshot's. Uploads of a project are
  serialized by a transaction-level advisory lock, so the upload that
  commits last is current. An upload takes only `FOR KEY SHARE` on the
  project row, the lock pushes and moves take too, so it never waits on or
  blocks them; it does take the project's event feed lock to record
  `specs_uploaded`, last, just before it commits.

  `sweep/0` deletes snapshots that stopped being current more than 90
  days ago, keeping one an approving move validated against while its
  change's approval stands: in `ready_for_agent`, `in_progress` or
  `in_review`, or in `done` with a latest version that is not archived.
  """
  import Ecto.Query

  alias GoodFlows.Accounts.ApiKey
  alias GoodFlows.DocumentErrors
  alias GoodFlows.JsonDocument
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.SpecsSnapshots.Snapshot
  alias GoodFlows.StoredChanges.Push
  alias GoodFlows.TestReports.Shape

  @segment "[a-z0-9][a-z0-9-]*"
  @spec_path Regex.compile!("\\Agoodflows/specs/#{@segment}(?:/#{@segment})*/spec\\.md\\z")
  @requirements ~r/^## Requirements[ \t]*\r?$/m
  @commit ~r/\A[0-9a-f]{7,64}\z/
  @max_files 500
  @max_text_bytes 8_388_608
  @max_archived 10_000
  @max_key_bytes 512
  @retention_days 90
  @nul "must not contain U+0000; remove it from the file"

  @doc "The most spec files a snapshot may hold."
  @spec max_files() :: pos_integer()
  def max_files, do: @max_files

  @doc "The most UTF-8 bytes of spec text a snapshot may hold."
  @spec max_text_bytes() :: pos_integer()
  def max_text_bytes, do: @max_text_bytes

  @doc """
  Makes a normalized upload body the project's current snapshot. Returns
  `{:ok, :created, snapshot}`, `{:ok, :unchanged, current}`, or an error.
  """
  @spec upload(Project.t(), ApiKey.t(), term()) ::
          {:ok, :created | :unchanged, Snapshot.t()}
          | {:error, :not_found | {:invalid_body, DocumentErrors.errors()}}
  def upload(%Project{} = project, %ApiKey{} = api_key, body) do
    with :ok <- validate(body) do
      Repo.transaction(fn -> upload_locked(project, api_key, body) end)
      |> case do
        {:ok, {status, snapshot}} -> {:ok, status, snapshot}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  defp upload_locked(project, api_key, body) do
    Repo.query!(
      "SELECT pg_advisory_xact_lock(hashtextextended('specs_snapshots:' || $1, 0))",
      [project.id],
      log: false
    )

    query = from p in Project, where: p.id == ^project.id, lock: "FOR KEY SHARE", select: p.id
    if Repo.one(query) == nil, do: Repo.rollback(:not_found)

    %{"commit" => commit, "files" => files, "archived" => archived} = body
    digest = JsonDocument.digest(%{"commit" => commit, "files" => files, "archived" => archived})

    case current_snapshot(project.id) do
      %Snapshot{digest: ^digest} = current ->
        {:unchanged, current}

      current ->
        now = DateTime.utc_now()

        if current do
          Repo.update_all(from(s in Snapshot, where: s.id == ^current.id),
            set: [current: false, superseded_at: now]
          )
        end

        snapshot =
          Repo.insert!(%Snapshot{
            project_id: project.id,
            commit: commit,
            files: files,
            archived: archived,
            file_count: map_size(files),
            digest: digest,
            current: true,
            account_user_id: api_key.account_user_id,
            api_key_id: api_key.id,
            inserted_at: now
          })

        ProjectEvents.record(
          project.id,
          nil,
          "specs_uploaded",
          %{"commit" => commit, "files" => snapshot.file_count},
          Review.cli_actor(api_key)
        )

        {:created, snapshot}
    end
  end

  @doc "The project's current snapshot, or `:not_found` when it has none."
  @spec current(Project.t()) :: {:ok, Snapshot.t()} | {:error, :not_found}
  def current(%Project{id: id}) do
    case current_snapshot(id) do
      nil -> {:error, :not_found}
      snapshot -> {:ok, snapshot}
    end
  end

  defp current_snapshot(project_id),
    do: Repo.one(from s in Snapshot, where: s.project_id == ^project_id and s.current)

  @doc """
  Validates an upload body: exactly `commit` (7 to 64 lowercase hex
  characters), `files` (at most #{@max_files} spec files at
  `goodflows/specs/<capability>/spec.md`, each with a `## Requirements`
  heading and no U+0000, at most #{@max_text_bytes} bytes of text in all)
  and `archived` (at most #{@max_archived} distinct change ids).
  """
  @spec validate(term()) :: :ok | {:error, {:invalid_body, DocumentErrors.errors()}}
  def validate(body) do
    spec =
      {:object,
       %{
         "commit" => {:string, format: @commit},
         "files" => {:fun, &files_shape/2, :files},
         "archived" => {:list, {:fun, &archived_id_errors/2, :change_id}, max: @max_archived}
       }}

    with :ok <- shape(body, spec),
         :ok <- check_archived(body["archived"]) do
      check_files(body["files"])
    end
  end

  defp shape(body, spec) do
    case Shape.check(body, spec, []) do
      [] -> :ok
      errors -> invalid(DocumentErrors.render(errors))
    end
  end

  defp files_shape(files, _path) when is_map(files), do: []
  defp files_shape(_files, path), do: [{path, "must be an object from spec path to spec text"}]

  defp archived_id_errors(id, path) do
    if Push.change_id?(id),
      do: [],
      else: [{path, "must be a change id of 1 to 64 bytes matching [a-z0-9][a-z0-9-]*"}]
  end

  defp check_archived(ids) do
    if length(Enum.uniq(ids)) == length(ids),
      do: :ok,
      else: invalid(%{"archived" => ["must not repeat a change id; send each archived id once"]})
  end

  defp check_files(files) when map_size(files) > @max_files do
    invalid(%{
      "files" => [
        "must have at most #{@max_files} spec files; this upload has #{map_size(files)}"
      ]
    })
  end

  defp check_files(files) do
    file_errors = files |> Enum.sort() |> Enum.flat_map(&file_errors/1)

    bytes = Enum.reduce(files, 0, fn {_path, text}, sum -> sum + text_bytes(text) end)

    size_errors =
      if bytes > @max_text_bytes,
        do: [
          {"files",
           "must hold at most #{@max_text_bytes} bytes of spec text; this upload has #{bytes}"}
        ],
        else: []

    case file_errors ++ size_errors do
      [] -> :ok
      errors -> invalid(render(errors))
    end
  end

  defp text_bytes(text) when is_binary(text), do: byte_size(text)
  defp text_bytes(_text), do: 0

  defp file_errors({path, text}) do
    path_error =
      if Regex.match?(@spec_path, path),
        do: nil,
        else:
          "is not a spec file; upload only goodflows/specs/<capability>/spec.md, " <>
            "each capability segment matching #{@segment}"

    text_error =
      cond do
        not is_binary(text) -> "must be the spec's text as a string"
        :binary.match(text, <<0>>) != :nomatch -> @nul
        not Regex.match?(@requirements, text) -> "has no ## Requirements heading; add one"
        true -> nil
      end

    for message <- [path_error, text_error], message != nil, do: {file_key(path), message}
  end

  defp file_key(path) when byte_size(path) > @max_key_bytes,
    do: "files." <> String.slice(path, 0, 64) <> "…"

  defp file_key(path), do: "files." <> path

  defp render(errors) do
    errors
    |> Enum.take(50)
    |> Enum.reduce(%{}, fn {key, message}, acc ->
      Map.update(acc, key, [message], &Enum.uniq(&1 ++ [message]))
    end)
  end

  defp invalid(errors), do: {:error, {:invalid_body, errors}}

  @doc """
  Deletes every snapshot that stopped being current more than
  #{@retention_days} days ago, except one the standing approval of a
  change in `ready_for_agent`, `in_progress` or `in_review`, or in `done`
  with a latest version that is not archived, validated against, which
  goes at the first sweep after the last such change leaves those states
  or has its latest version archived. The current snapshot is never
  deleted.
  """
  @spec sweep() :: %{specs_snapshots_deleted: non_neg_integer()}
  def sweep do
    cutoff = DateTime.add(DateTime.utc_now(), -@retention_days * 86_400, :second)

    {deleted, _rows} =
      Repo.delete_all(
        from s in Snapshot,
          where: not s.current and s.superseded_at <= ^cutoff,
          where:
            fragment(
              """
              NOT EXISTS (
                SELECT 1 FROM stored_changes c
                LEFT JOIN stored_change_versions v
                  ON v.stored_change_id = c.id AND v.version = c.latest_version
                WHERE c.approval_snapshot_id = ?
                  AND (c.state IN ('ready_for_agent', 'in_progress', 'in_review')
                    OR (c.state = 'done' AND v.archived IS FALSE)))
              """,
              s.id
            )
      )

    %{specs_snapshots_deleted: deleted}
  end
end
