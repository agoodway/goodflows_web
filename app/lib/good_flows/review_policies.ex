defmodule GoodFlows.ReviewPolicies do
  @moduledoc """
  Versioned `review-policy/1` documents per project (the `review-policy`
  capability).

  A project that never wrote a policy has version 0
  (`GoodFlows.ReviewPolicies.Document.default/0`), which is never stored.
  `write/3` stores version `n + 1` when the body names the current version
  `n` as `previous_version`, under a row lock on the project, so two
  concurrent writes on the same version give one new version and one
  `:policy_version_conflict`. A retry (`previous_version` one below the
  current version, with the current version's `policy` and `note`) returns
  the current version. Only owners and admins write, and a version cannot
  name anyone but a plain member of the account as `orchestrator.user_id`
  (`GoodFlows.ReviewPolicies.Orchestrator`). A version that changes
  `orchestrator.user_id` also changes the service assignments it names or
  drops, in the same transaction
  (`GoodFlows.ServiceAccounts.policy_orchestrator_changed!/4`), so every
  writer (REST, CLI, MCP and the dashboard) follows the same rules.

  A new version recomputes the verdict of every `draft` and `open` change
  request of the project in the same transaction
  (`GoodFlows.ChangeRequests.recompute_after_policy_write/1`).
  """
  import Ecto.Query

  alias GoodFlows.Accounts.{AccountUser, ApiKey}
  alias GoodFlows.ChangeRequests
  alias GoodFlows.JsonDocument
  alias GoodFlows.KeysetCursor
  alias GoodFlows.MergeQueue
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.ReviewPolicies.{Document, Glob, Orchestrator, Version}
  alias GoodFlows.ServiceAccounts

  @default_page_size 50
  @max_page_size 200

  @typedoc "One page of versions; `next_cursor` is nil on the last page."
  @type page :: %{versions: [Version.t()], next_cursor: String.t() | nil}

  @typedoc "Why a write stored nothing."
  @type write_error ::
          :forbidden
          | :not_found
          | :policy_version_conflict
          | {:invalid_body, map()}
          | {:enqueue_failed, term()}

  @doc "The project's current version: the newest stored one, or version 0."
  @spec current(Project.t() | Ecto.UUID.t()) :: Version.t()
  def current(%Project{id: id}), do: current(id)

  def current(project_id) when is_binary(project_id) do
    Version
    |> where(project_id: ^project_id)
    |> order_by(desc: :version)
    |> limit(1)
    |> preload(:account_user)
    |> Repo.one()
    |> case do
      nil -> version_zero(project_id)
      version -> version
    end
  end

  defp version_zero(project_id),
    do: %Version{project_id: project_id, version: 0, document: Document.default()}

  @doc """
  The current version compiled for verdicts: its number, the effective
  document, each `sensitive_paths/1` glob with its outcome and regex, the
  `evidence.ignore_paths` regexes with `Document.builtin_ignore_paths/0`
  added, and the `coverage.ignore_paths` regexes.
  """
  @spec compiled(Ecto.UUID.t()) :: GoodFlows.ChangeRequests.Rules.policy()
  def compiled(project_id) do
    version = current(project_id)
    compile(version.version, version.document)
  end

  @doc """
  Version `number` of the project compiled like `compiled/1`, or the
  current version when `number` is nil.
  """
  @spec compiled(Ecto.UUID.t(), non_neg_integer() | nil) ::
          GoodFlows.ChangeRequests.Rules.policy()
  def compiled(project_id, nil), do: compiled(project_id)

  def compiled(project_id, number) do
    {:ok, version} = get_version(%Project{id: project_id}, number)
    compile(version.version, version.document)
  end

  @doc "Compiles policy `document` as version `number` (see `compiled/1`)."
  @spec compile(non_neg_integer(), map()) :: GoodFlows.ChangeRequests.Rules.policy()
  def compile(number, document) do
    effective = Document.effective(document)

    %{
      version: number,
      effective: effective,
      globs:
        Enum.map(
          sensitive_paths(effective),
          &{&1["glob"], &1["outcome"], Glob.compile(&1["glob"])}
        ),
      ignore: Enum.map(ignore_paths(effective), &Glob.compile/1),
      coverage_ignore: Enum.map(effective["coverage"]["ignore_paths"], &Glob.compile/1)
    }
  end

  @doc """
  The globs left out of evidence and coverage under `effective`: its
  `evidence.ignore_paths` and `Document.builtin_ignore_paths/0`.
  """
  @spec ignore_paths(map()) :: [String.t()]
  def ignore_paths(effective),
    do: Enum.uniq(effective["evidence"]["ignore_paths"] ++ Document.builtin_ignore_paths())

  @doc """
  The `paths` entries in force under `effective`: its `paths` in order,
  then each `Document.builtin_paths/0` entry whose glob it does not list.
  """
  @spec sensitive_paths(map()) :: [map()]
  def sensitive_paths(effective) do
    own = MapSet.new(effective["paths"], & &1["glob"])
    effective["paths"] ++ Enum.reject(Document.builtin_paths(), &MapSet.member?(own, &1["glob"]))
  end

  @doc "Version `number` of the project (0 is the default), or `:not_found`."
  @spec get_version(Project.t(), non_neg_integer()) :: {:ok, Version.t()} | {:error, :not_found}
  def get_version(%Project{id: id}, 0), do: {:ok, version_zero(id)}

  def get_version(%Project{id: id}, number) when is_integer(number) and number > 0 do
    case Repo.one(
           from v in Version,
             where: v.project_id == ^id and v.version == ^number,
             preload: :account_user
         ) do
      nil -> {:error, :not_found}
      version -> {:ok, version}
    end
  end

  def get_version(%Project{}, _number), do: {:error, :not_found}

  @doc """
  One page of stored versions, newest first. Params: `"limit"` (1 to
  #{@max_page_size}, default #{@default_page_size}) and `"cursor"` (the
  previous page's `next_cursor`). A bad value is a changeset error.
  """
  @spec list_versions(Project.t(), map()) :: {:ok, page()} | {:error, Ecto.Changeset.t()}
  def list_versions(%Project{id: id}, params) do
    with {:ok, %{limit: limit, cursor: cursor}} <- list_params(params) do
      versions =
        Version
        |> where(project_id: ^id)
        |> before_cursor(cursor)
        |> order_by(desc: :version)
        |> limit(^(limit + 1))
        |> preload(:account_user)
        |> Repo.all()

      {page, rest} = Enum.split(versions, limit)
      next = if rest != [], do: KeysetCursor.encode_integer(List.last(page).version)
      {:ok, %{versions: page, next_cursor: next}}
    end
  end

  defp before_cursor(query, nil), do: query
  defp before_cursor(query, version), do: where(query, [v], v.version < ^version)

  defp list_params(params),
    do: KeysetCursor.integer_page_params(params, @default_page_size, @max_page_size)

  @doc "`write/3` as the API request made with `api_key` by `account_user`."
  @spec write(Project.t(), AccountUser.t(), ApiKey.t(), term()) ::
          {:ok, :created | :retry, Version.t()} | {:error, write_error()}
  def write(%Project{} = project, %AccountUser{} = account_user, %ApiKey{} = api_key, body),
    do: write(project, Review.cli_actor(account_user, api_key), body)

  @doc """
  Writes a new version as `actor` from a normalized body. Returns `{:ok, :created,
  version}`, `{:ok, :retry, version}` for an exact retry, or an error:
  `:forbidden` (not an owner or admin), `{:invalid_body, errors}` (also
  for an orchestrator that is not a plain member of the account, or a
  newly named service identity that is suspended or revoked, or any newly
  named service identity while service access is off),
  `:policy_version_conflict`, `:not_found` when the project is gone, or
  `{:enqueue_failed, reason}` when the verdict recompute can't be queued.
  """
  @spec write(Project.t(), Review.actor(), term()) ::
          {:ok, :created | :retry, Version.t()} | {:error, write_error()}
  def write(%Project{} = project, %{account_user: %AccountUser{}} = actor, body) do
    with :ok <- require_admin(actor.account_user),
         {:ok, write} <- validate(body) do
      Repo.transaction(fn -> write_locked(project, actor, write) end)
      |> tap(fn _ -> MergeQueue.run_scheduled() end)
      |> case do
        {:ok, {status, version}} -> {:ok, status, Repo.preload(version, :account_user)}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  defp require_admin(account_user),
    do: if(AccountUser.admin?(account_user), do: :ok, else: {:error, :forbidden})

  defp validate(body) do
    case Document.validate_write(body) do
      {:ok, write} -> {:ok, write}
      {:error, errors} -> {:error, {:invalid_body, GoodFlows.DocumentErrors.render(errors)}}
    end
  end

  defp write_locked(project, actor, write) do
    lock = from p in Project, where: p.id == ^project.id, lock: "FOR NO KEY UPDATE", select: p.id
    if Repo.one(lock) == nil, do: Repo.rollback(:not_found)

    current = current(project.id)

    cond do
      retry?(write, current) ->
        {:retry, current}

      error = orchestrator_error(project, write.policy) ->
        Repo.rollback({:invalid_body, %{"policy.orchestrator.user_id" => [error]}})

      write.previous_version == current.version ->
        sync_orchestrator!(project, actor, current, write.policy)

        version =
          %Version{}
          |> Version.changeset(%{
            project_id: project.id,
            version: current.version + 1,
            previous_version: current.version,
            document: write.policy,
            note: write.note,
            account_user_id: actor.account_user.id,
            api_key_id: actor.api_key && actor.api_key.id
          })
          |> Repo.insert!()

        ChangeRequests.recompute_after_policy_write(project)

        ProjectEvents.record(
          project.id,
          nil,
          "policy_version_created",
          %{"version" => version.version, "note" => version.note},
          actor
        )

        {:created, version}

      true ->
        Repo.rollback(:policy_version_conflict)
    end
  end

  # A new orchestrator selection changes the service assignments it names
  # or drops, in this transaction (`GoodFlows.ServiceAccounts`).
  defp sync_orchestrator!(project, actor, current, policy) do
    old = Orchestrator.user_id(Document.effective(current.document)["orchestrator"] || %{})
    new = Orchestrator.user_id(policy["orchestrator"] || %{})

    with false <- old == new,
         {:error, error} <-
           ServiceAccounts.policy_orchestrator_changed!(project, actor.account_user, old, new) do
      Repo.rollback({:invalid_body, %{"policy.orchestrator.user_id" => [error]}})
    end
  end

  defp orchestrator_error(project, policy) do
    user_id = Orchestrator.user_id(policy["orchestrator"] || %{})

    member =
      user_id && Repo.get_by(AccountUser, user_id: user_id, account_id: project.account_id)

    cond do
      user_id == nil ->
        nil

      member == nil ->
        "is not a member of this account; name one of its plain members"

      AccountUser.admin?(member) ->
        "is an owner or admin, who could loosen the orchestrator's limits; name a plain member"

      true ->
        nil
    end
  end

  defp retry?(write, %Version{version: version} = current) when version > 0 do
    write.previous_version == version - 1 and write.note == current.note and
      JsonDocument.digest(write.policy) == JsonDocument.digest(current.document)
  end

  defp retry?(_write, _current), do: false
end
