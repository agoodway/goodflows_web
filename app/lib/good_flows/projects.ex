defmodule GoodFlows.Projects do
  @moduledoc """
  Account-owned projects addressed by slug. Every function takes the owning
  account; another account's project is reported as `:not_found`.
  """
  import Ecto.Query

  require Logger

  alias GoodFlows.Accounts.Account
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo

  @doc """
  Lists the account's active projects ordered by slug, or with
  `archived: true` its archived ones.
  """
  @spec list_projects(Account.t(), keyword()) :: [Project.t()]
  def list_projects(%Account{id: account_id}, opts \\ []) do
    query = from p in Project, where: p.account_id == ^account_id, order_by: [asc: p.slug]

    query =
      if Keyword.get(opts, :archived, false),
        do: where(query, [p], not is_nil(p.archived_at)),
        else: where(query, [p], is_nil(p.archived_at))

    Repo.all(query)
  end

  @doc """
  Archives an active project: sets `archived_at` and `updated_at` to now.
  An archived project is returned unchanged. Nothing the project holds
  changes, and no project event is recorded. From then on its merge queue
  stands still (`GoodFlows.MergeQueue.lock_archive/1`).
  """
  @spec archive_project(Account.t(), Project.t()) :: {:ok, Project.t()} | {:error, :not_found}
  def archive_project(%Account{} = account, %Project{} = project) do
    now = DateTime.utc_now()

    with {:ok, archived, _changed?} <-
           under_archive_lock(project, fn ->
             set_archived_at(account, project, now, now, dynamic([p], is_nil(p.archived_at)))
           end) do
      {:ok, archived}
    end
  end

  @doc """
  Unarchives an archived project: sets `archived_at` to `nil` and
  `updated_at` to now, and in the same transaction gives each merge queue
  turn that was open at the archive a new claim window starting now
  (`GoodFlows.MergeQueue.renew_turns/2`) and recomputes the verdicts of
  its `draft` and `open` change requests, which recomputes skipped while
  it was archived, inline or through a queued job above the inline limit
  (`GoodFlows.ChangeRequests.recompute_after_policy_write/1`). After the
  commit it advances its merge queues (`GoodFlows.MergeQueue.resume/1`);
  an advance that fails there is logged and left for the sweep. An active
  project is returned unchanged. When the job can't be queued nothing
  changes and the result is `{:error, {:enqueue_failed, reason}}`.
  """
  @spec unarchive_project(Account.t(), Project.t()) ::
          {:ok, Project.t()} | {:error, :not_found | {:enqueue_failed, term()}}
  def unarchive_project(%Account{} = account, %Project{} = project) do
    now = DateTime.utc_now()

    with {:ok, unarchived, changed?} <-
           under_archive_lock(project, fn -> unarchive_in_lock(account, project, now) end) do
      if changed?, do: resume_queues(unarchived)
      {:ok, unarchived}
    end
  end

  defp unarchive_in_lock(account, project, now) do
    GoodFlows.MergeQueue.renew_turns(project.id, now)

    with {:ok, unarchived, true} <-
           set_archived_at(account, project, nil, now, dynamic([p], not is_nil(p.archived_at))) do
      GoodFlows.ChangeRequests.recompute_after_policy_write(unarchived)
      {:ok, unarchived, true}
    end
  end

  defp resume_queues(%Project{id: id, slug: slug}) do
    GoodFlows.MergeQueue.resume(id)
  rescue
    error ->
      Logger.error(
        "Advancing the merge queues of project #{slug} (#{id}) after its unarchive failed; " <>
          "the sweep advances them. " <> Exception.format(:error, error, __STACKTRACE__)
      )
  end

  # Archive and unarchive serialize with every merge queue advance of the
  # project through its archive lock.
  defp under_archive_lock(%Project{id: id}, fun) do
    Repo.transaction(fn ->
      GoodFlows.MergeQueue.lock_archive(id)

      case fun.() do
        {:ok, project, changed?} -> {project, changed?}
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
    |> case do
      {:ok, {project, changed?}} -> {:ok, project, changed?}
      {:error, reason} -> {:error, reason}
    end
  end

  # One conditional UPDATE, so a repeat (or a concurrent archive) changes
  # nothing; when no row changed, the current row is returned as it is.
  defp set_archived_at(%Account{id: account_id}, %Project{id: id}, value, now, condition) do
    query =
      from p in Project,
        where: p.id == ^id and p.account_id == ^account_id,
        where: ^condition,
        select: p

    case Repo.update_all(query, set: [archived_at: value, updated_at: now]) do
      {1, [updated]} ->
        {:ok, updated, true}

      {0, _} ->
        case Repo.get_by(Project, id: id, account_id: account_id) do
          nil -> {:error, :not_found}
          current -> {:ok, current, false}
        end
    end
  end

  @doc "Whether the project with `project_id` exists and is archived."
  @spec archived_id?(Ecto.UUID.t()) :: boolean()
  def archived_id?(project_id) do
    Repo.exists?(from p in Project, where: p.id == ^project_id and not is_nil(p.archived_at))
  end

  @doc "Fetches the account's project with `slug`."
  @spec get_project(Account.t(), term()) :: {:ok, Project.t()} | {:error, :not_found}
  def get_project(%Account{id: account_id}, slug) when is_binary(slug) do
    case Repo.get_by(Project, account_id: account_id, slug: slug) do
      %Project{} = project -> {:ok, project}
      nil -> {:error, :not_found}
    end
  end

  def get_project(%Account{}, _slug), do: {:error, :not_found}

  @doc "Creates a project for the account."
  @spec create_project(Account.t(), map()) :: {:ok, Project.t()} | {:error, Ecto.Changeset.t()}
  def create_project(%Account{id: account_id}, attrs) do
    %Project{account_id: account_id}
    |> Project.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates the project's default branch, visibility, or public metadata.
  A project deleted since it was loaded is `{:error, :not_found}`.
  """
  @spec update_project(Account.t(), Project.t(), map()) ::
          {:ok, Project.t()} | {:error, Ecto.Changeset.t() | :not_found}
  def update_project(%Account{id: account_id}, %Project{account_id: account_id} = project, attrs) do
    case project |> Project.update_changeset(attrs) |> Repo.update(stale_error_field: :id) do
      {:ok, project} ->
        {:ok, project}

      {:error, %Ecto.Changeset{errors: errors} = changeset} ->
        if Keyword.has_key?(errors, :id), do: {:error, :not_found}, else: {:error, changeset}
    end
  end

  def update_project(%Account{}, %Project{}, _attrs), do: {:error, :not_found}

  @doc "Saves dashboard edits only if the project still matches the form's snapshot."
  @spec save_settings(Account.t(), Project.t(), map()) ::
          {:ok, Project.t()} | {:error, :not_found | {:stale, Project.t()} | Ecto.Changeset.t()}
  def save_settings(account, project, attrs) do
    Repo.transact(fn ->
      query =
        from p in Project,
          where: p.id == ^project.id and p.account_id == ^account.id,
          lock: "FOR UPDATE"

      case Repo.one(query) do
        nil -> {:error, :not_found}
        current when current.updated_at != project.updated_at -> {:error, {:stale, current}}
        current -> update_project(account, current, attrs)
      end
    end)
  end

  # The changeset errors a refused project delete can carry, in the order
  # they are reported.
  @delete_blockers [
    recipes: :has_recipes,
    test_reports: :has_test_reports,
    workflow_runs: :has_workflow_runs,
    change_requests: :has_change_requests,
    verify_runs: :has_verify_runs,
    stored_changes: :has_stored_changes,
    releases: :has_releases,
    deployments: :has_deployments
  ]

  @doc """
  Deletes a project that has no recipes, test reports, workflow runs,
  change requests, verify runs, stored changes, releases or deployments. Its cache entries, cache keys, review
  policy versions and feature index versions never block the delete: the
  database deletes them with the project and queues cache objects for
  deletion.
  Returns `{:error, :has_recipes}` while any recipe belongs to it,
  `{:error, :has_test_reports}` while any test report does,
  `{:error, :has_workflow_runs}` while any workflow run does,
  `{:error, :has_change_requests}` while any change request in any state
  does, `{:error, :has_verify_runs}` while any verify run in any status
  does, `{:error, :has_stored_changes}` while any stored change does,
  `{:error, :has_releases}` while any release in any status does, and
  `{:error, :has_deployments}` while any deployment does, including rows committed concurrently (the foreign key violation
  maps through `no_assoc_constraint/3`). They are reported in that order.
  The project and its rows are kept.
  """
  @spec delete_project(Account.t(), Project.t()) ::
          :ok
          | {:error,
             :not_found
             | :has_recipes
             | :has_test_reports
             | :has_workflow_runs
             | :has_change_requests
             | :has_verify_runs
             | :has_stored_changes
             | :has_releases
             | :has_deployments}
  def delete_project(%Account{id: account_id}, %Project{account_id: account_id} = project) do
    Repo.transact(fn ->
      # Ends each service grant the project was the last project of.
      GoodFlows.ServiceAccounts.project_deleted(project)

      case project |> Project.delete_changeset() |> Repo.delete(stale_error_field: :id) do
        {:ok, _project} -> {:ok, :deleted}
        {:error, %Ecto.Changeset{errors: errors}} -> {:error, delete_blocker(errors)}
      end
    end)
    |> case do
      {:ok, :deleted} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  def delete_project(%Account{}, %Project{}), do: {:error, :not_found}

  defp delete_blocker(errors) do
    Enum.find_value(@delete_blockers, :not_found, fn {field, reason} ->
      Keyword.has_key?(errors, field) && reason
    end)
  end
end
