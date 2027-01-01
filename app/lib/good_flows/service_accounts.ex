defmodule GoodFlows.ServiceAccounts do
  @moduledoc """
  Service identities of an account (the `service-accounts` capability).

  A service identity is a user with no email, password or login and one
  plain membership that is never promoted. Only signed-in owners and admins
  manage it. It starts with nothing: an assignment per project sets the
  most it may do there (`GoodFlows.ServiceAccounts.Assignment`), and only an
  OAuth grant an owner or admin approves lets it act
  (`GoodFlows.ServiceAccounts.Access`).

  An assignment change is reviewed before it is saved: `review/4` shows the
  old and new access, the orchestrator it displaces, the policy version it
  writes and the connections it affects, with a stamp of all of that.
  `apply_review/6` saves it only while the stamp still holds, in one
  transaction: the assignment, the review policy version and the removal
  of the project from every grant whose role changed.

  A role change, the loss of an assignment or a deleted project removes the
  project from every affected grant, with the grant's webhook
  subscriptions there (`GoodFlows.ServiceWebhooks`); a grant whose last
  project goes ends, and its tokens and subscriptions go with it.
  """
  import Ecto.Query

  alias GoodFlows.AccountContext
  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.{Account, AccountUser, User}
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.ReviewPolicies
  alias GoodFlows.ReviewPolicies.{Document, Orchestrator}
  alias GoodFlows.ServiceAccounts.{Activity, Assignment, Grant, GrantProject, ServiceAccount}
  alias GoodFlows.ServiceWebhooks

  @typedoc "What saving an assignment change would do, as `review/4` shows it."
  @type review :: %{
          project: Project.t(),
          service: ServiceAccount.t(),
          old_role: Assignment.role() | nil,
          new_role: Assignment.role() | nil,
          displaced: %{label: String.t(), service: ServiceAccount.t() | nil} | nil,
          policy_version: {non_neg_integer(), non_neg_integer()} | nil,
          affected_connections: non_neg_integer(),
          ending_connections: non_neg_integer(),
          hooks_stopping: non_neg_integer(),
          stamp: String.t()
        }

  @doc """
  Whether service identities may connect. An operator turns this on once
  every serving node runs a release that checks service grants, so no node
  serves a service token without the per-project checks.
  """
  @spec enabled?() :: boolean()
  def enabled?,
    do:
      Keyword.get(Application.get_env(:good_flows, :service_accounts, []), :enabled, false) ==
        true

  @doc "Whether `user` is a service identity."
  @spec service_user?(User.t() | nil) :: boolean()
  def service_user?(%User{service: true}), do: true
  def service_user?(_user), do: false

  @doc "Whether `user` may manage the account's service identities: a person who is an owner or admin."
  @spec manager?(User.t() | nil, Account.t()) :: boolean()
  def manager?(%User{service: false} = user, %Account{} = account),
    do: AccountContext.admin?(user, account)

  def manager?(_user, _account), do: false

  ## Reads

  @doc "The account's service identities by name, with assignments and grants loaded."
  @spec list(Account.t()) :: [ServiceAccount.t()]
  def list(%Account{id: account_id}) do
    Repo.all(
      from s in ServiceAccount,
        where: s.account_id == ^account_id,
        order_by: [asc: fragment("lower(?)", s.name)],
        preload: ^preloads()
    )
  end

  @doc "One of the account's service identities, or nil."
  @spec get(Account.t(), term()) :: ServiceAccount.t() | nil
  def get(%Account{id: account_id}, id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} ->
        Repo.one(
          from s in ServiceAccount,
            where: s.account_id == ^account_id and s.id == ^uuid,
            preload: ^preloads()
        )

      :error ->
        nil
    end
  end

  defp preloads do
    [
      assignments: from(a in Assignment, order_by: a.inserted_at, preload: :project),
      grants:
        from(g in Grant,
          order_by: [desc: g.inserted_at],
          preload: [
            projects: ^from(e in GrantProject, order_by: e.inserted_at, preload: :project)
          ]
        )
    ]
  end

  @doc "The identity's activity, newest first."
  @spec activity(ServiceAccount.t(), pos_integer()) :: [Activity.t()]
  def activity(%ServiceAccount{id: id}, limit \\ 50) do
    Repo.all(
      from a in Activity,
        where: a.service_account_id == ^id,
        order_by: [desc: a.inserted_at, desc: a.id],
        limit: ^limit
    )
  end

  @doc "The identity's name for a page that names who did something."
  @spec label(ServiceAccount.t()) :: String.t()
  def label(%ServiceAccount{name: name}), do: name

  ## Creating and retiring

  @doc "A changeset for the creation form."
  @spec change(map()) :: Ecto.Changeset.t()
  def change(attrs \\ %{}), do: ServiceAccount.create_changeset(%ServiceAccount{}, attrs)

  @doc """
  Creates a service identity named by `attrs` (`"name"`, optional
  `"purpose"`): a service user, its plain membership and the identity, with
  no assignments and no grants. Only a person who is an owner or admin may.
  """
  @spec create(User.t(), Account.t(), map()) ::
          {:ok, ServiceAccount.t()} | {:error, :forbidden | Ecto.Changeset.t()}
  def create(%User{} = actor, %Account{} = account, attrs) do
    changeset =
      %ServiceAccount{account_id: account.id, created_by_user_id: actor.id}
      |> ServiceAccount.create_changeset(attrs)
      |> Map.put(:action, :insert)

    cond do
      not manager?(actor, account) -> {:error, :forbidden}
      not changeset.valid? -> {:error, changeset}
      true -> Repo.transact(fn -> insert_service(actor, account, changeset) end)
    end
  end

  defp insert_service(actor, account, changeset) do
    user = Repo.insert!(%User{service: true})

    with {:ok, _membership} <- Accounts.create_account_user(account, user, %{role: :member}),
         {:ok, service} <- Repo.insert(%{changeset | data: %{changeset.data | user_id: user.id}}) do
      log!(service, actor, "created", service.purpose)
      {:ok, Repo.preload(service, preloads())}
    end
  end

  @doc """
  Suspends an active identity: every grant ends, assignments stay. Resuming
  does not bring a grant back.
  """
  @spec suspend(User.t(), Account.t(), ServiceAccount.t()) ::
          {:ok, ServiceAccount.t()} | {:error, atom()}
  def suspend(actor, account, service),
    do: set_status(actor, account, service, :active, :suspended)

  @doc "Resumes a suspended identity. Its assignments allow fresh consent; no old grant works."
  @spec resume(User.t(), Account.t(), ServiceAccount.t()) ::
          {:ok, ServiceAccount.t()} | {:error, atom()}
  def resume(actor, account, service),
    do: set_status(actor, account, service, :suspended, :active)

  @doc """
  Revokes an identity for good: every grant ends, every assignment goes,
  and each review policy naming it as orchestrator gets a version without
  it. Its membership stays, so what it did keeps its author.
  """
  @spec revoke(User.t(), Account.t(), ServiceAccount.t()) ::
          {:ok, ServiceAccount.t()} | {:error, term()}
  def revoke(%User{} = actor, %Account{} = account, %ServiceAccount{} = service) do
    managed(actor, account, fn admin ->
      service = lock_service!(account, service.id)
      if service.status == :revoked, do: Repo.rollback(:revoked)

      end_grants!(service, "identity revoked")

      for assignment <-
            Repo.all(from a in Assignment, where: a.service_account_id == ^service.id) do
        project = Repo.get!(Project, assignment.project_id)
        clear_orchestrator!(project, service, admin, "#{service.name} was revoked")
        # The policy write above may have removed the assignment already.
        Repo.delete_all(from a in Assignment, where: a.id == ^assignment.id)
      end

      service =
        service
        |> Ecto.Changeset.change(status: :revoked, revoked_at: DateTime.utc_now(:second))
        |> Repo.update!()

      log!(service, actor, "revoked", nil)
      service
    end)
  end

  defp set_status(actor, account, service, from, to) do
    managed(actor, account, fn _admin ->
      service = lock_service!(account, service.id)
      if service.status != from, do: Repo.rollback(:invalid_status)
      if to == :suspended, do: end_grants!(service, "identity suspended")
      service = service |> Ecto.Changeset.change(status: to) |> Repo.update!()
      log!(service, actor, Atom.to_string(to), nil)
      service
    end)
  end

  ## Assignments

  @doc "The account's active projects `service` has no assignment on, for the assign form."
  @spec assignable_projects(Account.t(), ServiceAccount.t()) :: [Project.t()]
  def assignable_projects(%Account{id: account_id}, %ServiceAccount{id: id}) do
    Repo.all(
      from p in Project,
        where: p.account_id == ^account_id and is_nil(p.archived_at),
        where:
          p.id not in subquery(
            from a in Assignment, where: a.service_account_id == ^id, select: a.project_id
          ),
        order_by: p.slug
    )
  end

  @doc """
  What setting `service`'s role on `project` to `new_role` would do (nil
  removes the assignment). See `t:review/0`.
  """
  @spec review(Account.t(), ServiceAccount.t(), term(), Assignment.role() | nil) ::
          {:ok, review()} | {:error, :not_found}
  def review(%Account{} = account, %ServiceAccount{} = service, project_id, new_role)
      when new_role in [nil, :reader, :orchestrator] do
    with %ServiceAccount{} = service <- get(account, service.id),
         %Project{} = project <- account_project(account, project_id) do
      {:ok, build_review(service, project, new_role)}
    else
      _missing -> {:error, :not_found}
    end
  end

  @doc """
  Saves the change `review/4` showed, as `actor`, when `stamp` is still its
  stamp. A change that displaces an orchestrator needs `confirm_replace:
  true`. Returns `{:error, {:stale, review}}` with the current review when
  anything it showed changed, and saves nothing then.
  """
  @spec apply_review(
          User.t(),
          Account.t(),
          ServiceAccount.t(),
          term(),
          Assignment.role() | nil,
          String.t(),
          keyword()
        ) ::
          {:ok, review()} | {:error, term()}
  def apply_review(actor, account, service, project_id, new_role, stamp, opts \\ [])
      when new_role in [nil, :reader, :orchestrator] do
    managed(actor, account, fn admin ->
      project = lock_project!(account, project_id)
      service = lock_service!(account, service.id)
      if service.status != :active, do: Repo.rollback(:not_active)

      service
      |> Repo.preload(preloads(), force: true)
      |> build_review(project, new_role)
      |> save_checked!(stamp, Keyword.get(opts, :confirm_replace, false), actor, admin)
    end)
  end

  # Saves the review only while it is the one the person saw. An unchanged
  # role or an exact retry saves nothing and invalidates no grant.
  defp save_checked!(review, stamp, confirmed?, actor, admin) do
    cond do
      review.stamp != stamp -> Repo.rollback({:stale, review})
      review.displaced != nil and not confirmed? -> Repo.rollback(:confirmation_required)
      review.old_role == review.new_role -> review
      true -> save_review!(review, actor, admin)
    end
  end

  # Naming the service orchestrator is a policy write, which assigns it and
  # releases the one it displaces (`policy_orchestrator_changed!/4`). Any
  # other change sets the assignment first, so a policy write that then
  # drops the service finds no orchestrator assignment left to remove.
  defp save_review!(review, actor, admin) do
    %{project: project, service: service, old_role: old_role, new_role: new_role} = review

    if new_role != :orchestrator or review.policy_version == nil do
      if old_role, do: remove_project_entries!(service, project, "role changed")
      put_assignment!(service, project, old_role, new_role)

      log!(
        service,
        actor,
        "access",
        "#{project.slug}: #{role_label(old_role)} → #{role_label(new_role)}"
      )
    end

    if review.policy_version, do: write_orchestrator!(review, admin)
    review
  end

  @doc """
  Changes the service assignments on `project` after a review policy write
  by `writer` moves `orchestrator.user_id` from `old_user_id` to
  `new_user_id`, inside that write's transaction. Every policy writer
  calls it through `GoodFlows.ReviewPolicies.write/3`.

  A newly named service identity becomes the project's orchestrator: it
  must be active, and when it was a reader the project leaves its grants.
  An outgoing service identity loses its orchestrator assignment and the
  project leaves its grants; a reader assignment set before the write (a
  demotion) stays. People keep their memberships either way. Returns
  `{:error, message}` for a suspended or revoked identity and changes
  nothing then.
  """
  @spec policy_orchestrator_changed!(
          Project.t(),
          AccountUser.t(),
          Ecto.UUID.t() | nil,
          Ecto.UUID.t() | nil
        ) :: :ok | {:error, String.t()}
  def policy_orchestrator_changed!(%Project{} = project, %AccountUser{} = writer, old, new) do
    actor = Repo.preload(writer, :user).user

    with :ok <- take_orchestrator!(project, actor, lock_service_user(project, new)) do
      release_orchestrator!(project, actor, lock_service_user(project, old), new)
    end
  end

  defp take_orchestrator!(_project, _actor, nil), do: :ok

  defp take_orchestrator!(_project, _actor, %ServiceAccount{status: :suspended} = service),
    do:
      {:error,
       "is the suspended service account #{service.name}; resume it first or name another member"}

  defp take_orchestrator!(_project, _actor, %ServiceAccount{status: :revoked} = service),
    do: {:error, "is the revoked service account #{service.name}; name another member"}

  defp take_orchestrator!(project, actor, %ServiceAccount{} = service) do
    if enabled?() do
      put_orchestrator_assignment!(project, actor, service)
    else
      {:error,
       "is the service account #{service.name}, and service access is off on this server; " <>
         "ask an operator to turn it on, or name another member"}
    end
  end

  defp put_orchestrator_assignment!(project, actor, service) do
    old_role =
      Repo.one(
        from a in Assignment,
          where: a.service_account_id == ^service.id and a.project_id == ^project.id,
          select: a.role
      )

    if old_role != :orchestrator do
      if old_role, do: remove_project_entries!(service, project, "role changed")
      put_assignment!(service, project, old_role, :orchestrator)

      log!(
        service,
        actor,
        "access",
        "#{project.slug}: #{role_label(old_role)} → Orchestrator, named in the review policy"
      )
    end

    :ok
  end

  defp release_orchestrator!(_project, _actor, nil, _new), do: :ok

  defp release_orchestrator!(project, actor, %ServiceAccount{} = service, new) do
    {removed, _} =
      Repo.delete_all(
        from a in Assignment,
          where:
            a.service_account_id == ^service.id and a.project_id == ^project.id and
              a.role == :orchestrator
      )

    if removed > 0 do
      reason = if new, do: "replaced as orchestrator", else: "no longer orchestrator"
      remove_project_entries!(service, project, reason)
      log!(service, actor, "replaced", "#{project.slug}: #{reason} in the review policy")
    end

    :ok
  end

  # The account's service identity whose user is `user_id`, locked, or nil
  # for a person or no one.
  defp lock_service_user(_project, nil), do: nil

  defp lock_service_user(%Project{account_id: account_id}, user_id) do
    Repo.one(
      from s in ServiceAccount,
        where: s.user_id == ^user_id and s.account_id == ^account_id,
        lock: "FOR NO KEY UPDATE"
    )
  end

  defp write_orchestrator!(%{new_role: :orchestrator, service: service, project: project}, admin),
    do:
      put_orchestrator!(
        project,
        admin,
        service.user_id,
        "#{service.name} assigned as orchestrator"
      )

  defp write_orchestrator!(%{service: service, project: project}, admin),
    do: put_orchestrator!(project, admin, nil, "#{service.name} no longer orchestrator")

  defp put_assignment!(service, project, old_role, new_role) do
    case {old_role, new_role} do
      {_old, nil} ->
        Repo.delete_all(
          from a in Assignment,
            where: a.service_account_id == ^service.id and a.project_id == ^project.id
        )

      {nil, role} ->
        Repo.insert!(%Assignment{
          service_account_id: service.id,
          project_id: project.id,
          role: role
        })

      {_old, role} ->
        Repo.update_all(
          from(a in Assignment,
            where: a.service_account_id == ^service.id and a.project_id == ^project.id
          ),
          set: [role: role, updated_at: DateTime.utc_now()]
        )
    end
  end

  @doc "The role as the dashboard names it."
  @spec role_label(Assignment.role() | nil) :: String.t()
  def role_label(nil), do: "No access"
  def role_label(:reader), do: "Read only"
  def role_label(:orchestrator), do: "Orchestrator"

  defp build_review(service, project, new_role) do
    assignment = Enum.find(service.assignments, &(&1.project_id == project.id))
    old_role = assignment && assignment.role
    policy = ReviewPolicies.current(project.id)
    named = Orchestrator.user_id(Document.effective(policy.document)["orchestrator"] || %{})
    displaced = displaced(project, service, new_role, named)
    affected = affected_grants(service, project, old_role, new_role, displaced)

    review = %{
      project: project,
      service: service,
      old_role: old_role,
      new_role: new_role,
      displaced: displaced,
      policy_version:
        if(named != named_after(service, new_role, named),
          do: {policy.version, policy.version + 1}
        ),
      affected_connections: length(affected),
      ending_connections: Enum.count(affected, &only_project?(&1, project)),
      hooks_stopping: hooks_stopping(affected, project)
    }

    facts = {
      assignment && {assignment.role, assignment.updated_at},
      policy.version,
      named,
      displaced && displaced.label,
      Enum.map(affected, &{&1.id, Enum.map(&1.projects, fn e -> {e.project_id, e.scopes} end)}),
      review.hooks_stopping,
      new_role
    }

    Map.put(review, :stamp, stamp(facts))
  end

  # Who the policy names as orchestrator once the change is saved.
  defp named_after(service, :orchestrator, _named), do: service.user_id
  defp named_after(%{user_id: named}, _role, named), do: nil
  defp named_after(_service, _role, named), do: named

  # The service's grants lose the project when its role changes; a
  # displaced service's grants lose it too.
  defp affected_grants(service, project, old_role, new_role, displaced) do
    own = if old_role != nil and old_role != new_role, do: [service.id], else: []
    other = if displaced && displaced.service, do: [displaced.service.id], else: []

    (own ++ other)
    |> Enum.flat_map(&active_grants_on(&1, project.id))
    |> Enum.uniq_by(& &1.id)
  end

  defp only_project?(grant, project),
    do: Enum.all?(grant.projects, &(&1.project_id == project.id))

  defp stamp(facts),
    do:
      :sha256 |> :crypto.hash(:erlang.term_to_binary(facts)) |> Base.url_encode64(padding: false)

  # The service subscriptions on the project that a change stops: those of
  # every grant that loses the project.
  defp hooks_stopping(grants, project),
    do: ServiceWebhooks.count_live(Enum.map(grants, & &1.id), project.id)

  defp displaced(project, service, :orchestrator, named) when named not in [nil, service.user_id],
    do: displaced(project, named)

  defp displaced(_project, _service, _role, _named), do: nil

  defp displaced(project, user_id) do
    service =
      Repo.one(
        from s in ServiceAccount,
          where: s.user_id == ^user_id and s.account_id == ^project.account_id
      )

    label =
      case service do
        %ServiceAccount{name: name} -> name
        nil -> (Accounts.get_user(user_id) || %{email: "A former member"}).email
      end

    %{label: label, service: service}
  end

  # The service's active grants with an active entry on the project, each
  # with its active entries.
  defp active_grants_on(service_id, project_id) do
    Repo.all(
      from g in Grant,
        where: g.service_account_id == ^service_id and g.status == :active,
        where:
          g.id in subquery(
            from e in GrantProject,
              where: e.project_id == ^project_id and e.status == :active,
              select: e.grant_id
          ),
        preload: [projects: ^from(e in GrantProject, where: e.status == :active)]
    )
  end

  ## Grants

  @doc """
  Removes `project` from one grant of the account. The grant's other
  projects keep working; removing its last project ends it.
  """
  @spec remove_grant_project(User.t(), Account.t(), term(), term()) :: :ok | {:error, term()}
  def remove_grant_project(actor, account, grant_id, project_id) do
    managed(actor, account, fn _admin ->
      grant = lock_grant!(account, grant_id)
      if grant.status != :active, do: Repo.rollback(:not_found)

      entry =
        Repo.get_by(GrantProject, grant_id: grant.id, project_id: project_id, status: :active)

      if entry == nil, do: Repo.rollback(:not_found)

      remove_entries!(
        from(e in GrantProject, where: e.id == ^entry.id),
        "removed by #{actor.email}"
      )

      project = Repo.get!(Project, entry.project_id)
      service = Repo.get!(ServiceAccount, grant.service_account_id)

      log!(
        service,
        actor,
        "connection",
        "#{project.slug} removed from connection #{short_id(grant)}"
      )

      :ok
    end)
  end

  @doc "Ends one grant of the account: every project, token and refresh token."
  @spec revoke_grant(User.t(), Account.t(), term()) :: :ok | {:error, term()}
  def revoke_grant(actor, account, grant_id) do
    managed(actor, account, fn _admin ->
      grant = lock_grant!(account, grant_id)
      if grant.status != :active, do: Repo.rollback(:not_found)
      end_grant!(grant, "revoked by #{actor.email}")
      service = Repo.get!(ServiceAccount, grant.service_account_id)
      log!(service, actor, "connection", "connection #{short_id(grant)} revoked")
      :ok
    end)
  end

  @doc """
  Ends every active grant of every account, with its tokens, entries and
  subscriptions, for an operator about to roll back past the release that
  checks service grants. Returns how many it ended. Safe to run again.
  """
  @spec end_all_grants(String.t()) :: non_neg_integer()
  def end_all_grants(reason) do
    {:ok, count} =
      Repo.transaction(fn ->
        grants =
          Repo.all(
            from g in Grant,
              where: g.status == :active,
              order_by: g.id,
              lock: "FOR UPDATE",
              preload: :service_account
          )

        for grant <- grants do
          end_grant!(grant, reason)

          log!(
            grant.service_account,
            "operator",
            "connection",
            "connection #{short_id(grant)} ended: #{reason}"
          )
        end

        length(grants)
      end)

    count
  end

  @doc "A short, stable name for a grant on the page."
  @spec short_id(Grant.t()) :: String.t()
  def short_id(%Grant{id: id}), do: "#" <> String.slice(id, 0, 8)

  @doc """
  Removes a project that is being deleted from every grant, ending the
  grants it was the last project of. Runs inside the delete's transaction.
  """
  @spec project_deleted(Project.t()) :: :ok
  def project_deleted(%Project{id: project_id}) do
    remove_entries!(
      from(e in GrantProject, where: e.project_id == ^project_id and e.status == :active),
      "project deleted"
    )

    :ok
  end

  # Removes the service's active entries on the project, across its grants.
  defp remove_project_entries!(%ServiceAccount{id: service_id}, %Project{id: project_id}, reason) do
    grants = from g in Grant, where: g.service_account_id == ^service_id, select: g.id

    remove_entries!(
      from(e in GrantProject,
        where:
          e.project_id == ^project_id and e.status == :active and e.grant_id in subquery(grants)
      ),
      reason
    )
  end

  # Marks the entries removed and ends each grant left without an active one.
  # Lock order: the grants, by id, before any of their webhook rows, as the
  # webhook tools take them.
  defp remove_entries!(query, reason) do
    now = DateTime.utc_now()
    lock_grants!(select(query, [e], e.grant_id))

    {_count, entries} =
      Repo.update_all(select(query, [e], {e.grant_id, e.project_id}),
        set: [status: :removed, removed_at: now, removed_reason: reason, updated_at: now]
      )

    ServiceWebhooks.release!(entries)
    grant_ids = entries |> Enum.map(&elem(&1, 0)) |> Enum.uniq()

    emptied =
      Repo.all(
        from g in Grant,
          as: :grant,
          where: g.id in ^grant_ids and g.status == :active,
          where:
            not exists(
              from e in GrantProject,
                where: e.grant_id == parent_as(:grant).id and e.status == :active
            ),
          lock: "FOR UPDATE"
      )

    Enum.each(emptied, &end_grant!(&1, "last project removed"))
  end

  defp lock_grants!(grant_ids) do
    Repo.all(
      from g in Grant,
        where: g.id in subquery(grant_ids),
        order_by: g.id,
        lock: "FOR UPDATE",
        select: g.id
    )
  end

  defp end_grants!(%ServiceAccount{id: id}, reason) do
    Repo.all(
      from g in Grant,
        where: g.service_account_id == ^id and g.status == :active,
        order_by: g.id,
        lock: "FOR UPDATE"
    )
    |> Enum.each(&end_grant!(&1, reason))
  end

  # Ends a locked grant with its remaining entries, revokes every token
  # issued for it and deletes its webhook subscriptions with their setup
  # links, pings and deliveries.
  defp end_grant!(%Grant{} = grant, reason) do
    now = DateTime.utc_now()
    ServiceWebhooks.release_grant!(grant.id)

    Repo.update_all(from(g in Grant, where: g.id == ^grant.id),
      set: [status: :ended, ended_at: now, ended_reason: reason, updated_at: now]
    )

    Repo.update_all(
      from(e in GrantProject, where: e.grant_id == ^grant.id and e.status == :active),
      set: [status: :removed, removed_at: now, removed_reason: reason, updated_at: now]
    )

    Repo.update_all(
      from(t in "oauth_tokens",
        where: t.service_grant_id == type(^grant.id, :binary_id) and is_nil(t.revoked_at)
      ),
      set: [revoked_at: now]
    )

    Repo.update_all(
      from(t in "oauth_tokens",
        where:
          t.service_grant_id == type(^grant.id, :binary_id) and is_nil(t.refresh_token_revoked_at)
      ),
      set: [refresh_token_revoked_at: now]
    )

    :ok
  end

  ## Policy

  defp clear_orchestrator!(project, service, admin, note) do
    policy = ReviewPolicies.current(project.id)

    if Orchestrator.user_id(Document.effective(policy.document)["orchestrator"] || %{}) ==
         service.user_id,
       do: put_orchestrator!(project, admin, nil, note)
  end

  # Writes a policy version that changes only `orchestrator.user_id`.
  defp put_orchestrator!(project, admin, user_id, note) do
    current = ReviewPolicies.current(project.id)
    section = Map.get(current.document, "orchestrator", %{})

    section =
      if user_id, do: Map.put(section, "user_id", user_id), else: Map.delete(section, "user_id")

    document =
      if section == %{},
        do: Map.delete(current.document, "orchestrator"),
        else: Map.put(current.document, "orchestrator", section)

    body = %{"previous_version" => current.version, "policy" => document, "note" => note}

    case ReviewPolicies.write(project, Review.dashboard_actor(admin), body) do
      {:ok, _status, version} -> version
      {:error, reason} -> Repo.rollback({:policy, reason})
    end
  end

  ## Helpers

  # Runs `fun` with the actor's membership in a transaction, when the actor
  # may manage service identities.
  defp managed(%User{} = actor, %Account{} = account, fun) do
    with true <- manager?(actor, account),
         %AccountUser{} = admin <- Accounts.get_account_user(actor, account) do
      transaction(fn -> fun.(admin) end)
    else
      _not_manager -> {:error, :forbidden}
    end
  end

  defp transaction(fun) do
    case Repo.transaction(fun) do
      {:ok, :ok} -> :ok
      other -> other
    end
  end

  defp account_project(%Account{id: account_id}, project_id) do
    with {:ok, uuid} <- Ecto.UUID.cast(project_id),
         do:
           Repo.one(
             from p in Project,
               where: p.id == ^uuid and p.account_id == ^account_id and is_nil(p.archived_at)
           )
  end

  # The project and service locks are FOR NO KEY UPDATE: a webhook tool's
  # inserts take FOR KEY SHARE on them while it holds its grant, so a full
  # FOR UPDATE here would deadlock with `remove_entries!/2`'s grant locks.
  defp lock_project!(account, project_id) do
    with {:ok, uuid} <- Ecto.UUID.cast(project_id),
         %Project{} = project <-
           Repo.one(
             from p in Project,
               where: p.id == ^uuid and p.account_id == ^account.id and is_nil(p.archived_at),
               lock: "FOR NO KEY UPDATE"
           ) do
      project
    else
      _missing -> Repo.rollback(:not_found)
    end
  end

  defp lock_service!(account, id) do
    case Repo.one(
           from s in ServiceAccount,
             where: s.id == ^id and s.account_id == ^account.id,
             lock: "FOR NO KEY UPDATE"
         ) do
      nil -> Repo.rollback(:not_found)
      service -> service
    end
  end

  defp lock_grant!(account, grant_id) do
    with {:ok, uuid} <- Ecto.UUID.cast(grant_id),
         %Grant{} = grant <-
           Repo.one(
             from g in Grant,
               join: s in assoc(g, :service_account),
               where: g.id == ^uuid and s.account_id == ^account.id,
               lock: fragment("FOR UPDATE OF ?", g)
           ) do
      grant
    else
      _missing -> Repo.rollback(:not_found)
    end
  end

  @doc """
  Records what happened to a service identity, by `actor` (a user, a
  label or nil), in its activity.
  """
  @spec log!(ServiceAccount.t(), User.t() | String.t() | nil, String.t(), String.t() | nil) ::
          Activity.t()
  def log!(%ServiceAccount{id: id}, actor, action, detail) do
    {actor_id, label} =
      case actor do
        %User{id: user_id, email: email} -> {user_id, email}
        label when is_binary(label) -> {nil, label}
        nil -> {nil, nil}
      end

    Repo.insert!(%Activity{
      service_account_id: id,
      actor_user_id: actor_id,
      actor_label: label,
      action: action,
      detail: detail
    })
  end
end
