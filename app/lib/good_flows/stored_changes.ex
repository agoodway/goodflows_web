defmodule GoodFlows.StoredChanges do
  @moduledoc """
  Goodflows changes stored per project (the `stored-changes` capability):
  a mirror of each `goodflows/changes/<id>/` directory the CLI pushes,
  with every pushed version kept until the change is deleted.

  `push/3` validates a body (`GoodFlows.StoredChanges.Push`) and stores
  the change's next version, or answers `:duplicate` when the paths and
  every file's bytes equal the latest version's. A change whose latest
  version is `archived` takes no other push. A push that stores a version
  records a `change_pushed` project event, and a delete a
  `change_deleted` event.

  Pushes and deletes of an id take the change request lock of that
  (project, change id) (`GoodFlows.ChangeRequests.lock_change_id/2`), so
  concurrent pushes get consecutive versions and a delete sees every
  change request linking the id that committed before it. A delete is
  refused while any change request of the project links the id, and ends
  the change's pending pushes.

  Artifacts (the `change-artifacts` capability): a push may declare
  `artifacts`, each stored once per project and SHA-256 as an
  `GoodFlows.StoredChanges.Object` in the object store. A push whose
  digests are all stored answers as above; otherwise it is kept as a
  `GoodFlows.StoredChanges.PendingPush` with one presigned upload per
  missing digest, and `commit/3` stores its version once every object is
  in the store with its size and SHA-256, deciding the archived check, the
  duplicate check and the version number at that moment. Pushes, commits
  and `GoodFlows.StoredChanges.Sweep` of one project's objects take the
  project's object lock (`lock_objects/1`), so the sweep never deletes an
  object a version or an unexpired pending push uses and the storage cap
  (`:stored_change_artifact_quota_bytes`) is checked against committed
  rows. Presigned URLs are credentials and are never logged.
  """
  import Ecto.Query

  alias GoodFlows.Accounts.ApiKey
  alias GoodFlows.Caches
  alias GoodFlows.Caches.ObjectStore
  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.DocumentErrors
  alias GoodFlows.JsonDocument
  alias GoodFlows.KeysetCursor
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.StoredChanges.{Change, Object, PendingPush, Push, Version, VersionArtifact}
  alias GoodFlows.WorkflowRuns.Validator, as: RunValidator

  @default_page_size 50
  @max_page_size 200
  @cursor ~r/\Av1:([0-9]{1,19}):([a-z0-9][a-z0-9-]{0,63})\z/
  @default_artifact_quota_bytes 53_687_091_200
  @store_timeout_ms 30_000
  @store_concurrency 16

  @typedoc "A change request linking a stored change."
  @type link :: %{number: pos_integer(), state: String.t()}

  @typedoc "A presigned upload of one missing artifact digest."
  @type upload :: %{
          sha256: String.t(),
          paths: [String.t()],
          url: String.t(),
          headers: ObjectStore.upload_headers()
        }

  @typedoc "A pending push: its id, expiry and the uploads still missing."
  @type pending :: %{push_id: Ecto.UUID.t(), expires_at: DateTime.t(), uploads: [upload()]}

  @typedoc "Errors of a push or commit with artifacts."
  @type artifact_error ::
          :object_store_unconfigured
          | :object_store_unavailable
          | {:artifact_size_mismatch,
             %{sha256: String.t(), size: pos_integer(), path: String.t()}}
          | {:artifact_quota_exceeded, pos_integer()}
          | {:uploads_missing, [String.t()]}

  @doc """
  Stores a push from a normalized body. Returns `{:ok, :created, version,
  replaced}` with `replaced` the previous latest version number (nil for
  a new change), `{:ok, :duplicate, latest, latest_number}`, or an error:
  `{:invalid_body, errors}`, `{:stored_change_archived, change_id}` or
  `:not_found` (the project was deleted).

  A push declaring an artifact digest the project does not store returns
  `{:ok, :pending, pending}` instead (commit it with `commit/3`), or one
  of the `t:artifact_error/0` errors. Option `:body_sha256`, the SHA-256
  of the raw body, identifies the same push sent again (default: the
  canonical JSON digest of `body`).
  """
  @spec push(Project.t(), ApiKey.t(), term(), keyword()) ::
          {:ok, :created | :duplicate, Version.t(), pos_integer() | nil}
          | {:ok, :pending, pending()}
          | {:error,
             :not_found
             | {:invalid_body, DocumentErrors.errors()}
             | {:stored_change_archived, String.t()}
             | artifact_error()}
  def push(%Project{} = project, %ApiKey{} = api_key, body, opts \\ []) do
    with {:ok, push} <- Push.validate(body) do
      if push.artifacts == [] do
        push_files(project, api_key, push)
      else
        body_sha256 = opts[:body_sha256] || JsonDocument.digest(body)
        push_with_artifacts(project, api_key, push, body, body_sha256)
      end
    end
  end

  defp push_files(project, api_key, push) do
    Repo.transaction(fn -> push_locked(project, api_key, push) end)
    |> case do
      {:ok, {status, version, replaced}} -> {:ok, status, version, replaced}
      {:error, reason} -> {:error, reason}
    end
  end

  defp push_locked(project, api_key, push) do
    ChangeRequests.lock_change_id(project.id, push.change_id)
    lock_project(project)

    case Repo.get_by(Change, project_id: project.id, change_id: push.change_id) do
      nil ->
        change = %Change{project_id: project.id, change_id: push.change_id, latest_version: 0}
        {:created, insert_version(change, api_key, push), nil}

      %Change{} = change ->
        latest =
          Repo.get_by!(Version, stored_change_id: change.id, version: change.latest_version)

        cond do
          latest.digest == push.digest ->
            {:duplicate, preload(%{latest | stored_change: change}), latest.version}

          change.status == "archived" ->
            Repo.rollback({:stored_change_archived, change.change_id})

          true ->
            {:created, insert_version(change, api_key, push), latest.version}
        end
    end
  end

  defp lock_project(project) do
    query = from p in Project, where: p.id == ^project.id, lock: "FOR KEY SHARE", select: p.id
    if Repo.one(query) == nil, do: Repo.rollback(:not_found)
  end

  defp insert_version(change, api_key, push, objects \\ %{}) do
    now = DateTime.utc_now()
    number = change.latest_version + 1

    listed = %{
      latest_version: number,
      status: push.status,
      size: push.size,
      door: push.door,
      capabilities: push.capabilities,
      depends_on: push.depends_on,
      last_pushed_at: now
    }

    change =
      if change.id,
        do: change |> Ecto.Changeset.change(listed) |> Repo.update!(),
        else: change |> struct(listed) |> Map.put(:inserted_at, now) |> Repo.insert!()

    version =
      Repo.insert!(
        %Version{
          stored_change_id: change.id,
          version: number,
          status: push.status,
          size: push.size,
          door: push.door,
          capabilities: push.capabilities,
          depends_on: push.depends_on,
          links: push.links,
          files: push.files,
          digest: push.digest,
          commit: push.source.commit,
          branch: push.source.branch,
          dirty: push.source.dirty,
          account_user_id: api_key.account_user_id,
          api_key_id: api_key.id,
          inserted_at: now
        },
        log: false
      )

    if push.artifacts != [] do
      Repo.insert_all(
        VersionArtifact,
        Enum.map(push.artifacts, fn artifact ->
          %{version_id: version.id, path: artifact.path, object_id: objects[artifact.sha256].id}
        end)
      )
    end

    ProjectEvents.record(
      change.project_id,
      nil,
      "change_pushed",
      %{"change_id" => change.change_id, "version" => number},
      Review.cli_actor(api_key)
    )

    preload(%{version | stored_change: change})
  end

  defp preload(version), do: Repo.preload(version, [:account_user, artifacts: :object])

  @doc """
  One page of the project's stored changes, newest latest push first and
  then by id. Params: `"limit"` (1 to #{@max_page_size}, default
  #{@default_page_size}), `"cursor"` and `"status"` (matched against the
  latest version). `change_requests` maps each listed id to its linked
  change requests, by number; an id with none is absent.

  The option `statuses:`, which the API never sets, keeps only changes
  whose latest status is one of the given (the dashboard's Active filter
  passes `~w(proposed approved)`).
  """
  @spec list(Project.t(), map(), keyword()) ::
          {:ok,
           %{
             changes: [Change.t()],
             change_requests: %{String.t() => [%{number: pos_integer(), state: String.t()}]},
             next_cursor: String.t() | nil
           }}
          | {:error, Ecto.Changeset.t()}
  def list(%Project{id: project_id}, params, opts \\ []) do
    with {:ok, params} <- list_params(params) do
      statuses = Keyword.get(opts, :statuses)

      changes =
        Change
        |> where(project_id: ^project_id)
        |> then(&if params.status, do: where(&1, status: ^params.status), else: &1)
        |> then(&if statuses, do: where(&1, [c], c.status in ^statuses), else: &1)
        |> after_cursor(params.cursor)
        |> order_by([c], desc: c.last_pushed_at, asc: c.change_id)
        |> limit(^(params.limit + 1))
        |> Repo.all()

      {page, rest} = Enum.split(changes, params.limit)
      next = if rest != [], do: encode_cursor(List.last(page))
      {:ok, %{changes: page, change_requests: page_links(project_id, page), next_cursor: next}}
    end
  end

  @doc """
  How many of the project's stored changes have each latest status: every
  status of `GoodFlows.StoredChanges.Push.statuses/0` is a key, zero when
  none.
  """
  @spec status_counts(Project.t()) :: %{String.t() => non_neg_integer()}
  def status_counts(%Project{id: project_id}) do
    counts =
      Repo.all(
        from c in Change,
          where: c.project_id == ^project_id,
          group_by: c.status,
          select: {c.status, count(c.id)}
      )

    Map.merge(Map.new(Push.statuses(), &{&1, 0}), Map.new(counts))
  end

  @doc "The ids among `change_ids` that name a stored change of the project."
  @spec stored_ids(Project.t(), [String.t()]) :: [String.t()]
  def stored_ids(_project, []), do: []

  def stored_ids(%Project{id: project_id}, change_ids) when is_list(change_ids) do
    Repo.all(
      from c in Change,
        where: c.project_id == ^project_id and c.change_id in ^change_ids,
        select: c.change_id
    )
  end

  defp list_params(params) do
    types = %{limit: :integer, cursor: :string, status: :string}

    {%{limit: @default_page_size, cursor: nil, status: nil}, types}
    |> Ecto.Changeset.cast(params, Map.keys(types), empty_values: [])
    |> Ecto.Changeset.validate_number(:limit,
      greater_than_or_equal_to: 1,
      less_than_or_equal_to: @max_page_size
    )
    |> Ecto.Changeset.validate_inclusion(:status, Push.statuses())
    |> KeysetCursor.put_cursor(&decode_cursor/1)
    |> Ecto.Changeset.apply_action(:list)
  end

  defp after_cursor(query, nil), do: query

  defp after_cursor(query, {at, change_id}) do
    where(
      query,
      [c],
      c.last_pushed_at < ^at or (c.last_pushed_at == ^at and c.change_id > ^change_id)
    )
  end

  defp encode_cursor(%Change{last_pushed_at: at, change_id: change_id}),
    do: Base.url_encode64("v1:#{DateTime.to_unix(at, :microsecond)}:#{change_id}", padding: false)

  defp decode_cursor(cursor) do
    with {:ok, decoded} <- Base.url_decode64(cursor, padding: false),
         [_all, micros, change_id] <- Regex.run(@cursor, decoded),
         {:ok, at} <- DateTime.from_unix(String.to_integer(micros), :microsecond) do
      {:ok, {at, change_id}}
    else
      _other -> :error
    end
  end

  @doc """
  The stored change `change_id` with its latest version and the change
  requests of the project linking it, or `:not_found`.
  """
  @spec get(Project.t(), String.t()) ::
          {:ok, %{version: Version.t(), change_requests: [link()]}} | {:error, :not_found}
  def get(%Project{} = project, change_id) do
    with {:ok, change} <- fetch(project, change_id) do
      version =
        Version
        |> Repo.get_by!(stored_change_id: change.id, version: change.latest_version)
        |> Map.put(:stored_change, change)
        |> preload()

      {:ok, %{version: version, change_requests: links(project.id, change_id)}}
    end
  end

  @doc """
  Version `number` of the stored change `change_id`: `:not_found` when
  there is no such change, `:version_not_found` when it has no such version.
  """
  @spec get_version(Project.t(), String.t(), pos_integer()) ::
          {:ok, Version.t()} | {:error, :not_found | :version_not_found}
  def get_version(%Project{} = project, change_id, number) do
    with {:ok, change} <- fetch(project, change_id) do
      case Repo.get_by(Version, stored_change_id: change.id, version: number) do
        nil -> {:error, :version_not_found}
        version -> {:ok, preload(%{version | stored_change: change})}
      end
    end
  end

  @doc """
  One page of the stored change's versions, newest first, each with its
  `stored_change`. Params: `"limit"` (1 to #{@max_page_size}, default
  #{@default_page_size}) and `"cursor"`.
  """
  @spec list_versions(Project.t(), String.t(), map()) ::
          {:ok, %{versions: [Version.t()], next_cursor: String.t() | nil}}
          | {:error, :not_found | Ecto.Changeset.t()}
  def list_versions(%Project{} = project, change_id, params) do
    with {:ok, change} <- fetch(project, change_id),
         {:ok, %{limit: limit, cursor: cursor}} <-
           KeysetCursor.integer_page_params(params, @default_page_size, @max_page_size) do
      versions =
        Version
        |> where(stored_change_id: ^change.id)
        |> then(&if cursor, do: where(&1, [v], v.version < ^cursor), else: &1)
        |> order_by(desc: :version)
        |> limit(^(limit + 1))
        |> preload(:account_user)
        |> Repo.all()
        |> Enum.map(&%{&1 | stored_change: change})

      {page, rest} = Enum.split(versions, limit)
      next = if rest != [], do: KeysetCursor.encode_integer(List.last(page).version)
      {:ok, %{versions: page, next_cursor: next}}
    end
  end

  @doc """
  Deletes the stored change `change_id` and every version. Returns `:ok`,
  `{:error, :not_found}`, or `{:error, {:stored_change_linked, links}}`
  while any change request of the project, in any state, links the id.
  """
  @spec delete(Project.t(), ApiKey.t(), String.t()) ::
          :ok | {:error, :not_found | {:stored_change_linked, [link()]}}
  def delete(%Project{} = project, %ApiKey{} = api_key, change_id) do
    Repo.transaction(fn ->
      ChangeRequests.lock_change_id(project.id, change_id)

      with {:ok, change} <- fetch(project, change_id),
           [] <- links(project.id, change_id) do
        Repo.delete!(change)

        Repo.delete_all(
          from p in PendingPush, where: p.project_id == ^project.id and p.change_id == ^change_id
        )

        ProjectEvents.record(
          project.id,
          nil,
          "change_deleted",
          %{"change_id" => change_id},
          Review.cli_actor(api_key)
        )
      else
        {:error, :not_found} -> Repo.rollback(:not_found)
        links -> Repo.rollback({:stored_change_linked, links})
      end
    end)
    |> case do
      {:ok, _event} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp fetch(%Project{id: project_id}, change_id) when is_binary(change_id) do
    case Repo.get_by(Change, project_id: project_id, change_id: change_id) do
      nil -> {:error, :not_found}
      change -> {:ok, change}
    end
  end

  # One query for the whole page: change id => [%{number, state}] by number.
  defp page_links(_project_id, []), do: %{}

  defp page_links(project_id, changes) do
    ids = Enum.map(changes, & &1.change_id)

    Repo.all(
      from c in ChangeRequest,
        where: c.project_id == ^project_id and c.change_id in ^ids,
        order_by: [c.change_id, c.number],
        select: {c.change_id, %{number: c.number, state: c.state}}
    )
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end

  defp links(project_id, change_id) do
    Repo.all(
      from c in ChangeRequest,
        where: c.project_id == ^project_id and c.change_id == ^change_id,
        order_by: c.number,
        select: %{number: c.number, state: c.state}
    )
  end

  ## Artifacts

  @doc false
  # Serializes pushes, commits and the sweep over one project's artifact objects.
  @spec lock_objects(Ecto.UUID.t()) :: :ok
  def lock_objects(project_id) do
    Repo.query!(
      "SELECT pg_advisory_xact_lock(hashtextextended('stored_change_objects:' || $1, 0))",
      [project_id],
      log: false
    )

    :ok
  end

  @doc "The project's storage cap on distinct artifact bytes."
  @spec artifact_quota_bytes() :: pos_integer()
  def artifact_quota_bytes,
    do:
      Application.get_env(
        :good_flows,
        :stored_change_artifact_quota_bytes,
        @default_artifact_quota_bytes
      )

  defp push_with_artifacts(project, api_key, push, body, body_sha256) do
    shas = push.artifacts |> Enum.map(& &1.sha256) |> Enum.uniq()

    with :ok <- check_sizes(push.artifacts, objects(project.id, shas)),
         :ok <- check_store(),
         {:ok, verified} <- verify_declared(project.id, push.artifacts) do
      Repo.transaction(fn ->
        push_artifacts_locked(project, api_key, push, body, body_sha256, verified)
      end)
      |> case do
        {:ok, {:pending, pending}} -> {:ok, :pending, pending}
        {:ok, {status, version, replaced}} -> {:ok, status, version, replaced}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  defp check_store,
    do: if(ObjectStore.configured?(), do: :ok, else: {:error, :object_store_unconfigured})

  # sha256 => {object, used?}: used while a stored version or an unexpired
  # pending push declares it.
  defp objects(project_id, shas) do
    now = DateTime.utc_now()

    Repo.all(
      from o in Object,
        where: o.project_id == ^project_id and o.sha256 in ^shas,
        select:
          {o,
           fragment(
             "EXISTS (SELECT 1 FROM stored_change_version_artifacts va WHERE va.object_id = ?) OR EXISTS (SELECT 1 FROM stored_change_push_artifacts pa JOIN stored_change_pushes p ON p.id = pa.push_id WHERE pa.object_id = ? AND p.expires_at > ?)",
             o.id,
             o.id,
             ^now
           )}
    )
    |> Map.new(fn {object, used?} -> {object.sha256, {object, used?}} end)
  end

  # A stored or reserved digest keeps the size its first declaration fixed;
  # one nothing uses is neither, whether or not its object is in the store.
  defp check_sizes(artifacts, objects) do
    Enum.find_value(artifacts, :ok, fn artifact ->
      case objects[artifact.sha256] do
        {%Object{size: size}, true} when size != artifact.size ->
          {:error,
           {:artifact_size_mismatch, %{sha256: artifact.sha256, size: size, path: artifact.path}}}

        _other ->
          nil
      end
    end)
  end

  # Checks the store for the declared objects not yet found there, so an
  # object uploaded since an earlier push or commit is not asked for again.
  defp verify_declared(project_id, artifacts) do
    declared =
      Enum.reduce(artifacts, dynamic(false), fn artifact, declared ->
        dynamic([o], ^declared or (o.sha256 == ^artifact.sha256 and o.size == ^artifact.size))
      end)

    Object
    |> where([o], o.project_id == ^project_id and not o.verified)
    |> where(^declared)
    |> Repo.all()
    |> check_objects()
  end

  # Heads `objects` with bounded concurrency within the store time limit.
  # Returns the `{id, object_key}` of each found with its size and SHA-256.
  defp check_objects([]), do: {:ok, []}

  defp check_objects(objects) do
    task =
      Task.async(fn ->
        objects
        |> Task.async_stream(&{&1, check_object(&1)},
          max_concurrency: @store_concurrency,
          timeout: :infinity
        )
        |> Enum.map(fn {:ok, result} -> result end)
      end)

    case Task.yield(task, @store_timeout_ms) || Task.shutdown(task, :brutal_kill) do
      {:ok, results} ->
        if Enum.any?(results, &match?({_object, :unavailable}, &1)),
          do: {:error, :object_store_unavailable},
          else: {:ok, for({object, :ok} <- results, do: {object.id, object.object_key})}

      _timeout ->
        {:error, :object_store_unavailable}
    end
  end

  defp check_object(%Object{} = object),
    do: ObjectStore.check(object.object_key, object.size, object.sha256)

  defp mark_verified([]), do: :ok

  defp mark_verified(found) do
    for {id, object_key} <- found do
      Repo.update_all(from(o in Object, where: o.id == ^id and o.object_key == ^object_key),
        set: [verified: true]
      )
    end

    :ok
  end

  defp push_artifacts_locked(project, api_key, push, body, body_sha256, verified) do
    ChangeRequests.lock_change_id(project.id, push.change_id)
    lock_project(project)
    lock_objects(project.id)
    mark_verified(verified)

    shas = push.artifacts |> Enum.map(& &1.sha256) |> Enum.uniq()
    objects = objects(project.id, shas)

    with :ok <- check_sizes(push.artifacts, objects),
         :ok <- check_quota(project.id, push.artifacts, objects) do
      :ok
    else
      {:error, reason} -> Repo.rollback(reason)
    end

    missing = Enum.reject(shas, &match?({%Object{verified: true}, true}, objects[&1]))

    case latest(project, push.change_id) do
      {_change, latest} when latest.digest == push.digest ->
        finish_resent(project, api_key, body_sha256, preload(latest), :duplicate, latest.version)

      {%Change{status: "archived"} = change, _latest} ->
        Repo.rollback({:stored_change_archived, change.change_id})

      found when missing == [] ->
        objects = Map.new(objects, fn {sha, {o, _}} -> {sha, o} end)
        {:created, version, replaced} = create(project, api_key, push, found, objects)
        finish_resent(project, api_key, body_sha256, version, :created, replaced)

      _found ->
        {:pending, open_push(project, api_key, push, body, body_sha256, objects, missing)}
    end
  end

  # A resend of a pending push's body that stores or matches a version
  # commits that push with this answer, so a later commit answers the same.
  defp finish_resent(project, api_key, body_sha256, version, status, replaced) do
    case resendable_push(project, api_key, body_sha256) do
      nil -> :ok
      pending -> finish(pending, version, Atom.to_string(status), replaced)
    end

    {status, version, replaced}
  end

  defp resendable_push(project, api_key, body_sha256) do
    now = DateTime.utc_now()

    Repo.one(
      from p in PendingPush,
        where:
          p.project_id == ^project.id and p.api_key_id == ^api_key.id and
            p.body_sha256 == ^body_sha256 and p.status == "pending" and p.expires_at > ^now,
        limit: 1,
        lock: "FOR UPDATE"
    )
  end

  # The change's latest version with `stored_change` set, or nil.
  defp latest(project, change_id) do
    case Repo.get_by(Change, project_id: project.id, change_id: change_id) do
      nil ->
        nil

      change ->
        latest =
          Repo.get_by!(Version, stored_change_id: change.id, version: change.latest_version)

        {change, %{latest | stored_change: change}}
    end
  end

  defp create(project, api_key, push, nil, objects) do
    change = %Change{project_id: project.id, change_id: push.change_id, latest_version: 0}
    {:created, insert_version(change, api_key, push, objects), nil}
  end

  defp create(_project, api_key, push, {change, latest}, objects),
    do: {:created, insert_version(change, api_key, push, objects), latest.version}

  # New digests (not used by a stored version or unexpired pending push)
  # may not bring the project's distinct artifact bytes over the cap.
  defp check_quota(project_id, artifacts, objects) do
    new_bytes =
      artifacts
      |> Enum.uniq_by(& &1.sha256)
      |> Enum.reject(&match?({_object, true}, objects[&1.sha256]))
      |> Enum.map(& &1.size)
      |> Enum.sum()

    cap = artifact_quota_bytes()

    if new_bytes > 0 and used_bytes(project_id) + new_bytes > cap,
      do: {:error, {:artifact_quota_exceeded, cap}},
      else: :ok
  end

  defp used_bytes(project_id) do
    %{rows: [[bytes]]} =
      Repo.query!(
        """
        SELECT COALESCE(sum(o.size), 0)::bigint FROM stored_change_objects o
        WHERE o.project_id = $1 AND (
          EXISTS (SELECT 1 FROM stored_change_version_artifacts va WHERE va.object_id = o.id)
          OR EXISTS (SELECT 1 FROM stored_change_push_artifacts pa
                     JOIN stored_change_pushes p ON p.id = pa.push_id
                     WHERE pa.object_id = o.id AND p.expires_at > $2))
        """,
        [Ecto.UUID.dump!(project_id), DateTime.utc_now()],
        log: false
      )

    bytes
  end

  defp open_push(project, api_key, push, body, body_sha256, objects, missing) do
    objects = reserve_objects(project.id, push.artifacts, objects)

    expires_at =
      DateTime.add(DateTime.utc_now(), Caches.setting(:cache_reservation_ttl_seconds), :second)

    pending =
      case resendable_push(project, api_key, body_sha256) do
        %PendingPush{} = reused ->
          reused |> Ecto.Changeset.change(expires_at: expires_at) |> Repo.update!()

        nil ->
          pending =
            Repo.insert!(
              %PendingPush{
                project_id: project.id,
                change_id: push.change_id,
                api_key_id: api_key.id,
                body_sha256: body_sha256,
                body: body,
                status: "pending",
                expires_at: expires_at
              },
              log: false
            )

          Repo.insert_all(
            "stored_change_push_artifacts",
            Enum.map(push.artifacts, fn artifact ->
              %{
                push_id: Ecto.UUID.dump!(pending.id),
                path: artifact.path,
                object_id: Ecto.UUID.dump!(objects[artifact.sha256].id)
              }
            end)
          )

          pending
      end

    paths = Enum.group_by(push.artifacts, & &1.sha256, & &1.path)
    uploads = presign(Enum.map(missing, &objects[&1]), paths)
    %{push_id: pending.id, expires_at: pending.expires_at, uploads: uploads}
  end

  # Creates the object row of each new digest; an existing row nothing uses
  # takes this push's size and content type. One whose object is in the
  # store, or whose last upload URL is still valid, moves to a new object
  # key when its size or type differs and queues the old object's deletion,
  # so neither a stale object nor a late upload is served with the new type.
  defp reserve_objects(project_id, artifacts, objects) do
    artifacts
    |> Enum.uniq_by(& &1.sha256)
    |> Map.new(fn artifact ->
      object =
        case objects[artifact.sha256] do
          nil ->
            id = Ecto.UUID.generate()

            Repo.insert!(%Object{
              id: id,
              project_id: project_id,
              sha256: artifact.sha256,
              size: artifact.size,
              content_type: artifact.content_type,
              object_key: Object.object_key(project_id, id)
            })

          {%Object{} = object, false}
          when object.size != artifact.size or object.content_type != artifact.content_type ->
            retake(object, artifact)

          {object, _used?} ->
            object
        end

      {artifact.sha256, object}
    end)
  end

  defp retake(%Object{} = object, artifact) do
    if object.verified or upload_live?(object) do
      rekey(object, artifact)
    else
      object
      |> Ecto.Changeset.change(size: artifact.size, content_type: artifact.content_type)
      |> Repo.update!()
    end
  end

  defp upload_live?(%Object{upload_expires_at: nil}), do: false

  defp upload_live?(%Object{upload_expires_at: expires_at}),
    do: DateTime.after?(expires_at, DateTime.utc_now())

  defp rekey(%Object{} = object, artifact) do
    Repo.query!(
      """
      INSERT INTO cache_object_deletions (object_key, inserted_at, delete_after)
      VALUES ($1, timezone('UTC', now()),
              GREATEST(timezone('UTC', now()), COALESCE($2, timezone('UTC', now()))))
      ON CONFLICT DO NOTHING
      """,
      [object.object_key, object.upload_expires_at]
    )

    object
    |> Ecto.Changeset.change(
      size: artifact.size,
      content_type: artifact.content_type,
      verified: false,
      object_key: Object.object_key(object.project_id, Ecto.UUID.generate())
    )
    |> Repo.update!()
  end

  # Signs each upload, then records an `upload_expires_at` no earlier than
  # the URL's expiry (the deletion queue waits for it).
  defp presign(objects, paths) do
    ttl = Caches.setting(:cache_upload_url_ttl_seconds)

    uploads =
      Enum.map(objects, fn object ->
        {url, headers} =
          ObjectStore.presign_put(object.object_key, %{
            size: object.size,
            sha256: object.sha256,
            content_type: object.content_type,
            expires_in: ttl
          })

        %{
          sha256: object.sha256,
          paths: Enum.sort(paths[object.sha256]),
          url: url,
          headers: headers
        }
      end)

    ids = Enum.map(objects, & &1.id)
    expires_at = DateTime.add(DateTime.utc_now(), ttl, :second)
    Repo.update_all(from(o in Object, where: o.id in ^ids), set: [upload_expires_at: expires_at])
    Enum.sort_by(uploads, & &1.sha256)
  end

  @doc """
  Commits pending push `push_id` of the key that made it, answering as a
  push does: `{:ok, :created | :duplicate, version, replaced}`. A push
  already committed answers as its first successful commit did. Errors:
  `:not_found` (unknown, expired or ended push, or another key's),
  `{:uploads_missing, paths}` (the push stays committable),
  `{:stored_change_archived, change_id}` (the push ends),
  `:object_store_unconfigured` and `:object_store_unavailable`.
  """
  @spec commit(Project.t(), ApiKey.t(), String.t()) ::
          {:ok, :created | :duplicate, Version.t(), pos_integer() | nil}
          | {:error, :not_found | {:stored_change_archived, String.t()} | artifact_error()}
  def commit(%Project{} = project, %ApiKey{} = api_key, push_id) do
    with {:ok, pending} <- fetch_push(project, api_key, push_id) do
      case pending.status do
        "committed" -> {:ok, committed(pending)}
        "pending" -> commit_pending(project, api_key, pending)
      end
      |> case do
        {:ok, {status, version, replaced}} -> {:ok, status, version, replaced}
        other -> other
      end
    end
  end

  defp fetch_push(project, %ApiKey{id: api_key_id}, push_id) do
    with true <- RunValidator.canonical_uuid?(push_id),
         %PendingPush{api_key_id: ^api_key_id} = pending <-
           Repo.get_by(PendingPush, id: push_id, project_id: project.id),
         true <- DateTime.after?(pending.expires_at, DateTime.utc_now()) do
      {:ok, pending}
    else
      _other -> {:error, :not_found}
    end
  end

  defp committed(%PendingPush{} = pending) do
    version =
      Version
      |> Repo.get!(pending.result_version_id)
      |> Repo.preload(:stored_change)
      |> preload()

    status = if pending.result_status == "duplicate", do: :duplicate, else: :created
    {status, version, pending.result_replaced}
  end

  defp push_objects(pending_id) do
    Repo.all(
      from a in "stored_change_push_artifacts",
        join: o in Object,
        on: o.id == a.object_id,
        where: a.push_id == type(^pending_id, :binary_id),
        select: {a.path, o}
    )
  end

  defp commit_pending(project, api_key, pending) do
    artifacts = push_objects(pending.id)

    with :ok <- check_store(),
         {:ok, found} <-
           artifacts
           |> Enum.map(&elem(&1, 1))
           |> Enum.reject(& &1.verified)
           |> Enum.uniq_by(& &1.id)
           |> check_objects() do
      mark_verified(found)
      found_ids = MapSet.new(found, &elem(&1, 0))

      missing =
        for {path, object} <- artifacts,
            not object.verified and not MapSet.member?(found_ids, object.id),
            do: path

      if missing == [],
        do: store_commit(project, api_key, pending),
        else: {:error, {:uploads_missing, Enum.sort(missing)}}
    end
  end

  defp store_commit(project, api_key, pending) do
    Repo.transaction(fn -> commit_locked(project, api_key, pending) end)
    |> case do
      {:ok, {:archived, change_id}} -> {:error, {:stored_change_archived, change_id}}
      {:ok, {:committed, again}} -> {:ok, committed(again)}
      {:ok, result} -> {:ok, result}
      {:error, reason} -> {:error, reason}
    end
  end

  defp commit_locked(project, api_key, pending) do
    ChangeRequests.lock_change_id(project.id, pending.change_id)
    lock_project(project)
    lock_objects(project.id)
    now = DateTime.utc_now()

    case Repo.one(from p in PendingPush, where: p.id == ^pending.id, lock: "FOR UPDATE") do
      %PendingPush{status: "committed"} = again ->
        {:committed, again}

      %PendingPush{status: "pending"} = pending ->
        if not DateTime.after?(pending.expires_at, now), do: Repo.rollback(:not_found)
        commit_checked(project, api_key, pending)

      nil ->
        Repo.rollback(:not_found)
    end
  end

  defp commit_checked(project, api_key, pending) do
    artifacts = push_objects(pending.id)

    case for({path, %Object{verified: false}} <- artifacts, do: path) do
      [] -> :ok
      missing -> Repo.rollback({:uploads_missing, Enum.sort(missing)})
    end

    {:ok, push} = Push.validate(pending.body)
    objects = Map.new(artifacts, fn {_path, object} -> {object.sha256, object} end)

    case latest(project, push.change_id) do
      {_change, latest} when latest.digest == push.digest ->
        finish(pending, latest, "duplicate", latest.version)
        {:duplicate, preload(latest), latest.version}

      {%Change{status: "archived"} = change, _latest} ->
        Repo.delete!(pending)
        {:archived, change.change_id}

      found ->
        {:created, version, replaced} = create(project, api_key, push, found, objects)
        finish(pending, version, "created", replaced)
        {:created, version, replaced}
    end
  end

  defp finish(pending, version, status, replaced) do
    pending
    |> Ecto.Changeset.change(
      status: "committed",
      result_version_id: version.id,
      result_status: status,
      result_replaced: replaced
    )
    |> Repo.update!()
  end

  @doc """
  The object of artifact `path` (with its leading `artifacts/`) of version
  `number` of the stored change `change_id`: `:not_found`,
  `:version_not_found` or `:artifact_not_found` otherwise.
  """
  @spec get_artifact(Project.t(), String.t(), pos_integer(), String.t()) ::
          {:ok, Object.t()} | {:error, :not_found | :version_not_found | :artifact_not_found}
  def get_artifact(%Project{} = project, change_id, number, path) do
    with {:ok, version} <- get_version(project, change_id, number) do
      case Enum.find(version.artifacts, &(&1.path == path)) do
        nil -> {:error, :artifact_not_found}
        artifact -> {:ok, artifact.object}
      end
    end
  end

  @doc "Presigns a download of an artifact object; the store serves its content type."
  @spec download_url(Object.t()) :: String.t()
  def download_url(%Object{object_key: object_key}),
    do:
      ObjectStore.presign_get(object_key, %{
        expires_in: Caches.setting(:cache_download_url_ttl_seconds)
      })
end
