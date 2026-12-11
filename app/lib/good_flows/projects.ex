defmodule GoodFlows.Projects do
  @moduledoc """
  Account-owned projects addressed by slug. Every function takes the owning
  account; another account's project is reported as `:not_found`.
  """
  import Ecto.Query

  alias GoodFlows.Accounts.Account
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo

  @doc "Lists the account's projects ordered by slug."
  @spec list_projects(Account.t()) :: [Project.t()]
  def list_projects(%Account{id: account_id}) do
    Project
    |> where(account_id: ^account_id)
    |> order_by([p], asc: p.slug)
    |> Repo.all()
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
    case project |> Project.delete_changeset() |> Repo.delete(stale_error_field: :id) do
      {:ok, _project} ->
        :ok

      {:error, %Ecto.Changeset{errors: errors}} ->
        {:error, delete_blocker(errors)}
    end
  end

  def delete_project(%Account{}, %Project{}), do: {:error, :not_found}

  defp delete_blocker(errors) do
    Enum.find_value(@delete_blockers, :not_found, fn {field, reason} ->
      Keyword.has_key?(errors, field) && reason
    end)
  end
end
