defmodule GoodFlows.Deployments do
  @moduledoc """
  Deployments (the `deployments` capability): each deployment of a
  published release of a project to a named environment, and whether it
  succeeded.

  `start/3` stores a deployment `in_progress` and `finish/4` sets its
  status once to `succeeded` or `failed`; each records a
  `deployment_status_changed` event in the same transaction. Sending the
  status a finished deployment already has returns it again with no
  event; any other change is `{:deployment_finished, status}`.

  A project holds at most one deployment per `external_id`, the caller's
  own id for it, in each environment. A start that repeats an `external_id`
  its environment has returns the stored deployment when its version and url
  are the same, and is a conflict otherwise; neither stores or records
  anything. The unique index decides between simultaneous starts, through
  `INSERT … ON CONFLICT DO NOTHING`: a start waits for an open one with its
  `external_id` and environment and then repeats it, or stores its own when
  that one rolled back.

  An environment's current release is its latest succeeded deployment:
  the one that finished last (ties by id). `in_progress` and `failed`
  deployments never become current. A deployment keeps its release and
  its project from being deleted (foreign keys without cascade).
  """
  import Ecto.Query

  alias GoodFlows.Accounts.ApiKey
  alias GoodFlows.Deployments.{Deployment, StorageError}
  alias GoodFlows.DocumentErrors
  alias GoodFlows.KeysetCursor
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Projects.Project
  alias GoodFlows.Releases.Release
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.StorageErrors
  alias GoodFlows.TestReports.Shape
  alias GoodFlows.WorkflowRuns.Validator

  @statuses ~w(in_progress succeeded failed)
  @final_statuses ~w(succeeded failed)
  @max_url_bytes 2_048
  @external_id ~r/\A[A-Za-z0-9][A-Za-z0-9._:-]{0,127}\z/
  @external_id_rule "must be 1 to 128 letters, digits, dots, underscores, colons or hyphens, " <>
                      "starting with a letter or digit"
  @default_page_size 50
  @max_page_size 200

  @typedoc "The current release of an environment, or nil."
  @type current :: %{
          version: String.t(),
          commit: String.t(),
          deployment_id: Ecto.UUID.t(),
          deployed_at: DateTime.t()
        }

  @typedoc "A started deployment; `created` is false when the start repeated a stored one."
  @type started :: %{deployment: Deployment.t(), created: boolean()}

  @typedoc "An environment with its current release."
  @type environment :: %{name: String.t(), current: current() | nil}

  @doc """
  Starts a deployment from a normalized JSON body (`version`,
  `environment`, optional `url` and `external_id`) and records
  `deployment_status_changed` from null to `in_progress`. Errors:

    * `{:invalid_body, errors}` – an invalid field, or a version that names
      no published release of the project
    * `{:external_id_conflict, deployment_id, fields}` – the environment's
      deployment with this `external_id` differs in `fields`, `"version"`,
      `"url"` or both
    * `:deployment_storage_unavailable` – only with an `external_id`: the
      database timed out or failed transiently, so the deployment may or may
      not be stored, and the same body is safe to send again. Without an
      `external_id` the exception is raised, because a retry could store a
      duplicate
    * `:not_found` – only with an `external_id`: the project was deleted
      before the insert
  """
  @spec start(Project.t(), ApiKey.t(), term()) ::
          {:ok, started()}
          | {:error,
             {:invalid_body, DocumentErrors.errors()}
             | {:external_id_conflict, Ecto.UUID.t(), [String.t()]}
             | :deployment_storage_unavailable
             | :not_found}
  def start(%Project{} = project, %ApiKey{} = api_key, body) do
    with {:ok, attrs} <- validate_start(body), do: store(project, api_key, attrs)
  end

  defp store(project, api_key, %{external_id: nil} = attrs),
    do: transact(project, api_key, attrs)

  defp store(project, api_key, attrs) do
    StorageErrors.persist(fn -> transact(project, api_key, attrs) end,
      unavailable: :deployment_storage_unavailable,
      project_fkey: "deployments_project_id_fkey",
      storage_error: StorageError,
      label: "Deployment storage failed"
    )
  end

  defp transact(project, api_key, attrs),
    do: Repo.transaction(fn -> insert_or_repeat(project, api_key, attrs) end)

  defp insert_or_repeat(project, api_key, attrs) do
    # FOR KEY SHARE keeps a concurrent delete of the release waiting until
    # the deployment that names it commits, which then refuses the delete.
    release =
      Repo.one(
        from r in Release,
          where:
            r.project_id == ^project.id and r.version == ^attrs.version and
              r.status == "published",
          lock: "FOR KEY SHARE"
      )

    if is_nil(release) do
      Repo.rollback(
        {:invalid_body,
         %{
           "version" => [
             "names no published release of this project; create and publish " <>
               "release #{attrs.version} first"
           ]
         }}
      )
    end

    row = %{
      id: Ecto.UUID.generate(),
      project_id: project.id,
      release_id: release.id,
      environment: attrs.environment,
      url: attrs.url,
      external_id: attrs.external_id,
      status: "in_progress",
      started_at: DateTime.utc_now(),
      account_user_id: api_key.account_user_id,
      api_key_id: api_key.id
    }

    # Null external ids never conflict, so a start without one always inserts.
    case Repo.insert_all(Deployment, [row],
           on_conflict: :nothing,
           conflict_target: [:project_id, :external_id, :environment],
           returning: true
         ) do
      {1, [deployment]} ->
        deployment = %{deployment | release: release}
        record_event(project, api_key, deployment, nil)
        %{deployment: deployment, created: true}

      {0, []} ->
        %{deployment: repeat(project, attrs), created: false}
    end
  end

  defp repeat(project, attrs) do
    stored =
      Repo.one!(
        from d in Deployment,
          where:
            d.project_id == ^project.id and d.external_id == ^attrs.external_id and
              d.environment == ^attrs.environment,
          preload: :release
      )

    differing =
      for {field, stored_value, value} <- [
            {"version", stored.release.version, attrs.version},
            {"url", stored.url, attrs.url}
          ],
          stored_value != value,
          do: field

    if differing != [], do: Repo.rollback({:external_id_conflict, stored.id, differing})
    stored
  end

  defp validate_start(body) do
    spec =
      {:object,
       %{
         "version" => {:fun, &version_errors/2, :version},
         "environment" => {:fun, &environment_errors/2, :environment},
         "url" => {:optional, {:nullable, {:fun, &url_errors/2, :url}}},
         "external_id" => {:optional, {:nullable, {:fun, &external_id_errors/2, :external_id}}}
       }}

    case Shape.check(body, spec, []) do
      [] ->
        {:ok,
         %{
           version: body["version"],
           environment: body["environment"],
           url: Map.get(body, "url"),
           external_id: Map.get(body, "external_id")
         }}

      errors ->
        {:error, {:invalid_body, DocumentErrors.render(errors)}}
    end
  end

  defp version_errors(value, _path) when is_binary(value) and value != "", do: []

  defp version_errors(_value, path),
    do: [{path, "version must be the version of a published release of this project"}]

  defp environment_errors(value, path) do
    if Validator.valid_name?(value),
      do: [],
      else: [
        {path,
         "environment must be 1 to 64 UTF-8 bytes, with no control characters and not " <>
           "only whitespace, such as production"}
      ]
  end

  defp url_errors(value, path) when is_binary(value) do
    uri = if byte_size(value) <= @max_url_bytes, do: URI.new(value)

    case uri do
      {:ok, %URI{scheme: scheme, host: host}}
      when scheme in ["http", "https"] and is_binary(host) and host != "" ->
        []

      _invalid ->
        [{path, url_message()}]
    end
  end

  defp url_errors(_value, path), do: [{path, url_message()}]

  defp url_message,
    do:
      "url must be an http or https URL of at most #{@max_url_bytes} bytes, such as " <>
        "https://app.example.com"

  defp external_id_errors(value, path) do
    if is_binary(value) and Regex.match?(@external_id, value),
      do: [],
      else: [{path, "external_id " <> @external_id_rule}]
  end

  @doc """
  Sets the status of an `in_progress` deployment to `succeeded` or
  `failed` with `finished_at`, recording `deployment_status_changed`. The
  status a finished deployment already has returns it with no event.
  Errors: `:not_found` (unknown or non-UUID id), `{:invalid_body, …}` on
  `status`, and `{:deployment_finished, status}` for any other change.
  """
  @spec finish(Project.t(), ApiKey.t(), String.t(), term()) ::
          {:ok, Deployment.t()}
          | {:error,
             :not_found
             | {:deployment_finished, String.t()}
             | {:invalid_body, DocumentErrors.errors()}}
  def finish(%Project{} = project, %ApiKey{} = api_key, id, body) do
    with {:ok, uuid} <- cast_id(id) do
      Repo.transaction(fn -> finish_locked(project, api_key, uuid, body) end)
    end
  end

  defp finish_locked(project, api_key, uuid, body) do
    deployment =
      Repo.one(
        from d in Deployment,
          where: d.project_id == ^project.id and d.id == ^uuid,
          lock: "FOR UPDATE",
          preload: :release
      ) || Repo.rollback(:not_found)

    status = body |> validate_status() |> rollback_on_error()

    cond do
      deployment.status == status ->
        deployment

      deployment.status != "in_progress" ->
        Repo.rollback({:deployment_finished, deployment.status})

      true ->
        finished =
          deployment
          |> Ecto.Changeset.change(status: status, finished_at: DateTime.utc_now())
          |> Repo.update!()

        record_event(project, api_key, finished, "in_progress")
        finished
    end
  end

  defp cast_id(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> {:error, :not_found}
    end
  end

  defp validate_status(body) do
    spec =
      {:object,
       %{
         "status" =>
           {:fun,
            fn value, path ->
              if value in @final_statuses,
                do: [],
                else: [{path, "status must be succeeded or failed"}]
            end, :status}
       }}

    case Shape.check(body, spec, []) do
      [] -> {:ok, body["status"]}
      errors -> {:error, {:invalid_body, DocumentErrors.render(errors)}}
    end
  end

  defp rollback_on_error({:ok, value}), do: value
  defp rollback_on_error({:error, reason}), do: Repo.rollback(reason)

  defp record_event(project, api_key, deployment, from) do
    ProjectEvents.record(
      project.id,
      nil,
      "deployment_status_changed",
      %{
        "deployment_id" => deployment.id,
        "version" => deployment.release.version,
        "environment" => deployment.environment,
        "from" => from,
        "to" => deployment.status
      },
      Review.cli_actor(api_key)
    )
  end

  ## Reads

  @doc """
  One page of the project's deployments, newest `started_at` first (ties
  by id), with their release preloaded. Params: `"limit"` (1 to
  #{@max_page_size}, default #{@default_page_size}), `"cursor"`, and the
  exact filters `"environment"`, `"version"`, `"status"` and
  `"external_id"`. A malformed `"external_id"` is an error, not an empty
  page.
  """
  @spec list(Project.t(), map()) ::
          {:ok, %{deployments: [Deployment.t()], next_cursor: String.t() | nil}}
          | {:error, Ecto.Changeset.t()}
  def list(%Project{id: project_id}, params) do
    with {:ok, filters} <- list_params(params) do
      deployments =
        from(d in Deployment,
          join: r in assoc(d, :release),
          where: d.project_id == ^project_id,
          order_by: [desc: d.started_at, desc: d.id],
          limit: ^(filters.limit + 1),
          preload: [release: r]
        )
        |> filter_by(:environment, filters.environment)
        |> filter_by(:status, filters.status)
        |> filter_by(:external_id, filters.external_id)
        |> filter_version(filters.version)
        |> KeysetCursor.before(:started_at, filters.cursor)
        |> Repo.all()

      {page, rest} = Enum.split(deployments, filters.limit)
      next = if rest != [], do: page |> List.last() |> time_id_cursor()
      {:ok, %{deployments: page, next_cursor: next}}
    end
  end

  defp filter_by(query, _field, nil), do: query
  defp filter_by(query, field, value), do: where(query, [d], field(d, ^field) == ^value)

  defp filter_version(query, nil), do: query
  defp filter_version(query, version), do: where(query, [_d, r], r.version == ^version)

  defp list_params(params) do
    types = %{
      limit: :integer,
      cursor: :string,
      environment: :string,
      version: :string,
      status: :string,
      external_id: :string
    }

    defaults = %{
      limit: @default_page_size,
      cursor: nil,
      environment: nil,
      version: nil,
      status: nil,
      external_id: nil
    }

    {defaults, types}
    |> Ecto.Changeset.cast(params, Map.keys(types), empty_values: [])
    |> Ecto.Changeset.validate_number(:limit,
      greater_than_or_equal_to: 1,
      less_than_or_equal_to: @max_page_size
    )
    |> Ecto.Changeset.validate_inclusion(:status, @statuses,
      message: "must be in_progress, succeeded or failed"
    )
    |> Ecto.Changeset.validate_format(:external_id, @external_id, message: @external_id_rule)
    |> KeysetCursor.put_cursor(
      &KeysetCursor.decode_time_id/1,
      "is not a cursor from this list; pass the next_cursor of the previous page"
    )
    |> Ecto.Changeset.apply_action(:list)
  end

  defp time_id_cursor(%Deployment{started_at: started_at, id: id}),
    do: KeysetCursor.encode_time_id(started_at, id)

  @doc """
  Every environment the project has any deployment for, sorted by name,
  each with its current release: the version, commit, deployment id and
  `finished_at` of its latest succeeded deployment, or nil when none
  succeeded.
  """
  @spec environments(Project.t()) :: [environment()]
  def environments(%Project{id: project_id}) do
    names =
      Repo.all(
        from d in Deployment,
          where: d.project_id == ^project_id,
          distinct: true,
          select: d.environment
      )

    current =
      Repo.all(
        from d in Deployment,
          join: r in assoc(d, :release),
          where: d.project_id == ^project_id and d.status == "succeeded",
          distinct: d.environment,
          order_by: [asc: d.environment, desc: d.finished_at, desc: d.id],
          select:
            {d.environment,
             %{
               version: r.version,
               commit: r.commit,
               deployment_id: d.id,
               deployed_at: d.finished_at
             }}
      )
      |> Map.new()

    names
    |> Enum.sort()
    |> Enum.map(&%{name: &1, current: Map.get(current, &1)})
  end

  @doc "The deployments of a release, newest `started_at` first."
  @spec for_release(Release.t()) :: [Deployment.t()]
  def for_release(%Release{id: release_id} = release) do
    Repo.all(
      from d in Deployment,
        where: d.release_id == ^release_id,
        order_by: [desc: d.started_at, desc: d.id]
    )
    |> Enum.map(&%{&1 | release: release})
  end
end
