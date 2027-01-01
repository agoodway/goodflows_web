defmodule GoodFlows.ServiceAccounts.Access do
  @moduledoc """
  What a service identity's OAuth grant lets it do, checked on every use.

  Consent: `consent_options/3` lists what an owner or admin may approve for
  a client request, and `issue_grant/6` checks the choice again and records
  the grant. Tokens: `token_access/3` answers for an access token on every
  MCP request, `live_scopes/1` is the summary a token response reports, and
  `authorize_project/3` decides each call on one project from that
  project's own entry, assignment and role. The OAuth `scope` of a service
  token is only a summary: authority is never combined across projects.
  """
  import Ecto.Query

  alias GoodFlows.Accounts.{Account, User}
  alias GoodFlows.Oauth
  alias GoodFlows.Oauth.TokenResource
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.ServiceAccounts
  alias GoodFlows.ServiceAccounts.{Assignment, Grant, GrantProject, ServiceAccount}

  @typedoc "The grant an MCP request acts under."
  @type t :: %{grant_id: Ecto.UUID.t(), service_account_id: Ecto.UUID.t(), scopes: [String.t()]}

  # Scopes a project checkbox starts ticked with; decisions and webhooks start off.
  @preselected ["mcp:read", "mcp:write"]

  ## Consent

  @doc """
  The service identities `approver` may connect for a request asking for
  `requested`, each with its active assigned projects and the scopes each
  offers: those its role permits that the request asked for and the server
  supports. Empty unless service access is enabled and `approver` is a
  person who is an owner or admin.
  """
  @spec consent_options(User.t(), Account.t(), [String.t()]) :: [map()]
  def consent_options(%User{} = approver, %Account{} = account, requested) do
    if ServiceAccounts.enabled?() and ServiceAccounts.manager?(approver, account) do
      Repo.all(
        from s in ServiceAccount,
          where: s.account_id == ^account.id and s.status == :active,
          order_by: fragment("lower(?)", s.name),
          preload: [
            assignments:
              ^from(a in Assignment,
                join: p in assoc(a, :project),
                where: is_nil(p.archived_at),
                order_by: p.slug,
                preload: :project
              )
          ]
      )
      |> Enum.map(&%{service: &1, projects: offered_projects(&1, requested)})
      |> Enum.reject(&(&1.projects == []))
    else
      []
    end
  end

  defp offered_projects(service, requested) do
    for assignment <- service.assignments,
        offered = offered_scopes(assignment.role, requested),
        offered != [] do
      %{
        project: assignment.project,
        role: assignment.role,
        offered: offered,
        preselected: Enum.filter(offered, &(&1 in @preselected))
      }
    end
  end

  @doc "The scopes a role offers for a request asking for `requested`."
  @spec offered_scopes(Assignment.role(), [String.t()]) :: [String.t()]
  def offered_scopes(role, requested) do
    Enum.filter(Assignment.role_scopes(role), &(&1 in requested and &1 in Oauth.scopes()))
  end

  @doc """
  Records the grant `approver` chose on the consent screen: `service_id`
  acting on each project of `selection` (`%{project_id => scopes}`) through
  `client_id` at `resource`, for a request asking for `requested`. Every
  part is checked again first, and nothing is recorded when any fails.
  Returns the grant, the service user and the union of its scopes.
  """
  @spec issue_grant(User.t(), Account.t(), map(), String.t(), [String.t()], map()) ::
          {:ok, Grant.t(), User.t(), [String.t()]} | {:error, atom()}
  def issue_grant(%User{} = approver, %Account{} = account, client, resource, requested, %{
        "service" => service_id,
        "projects" => selection
      })
      when is_map(selection) and map_size(selection) > 0 do
    Repo.transaction(fn ->
      with true <- ServiceAccounts.enabled?() || :disabled,
           true <- ServiceAccounts.manager?(approver, account) || :forbidden,
           {:ok, service} <- lock_active_service(account, service_id),
           {:ok, entries} <- check_selection(service, requested, selection) do
        insert_grant!(approver, service, client, resource, entries)
      else
        reason -> Repo.rollback(reason)
      end
    end)
    |> case do
      {:ok, {grant, user, scopes}} -> {:ok, grant, user, scopes}
      {:error, reason} when is_atom(reason) -> {:error, reason}
      {:error, _other} -> {:error, :invalid_selection}
    end
  end

  def issue_grant(_approver, _account, _client, _resource, _requested, _selection),
    do: {:error, :invalid_selection}

  defp insert_grant!(approver, service, client, resource, entries) do
    grant =
      Repo.insert!(%Grant{
        service_account_id: service.id,
        client_id: client.id,
        client_name: client.name,
        resource: resource,
        approved_by_user_id: approver.id,
        approved_by_email: approver.email
      })

    for {project, scopes} <- entries do
      Repo.insert!(%GrantProject{
        grant_id: grant.id,
        project_id: project.id,
        scopes: scopes,
        original_scopes: scopes
      })
    end

    summary =
      Enum.map_join(entries, ", ", fn {project, scopes} ->
        "#{project.slug} (#{Enum.join(scopes, " ")})"
      end)

    ServiceAccounts.log!(
      service,
      approver,
      "connected",
      "#{client.name || "MCP client"} connected for #{summary}"
    )

    {grant, Repo.get!(User, service.user_id), union(Enum.flat_map(entries, &elem(&1, 1)))}
  end

  defp lock_active_service(account, service_id) do
    with {:ok, uuid} <- Ecto.UUID.cast(service_id),
         %ServiceAccount{status: :active} = service <-
           Repo.one(
             from s in ServiceAccount,
               where: s.id == ^uuid and s.account_id == ^account.id,
               lock: "FOR SHARE"
           ) do
      {:ok, service}
    else
      _other -> :service_unavailable
    end
  end

  defp check_selection(service, requested, selection) do
    assignments =
      Repo.all(
        from a in Assignment,
          join: p in assoc(a, :project),
          where: a.service_account_id == ^service.id and is_nil(p.archived_at),
          preload: [project: p],
          lock: fragment("FOR SHARE OF ?", a)
      )
      |> Map.new(&{&1.project_id, &1})

    Enum.reduce_while(selection, {:ok, []}, fn {project_id, scopes}, {:ok, acc} ->
      with %Assignment{} = assignment <- Map.get(assignments, project_id),
           true <- is_list(scopes) and scopes != [],
           offered = offered_scopes(assignment.role, requested),
           true <- Enum.all?(scopes, &(&1 in offered)) do
        {:cont, {:ok, [{assignment.project, Enum.filter(offered, &(&1 in scopes))} | acc]}}
      else
        _stale -> {:halt, :stale_selection}
      end
    end)
    |> case do
      {:ok, entries} -> {:ok, Enum.sort_by(entries, &elem(&1, 0).slug)}
      reason -> reason
    end
  end

  ## Tokens

  @doc """
  The grant behind an access token of a service user on `account`, with the
  union of its live scopes, or `:error` when the grant, the identity or
  service access is not live. `:person` for a person's token.
  """
  @spec token_access(String.t(), User.t(), Account.t()) :: {:ok, t()} | :person | :error
  def token_access(value, %User{} = user, %Account{} = account) do
    if ServiceAccounts.service_user?(user) do
      with true <- ServiceAccounts.enabled?(),
           %TokenResource{service_grant_id: grant_id} when is_binary(grant_id) <-
             TokenResource.get_by_value(value),
           %Grant{} = grant <- live_grant(grant_id),
           true <- grant.service_account.user_id == user.id,
           true <- grant.service_account.account_id == account.id do
        {:ok,
         %{
           grant_id: grant.id,
           service_account_id: grant.service_account_id,
           scopes: live_scopes(grant.id)
         }}
      else
        _ended -> :error
      end
    else
      :person
    end
  end

  @doc """
  The union of the scopes of the grant's live entries: only a summary for
  the OAuth `scope`, never authority. Empty when the grant is not live.
  """
  @spec live_scopes(Ecto.UUID.t()) :: [String.t()]
  def live_scopes(grant_id) do
    grant_id
    |> live_entries()
    |> Enum.flat_map(fn {entry, assignment} -> entry_scopes(entry, assignment) end)
    |> union()
  end

  @doc """
  For a token exchange or refresh of `grant_id`: locks the grant, so a
  revocation or removal cannot race it, and returns its live scopes,
  `:unavailable` while service access is off and the grant is still
  active, or `:error` when the grant has ended or has no live project left.
  """
  @spec lock_for_refresh(Ecto.UUID.t()) :: {:ok, [String.t()]} | :unavailable | :error
  def lock_for_refresh(grant_id) do
    with {:enabled, true} <- {:enabled, ServiceAccounts.enabled?()},
         %Grant{} <-
           Repo.one(
             from g in Grant, where: g.id == ^grant_id and g.status == :active, lock: "FOR UPDATE"
           ),
         %Grant{} <- live_grant(grant_id),
         [_ | _] = scopes <- live_scopes(grant_id) do
      {:ok, scopes}
    else
      {:enabled, false} -> if live_grant(grant_id), do: :unavailable, else: :error
      _ended -> :error
    end
  end

  @doc "The grant's live projects the grant may read, by slug."
  @spec readable_projects(t()) :: [Project.t()]
  def readable_projects(%{grant_id: grant_id}) do
    grant_id
    |> live_entries()
    |> Enum.filter(fn {entry, assignment} -> "mcp:read" in entry_scopes(entry, assignment) end)
    |> Enum.map(fn {entry, _assignment} -> entry.project end)
    |> Enum.reject(&Project.archived?/1)
    |> Enum.sort_by(& &1.slug)
  end

  @doc """
  Whether the grant may use `scope` on `project` now: its entry for that
  project is live, the assignment still permits the scope and the project
  is not archived. `:hidden` when the grant has no live entry there, so
  the caller answers as for an unknown project.
  """
  @spec authorize_project(
          %{required(:grant_id) => Ecto.UUID.t(), optional(atom()) => term()},
          Project.t(),
          String.t() | nil
        ) :: :ok | :hidden | {:error, :scope}
  def authorize_project(%{grant_id: grant_id}, %Project{} = project, scope) do
    case Enum.find(live_entries(grant_id), fn {entry, _a} -> entry.project_id == project.id end) do
      nil ->
        :hidden

      {entry, assignment} ->
        cond do
          Project.archived?(entry.project) -> :hidden
          scope != nil and scope in entry_scopes(entry, assignment) -> :ok
          true -> {:error, :scope}
        end
    end
  end

  @doc """
  Whether the grant's live entry for `project_id` permits `scope`, whether
  or not the project is archived: what the grant may do there once the
  project is unarchived.
  """
  @spec permits?(Ecto.UUID.t(), Ecto.UUID.t(), String.t()) :: boolean()
  def permits?(grant_id, project_id, scope) do
    Enum.any?(live_entries(grant_id), fn {entry, assignment} ->
      entry.project_id == project_id and scope in entry_scopes(entry, assignment)
    end)
  end

  defp entry_scopes(entry, assignment) do
    Enum.filter(entry.scopes, &(&1 in Assignment.role_scopes(assignment.role)))
  end

  # The grant when it and its identity are active.
  defp live_grant(grant_id) do
    Repo.one(
      from g in Grant,
        join: s in assoc(g, :service_account),
        where: g.id == ^grant_id and g.status == :active and s.status == :active,
        preload: [service_account: s]
    )
  end

  # The grant's active entries whose project is still assigned, each with
  # that assignment, when the grant and its identity are active.
  defp live_entries(grant_id) do
    Repo.all(
      from e in GrantProject,
        join: g in assoc(e, :grant),
        join: s in assoc(g, :service_account),
        join: a in Assignment,
        on: a.service_account_id == s.id and a.project_id == e.project_id,
        join: p in assoc(e, :project),
        where: e.grant_id == ^grant_id and e.status == :active,
        where: g.status == :active and s.status == :active,
        preload: [project: p],
        select: {e, a}
    )
  end

  defp union(scopes), do: Enum.filter(Oauth.scopes(), &(&1 in scopes))
end
