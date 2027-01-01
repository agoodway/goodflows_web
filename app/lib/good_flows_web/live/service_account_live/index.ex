defmodule GoodFlowsWeb.ServiceAccountLive.Index do
  @moduledoc """
  The account's service identities (`GoodFlows.ServiceAccounts`): create
  one, assign projects with a role, review each access change before it is
  saved, and see and end its OAuth connections project by project. Only
  owners and admins see or change anything here.

  Above 720 CSS px the selected identity's details and connections sit
  beside the list of identities and its activity; at 720 px or less they
  stack, the list first.
  """
  use GoodFlowsWeb, :live_view

  alias GoodFlows.ServiceAccounts
  alias GoodFlows.ServiceAccounts.ServiceAccount
  alias GoodFlows.ServiceWebhooks

  @impl true
  def mount(_params, _session, socket) do
    %{current_scope: scope, current_account: account} = socket.assigns

    {:ok,
     socket
     |> assign(
       page_title: "Service accounts",
       active_nav: :service_accounts,
       breadcrumbs: [
         %{label: "Dashboard", to: ~p"/dashboard/accounts/#{account.slug}"},
         %{label: "Service accounts"}
       ],
       manager?: ServiceAccounts.manager?(scope.user, account),
       enabled?: ServiceAccounts.enabled?(),
       create_form: nil,
       assign_form: nil,
       review: nil,
       review_error: nil,
       confirm: nil
     )
     |> load(nil)}
  end

  @impl true
  def handle_params(%{"id" => id}, _uri, socket), do: {:noreply, load(socket, id)}
  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  defp load(%{assigns: %{manager?: false}} = socket, _id),
    do: assign(socket, services: [], selected: nil, activity: [], hooks: %{}, destinations: [])

  defp load(socket, id) do
    services = ServiceAccounts.list(socket.assigns.current_account)
    current = id || (socket.assigns[:selected] && socket.assigns.selected.id)
    selected = Enum.find(services, &(&1.id == current)) || List.first(services)

    assign(socket,
      services: services,
      selected: selected,
      activity: if(selected, do: ServiceAccounts.activity(selected), else: []),
      hooks:
        ServiceWebhooks.by_entry(if(selected, do: Enum.map(selected.grants, & &1.id), else: [])),
      destinations: ServiceWebhooks.list_destinations(socket.assigns.current_account),
      destination_form: to_form(%{"url" => ""}, as: :destination)
    )
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-4 lg:space-y-6">
      <.header icon="hero-cpu-chip">
        Service accounts
        <:subtitle>
          Identities without a login that act only through a connection an owner or admin approves.
        </:subtitle>
        <:actions>
          <.button
            :if={@manager?}
            id="new-service-account"
            variant="primary"
            size="sm"
            icon="hero-plus"
            phx-click="new"
          >
            New service account
          </.button>
        </:actions>
      </.header>

      <div :if={!@manager?} id="service-accounts-forbidden">
        <.notice kind="info">
          Only owners and admins of {@current_account.name} can see and manage service accounts.
        </.notice>
      </div>

      <div :if={@manager? and !@enabled?} id="service-accounts-disabled">
        <.notice kind="warning">
          Service access is off on this server, so no service account can connect or receive
          webhooks, and one named as a project's orchestrator cannot act until it is on. Ask an
          operator to turn service access on.
        </.notice>
      </div>

      <p
        :if={@manager? and @services == []}
        id="service-accounts-empty"
        class="text-sm text-muted"
      >
        No service accounts yet. A new one starts with no projects and no connections.
      </p>

      <div
        :if={@selected}
        id="service-accounts-layout"
        class="grid gap-4 min-[721px]:grid-cols-[minmax(0,1.45fr)_minmax(0,1fr)] min-[721px]:grid-rows-[auto_1fr]"
      >
        <.panel
          id="service-accounts-list"
          title={"Accounts · #{length(@services)}"}
          icon="hero-users"
          class="min-[721px]:col-start-2 min-[721px]:row-start-1"
        >
          <ul class="grid gap-2">
            <li :for={service <- @services}>
              <.link
                id={"service-account-#{service.id}"}
                patch={
                  ~p"/dashboard/accounts/#{@current_account.slug}/service-accounts?id=#{service.id}"
                }
                aria-current={service.id == @selected.id && "true"}
                class={[
                  "flex min-h-11 flex-col rounded-lg border px-3 py-2 text-sm transition-colors hover:bg-base-200",
                  if(service.id == @selected.id,
                    do: "border-primary",
                    else: "border-base-300/60"
                  )
                ]}
              >
                <span class="font-semibold text-base-content">{service.name}</span>
                <span class="text-muted">
                  {status_label(service.status)} · {projects_count(service)}
                </span>
              </.link>
            </li>
          </ul>
        </.panel>

        <.panel
          id="service-account-details"
          title={@selected.name}
          icon="hero-cpu-chip"
          class="min-[721px]:col-start-1 min-[721px]:row-span-2 min-[721px]:row-start-1"
        >
          <:actions>
            <.status_badge kind={if @selected.status == :active, do: "primary", else: "neutral"}>
              {status_label(@selected.status)}
            </.status_badge>
          </:actions>
          <div id="service-account-profile" class="space-y-1 text-sm">
            <p :if={@selected.purpose} class="text-base-content">{@selected.purpose}</p>
            <p class="text-muted">Service account · No login</p>
            <div :if={@selected.status != :revoked} class="flex flex-wrap gap-2 pt-2">
              <.button
                :if={@selected.status == :active}
                id="suspend-service-account"
                size="sm"
                variant="outline"
                phx-click="confirm"
                phx-value-action="suspend"
              >
                Suspend
              </.button>
              <.button
                :if={@selected.status == :suspended}
                id="resume-service-account"
                size="sm"
                variant="outline"
                phx-click="resume"
              >
                Resume
              </.button>
              <.button
                id="revoke-service-account"
                size="sm"
                variant="danger"
                phx-click="confirm"
                phx-value-action="revoke"
              >
                Revoke account
              </.button>
            </div>
          </div>

          <section id="service-account-access" class="mt-5 border-t border-base-300/40 pt-4">
            <div class="flex items-center gap-2">
              <h3 class="text-xs font-medium uppercase tracking-wide text-muted">
                Project access · {length(@selected.assignments)}
              </h3>
              <.button
                :if={@selected.status == :active}
                id="assign-project"
                size="sm"
                variant="primary"
                icon="hero-plus"
                class="ml-auto"
                phx-click="assign"
              >
                Assign project
              </.button>
            </div>
            <p
              :if={@selected.assignments == []}
              id="service-account-no-projects"
              class="mt-3 text-sm text-muted"
            >
              No projects assigned. This account cannot access project data.
            </p>
            <ul class="mt-3 grid gap-2">
              <li
                :for={assignment <- @selected.assignments}
                id={"assignment-#{assignment.project_id}"}
                class="rounded-lg border border-base-300/60 px-3 py-2 text-sm"
              >
                <div class="flex flex-wrap items-baseline gap-x-3">
                  <span class="font-semibold text-base-content">{assignment.project.name}</span>
                  <code class="text-xs">{ServiceAccounts.role_label(assignment.role)}</code>
                  <span class="text-muted">
                    {connections_on(@selected, assignment.project_id)} active connections
                  </span>
                </div>
                <div :if={@selected.status == :active} class="mt-2 flex flex-wrap gap-2">
                  <.button
                    id={"edit-role-#{assignment.project_id}"}
                    size="sm"
                    variant="ghost"
                    phx-click="edit_role"
                    phx-value-project={assignment.project_id}
                  >
                    Edit role
                  </.button>
                  <.button
                    id={"remove-assignment-#{assignment.project_id}"}
                    size="sm"
                    variant="ghost"
                    phx-click="review"
                    phx-value-project={assignment.project_id}
                    phx-value-role=""
                  >
                    Remove
                  </.button>
                </div>
              </li>
            </ul>
          </section>

          <section id="service-account-connections" class="mt-5 border-t border-base-300/40 pt-4">
            <h3 class="text-xs font-medium uppercase tracking-wide text-muted">
              OAuth connections · {Enum.count(@selected.grants, &(&1.status == :active))} active
            </h3>
            <p :if={@selected.grants == []} class="mt-3 text-sm text-muted">
              No connections. An owner or admin approves one from the application's consent screen.
            </p>
            <ul class="mt-3 grid gap-2">
              <li
                :for={grant <- @selected.grants}
                id={"grant-#{grant.id}"}
                class="rounded-lg border border-base-300/60 px-3 py-2 text-sm"
              >
                <div class="flex flex-wrap items-baseline gap-x-3">
                  <span class="font-semibold text-base-content">
                    {grant.client_name || "MCP client"} · {ServiceAccounts.short_id(grant)}
                  </span>
                  <span class="text-muted">
                    Approved by {grant.approved_by_email} · {grant_state(grant)}
                  </span>
                  <.button
                    :if={grant.status == :active}
                    id={"revoke-grant-#{grant.id}"}
                    size="sm"
                    variant="danger"
                    class="ml-auto"
                    phx-click="revoke_grant"
                    phx-value-grant={grant.id}
                  >
                    Revoke connection
                  </.button>
                </div>
                <ul class="mt-2 grid gap-1">
                  <li
                    :for={entry <- grant.projects}
                    id={"grant-#{grant.id}-project-#{entry.project_id}"}
                    class="flex flex-wrap items-center gap-x-3"
                  >
                    <span class="text-base-content">{entry.project.name}</span>
                    <code class="text-xs">{Enum.join(entry.scopes, " ")}</code>
                    <span class="text-muted">
                      {if entry.status == :active, do: "Active", else: "Removed"} · {hooks_text(
                        Map.get(@hooks, {grant.id, entry.project_id}, [])
                      )}
                    </span>
                    <.button
                      :if={grant.status == :active and entry.status == :active}
                      id={"remove-grant-#{grant.id}-#{entry.project_id}"}
                      size="sm"
                      variant="ghost"
                      phx-click="remove_grant_project"
                      phx-value-grant={grant.id}
                      phx-value-project={entry.project_id}
                    >
                      Remove from {ServiceAccounts.short_id(grant)}
                    </.button>
                  </li>
                </ul>
              </li>
            </ul>
          </section>
        </.panel>

        <.panel
          id="service-account-activity"
          title="Activity · newest first"
          icon="hero-clock"
          class="min-[721px]:col-start-2 min-[721px]:row-start-2"
        >
          <ul class="grid gap-2 text-sm">
            <li :for={item <- @activity} id={"activity-#{item.id}"}>
              <span class="text-base-content">{activity_text(item)}</span>
              <span class="block font-mono text-xs text-muted">
                {Calendar.strftime(item.inserted_at, "%Y-%m-%d %H:%M UTC")}
              </span>
            </li>
          </ul>
        </.panel>
      </div>
    </div>

    <.panel
      :if={@manager?}
      id="webhook-destinations"
      title={"Webhook destinations · #{length(@destinations)}"}
      icon="hero-paper-airplane"
      class="mt-4 lg:mt-6"
    >
      <p class="text-sm text-muted">
        Service accounts may send events to Grok routine URLs and to the exact URLs approved
        here. Only the host and a fingerprint are shown after approval. Removing an approval
        stops its webhooks; approving the URL again does not restart them.
      </p>
      <.form
        for={@destination_form}
        id="webhook-destination-form"
        phx-submit="approve_destination"
        class="mt-3 flex flex-wrap items-end gap-3"
      >
        <div class="min-w-0 flex-1">
          <.input
            field={@destination_form[:url]}
            type="url"
            label="Exact https URL"
            autocomplete="off"
          />
        </div>
        <.button id="webhook-destination-approve" variant="primary" size="sm" class="mb-2">
          Approve destination
        </.button>
      </.form>
      <ul class="mt-3 grid gap-2 text-sm">
        <li
          :for={destination <- @destinations}
          id={"destination-#{destination.id}"}
          class="flex flex-wrap items-center gap-x-3 rounded-lg border border-base-300/60 px-3 py-2"
        >
          <span class="font-semibold text-base-content">{destination.url_host}</span>
          <code class="text-xs">{ServiceWebhooks.fingerprint(destination.url_sha256)}</code>
          <span class="text-muted">Approved by {destination.approved_by_email}</span>
          <.button
            id={"remove-destination-#{destination.id}"}
            size="sm"
            variant="danger"
            class="ml-auto"
            phx-click="remove_destination"
            phx-value-destination={destination.id}
          >
            Remove
          </.button>
        </li>
      </ul>
    </.panel>

    <.editor_dialog
      :if={@create_form}
      id="create-service-account"
      title="New service account"
      on_cancel="close"
    >
      <p class="mb-4 text-sm text-muted">{@current_account.name} · No login</p>
      <.form
        for={@create_form}
        id="create-service-account-form"
        phx-change="validate"
        phx-submit="create"
      >
        <.input
          field={@create_form[:name]}
          label="Name"
          maxlength="40"
          placeholder="e.g. Grok reviewer"
          autocomplete="off"
        />
        <.input field={@create_form[:purpose]} label="Purpose (optional)" maxlength="120" />
        <p class="text-sm text-muted">
          Starts with no projects or connections. You'll choose project access next.
        </p>
        <.dialog_actions>
          <.button type="button" variant="ghost" phx-click="close">Cancel</.button>
          <.button id="create-service-account-submit" variant="primary">Create account</.button>
        </.dialog_actions>
      </.form>
    </.editor_dialog>

    <.editor_dialog
      :if={@assign_form && !@review}
      id="assign-project-dialog"
      title={if @assign_form[:fixed].value, do: "Edit role", else: "Assign project"}
      on_cancel="close"
    >
      <.form for={@assign_form} id="assign-project-form" phx-submit="review_form">
        <p
          :if={!@assign_form[:fixed].value and @assignable == []}
          id="assign-project-none"
          class="mb-4 text-sm text-muted"
        >
          Every active project of {@current_account.name} already has access set for this account. Create a project, or edit a role instead.
        </p>
        <.input
          :if={!@assign_form[:fixed].value and @assignable != []}
          field={@assign_form[:project]}
          type="select"
          label="Project"
          options={Enum.map(@assignable, &{&1.name, &1.id})}
        />
        <input
          :if={@assign_form[:fixed].value}
          type="hidden"
          name="assign[project]"
          value={@assign_form[:project].value}
        />
        <input type="hidden" name="assign[fixed]" value={@assign_form[:fixed].value} />
        <fieldset class="mb-4">
          <legend class="ui-field-label">Maximum access</legend>
          <label
            :for={{role, text} <- role_options()}
            for={"assign-role-#{role}"}
            class="mt-2 flex items-start gap-3 text-sm"
          >
            <input
              type="radio"
              id={"assign-role-#{role}"}
              name="assign[role]"
              value={role}
              checked={to_string(@assign_form[:role].value) == role}
              class="ui-checkbox mt-0.5 shrink-0"
            />
            <span>
              <span class="font-semibold text-base-content">{ServiceAccounts.role_label(
                String.to_existing_atom(role)
              )}</span>
              <span class="block text-muted">{text}</span>
            </span>
          </label>
        </fieldset>
        <p class="text-sm text-muted">OAuth consent is still required.</p>
        <.dialog_actions>
          <.button type="button" variant="ghost" phx-click="close">Cancel</.button>
          <.button
            id="assign-project-review"
            variant="primary"
            disabled={!@assign_form[:fixed].value and @assignable == []}
          >
            Review
          </.button>
        </.dialog_actions>
      </.form>
    </.editor_dialog>

    <.editor_dialog :if={@review} id="access-review" title="Review access change" on_cancel="close">
      <div :if={@review_error} id="access-review-error" class="mb-4">
        <.notice kind="warning">{@review_error}</.notice>
      </div>
      <dl class="space-y-2 text-sm">
        <div id="access-review-change" class="flex flex-wrap justify-between gap-x-4">
          <dt class="text-muted">{@review.project.name}</dt>
          <dd class="font-medium text-base-content">
            {ServiceAccounts.role_label(@review.old_role)} → {ServiceAccounts.role_label(
              @review.new_role
            )}
          </dd>
        </div>
        <div
          :if={@review.policy_version}
          id="access-review-policy"
          class="flex flex-wrap justify-between gap-x-4"
        >
          <dt class="text-muted">Review policy</dt>
          <dd class="font-medium text-base-content">
            v{elem(@review.policy_version, 0)} → v{elem(@review.policy_version, 1)} · Only the orchestrator changes.
          </dd>
        </div>
        <div
          :if={@review.displaced}
          id="access-review-displaced"
          class="flex flex-wrap justify-between gap-x-4"
        >
          <dt class="text-muted">Orchestrator</dt>
          <dd class="font-medium text-base-content">
            {@review.displaced.label} → {@review.service.name}
          </dd>
        </div>
        <div id="access-review-impact" class="flex flex-wrap justify-between gap-x-4">
          <dt class="text-muted">Connections affected · Ending · Webhooks stopping</dt>
          <dd class="font-mono text-base-content">
            {@review.affected_connections} · {@review.ending_connections} · {@review.hooks_stopping}
          </dd>
        </div>
      </dl>
      <p :if={@review.old_role == nil and @review.new_role} class="mt-3 text-sm text-muted">
        An owner or admin must approve a new OAuth connection before this account can act.
      </p>
      <p :if={@review.affected_connections > 0} class="mt-3 text-sm text-muted">
        Affected connections lose {@review.project.name} and need fresh consent for it.
      </p>
      <.form for={%{}} as={:confirm} id="access-review-form" phx-submit="apply" class="mt-4">
        <.input
          :if={@review.displaced}
          id="access-review-confirm-replace"
          name="confirm[replace]"
          type="checkbox"
          checked={false}
          label={"#{@review.displaced.label} loses orchestrator on #{@review.project.name}"}
        />
        <.dialog_actions>
          <.button type="button" variant="ghost" phx-click="close">Cancel</.button>
          <.button
            id="access-review-save"
            variant={
              if @review.displaced != nil or @review.new_role == nil, do: "danger", else: "primary"
            }
          >
            {save_label(@review)}
          </.button>
        </.dialog_actions>
      </.form>
    </.editor_dialog>

    <.confirm_dialog
      :if={@confirm == "suspend"}
      id="suspend-confirm"
      title="Suspend service account"
      confirm_label="Suspend"
      on_confirm="suspend"
      on_cancel="close"
    >
      Every connection of {@selected.name} ends now. Its project access stays, and resuming needs fresh consent.
    </.confirm_dialog>
    <.confirm_dialog
      :if={@confirm == "revoke"}
      id="revoke-confirm"
      title="Revoke service account"
      confirm_label="Revoke account"
      on_confirm="revoke"
      on_cancel="close"
    >
      Every connection and project access of {@selected.name} ends, and review policies that name it lose their orchestrator. This can't be undone. What it did keeps its name.
    </.confirm_dialog>
    """
  end

  defp role_options do
    [
      {"reader", "View project data. No writes, decisions or webhooks."},
      {"orchestrator", "Review and decide within project policy. Can request webhook access."}
    ]
  end

  defp save_label(%{displaced: displaced}) when displaced != nil, do: "Replace orchestrator"
  defp save_label(%{new_role: nil}), do: "Remove access"

  defp save_label(%{new_role: role}),
    do: "Assign #{String.downcase(ServiceAccounts.role_label(role))}"

  defp status_label(:active), do: "Active"
  defp status_label(:suspended), do: "Suspended"
  defp status_label(:revoked), do: "Revoked"

  defp projects_count(%ServiceAccount{assignments: assignments}) do
    case length(assignments) do
      1 -> "1 project"
      n -> "#{n} projects"
    end
  end

  defp connections_on(service, project_id) do
    Enum.count(service.grants, fn grant ->
      grant.status == :active and
        Enum.any?(grant.projects, &(&1.project_id == project_id and &1.status == :active))
    end)
  end

  defp grant_state(%{status: :active, projects: projects}),
    do: "#{Enum.count(projects, &(&1.status == :active))} active projects"

  defp grant_state(%{ended_reason: reason}), do: "Ended: #{reason}"

  defp hooks_text([]), do: "Webhooks: none"

  defp hooks_text(hooks) do
    "Webhooks: " <>
      Enum.map_join(hooks, ", ", fn hook ->
        [hook.url_host, hook_state(hook.state), hook.ping_status && to_string(hook.ping_status)]
        |> Enum.reject(&is_nil/1)
        |> Enum.join(" · ")
      end)
  end

  defp hook_state("awaiting_key"), do: "Awaiting key"
  defp hook_state("verifying"), do: "Verifying"
  defp hook_state("active"), do: "Active"
  defp hook_state(_disabled), do: "Disabled"

  defp activity_text(%{action: action, actor_label: actor, detail: detail}) do
    [String.capitalize(action), detail && "· #{detail}", actor && "· by #{actor}"]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" ")
  end

  ## Events

  @impl true
  def handle_event(_event, _params, %{assigns: %{manager?: false}} = socket),
    do:
      {:noreply, put_flash(socket, :error, "Only owners and admins can manage service accounts.")}

  def handle_event("new", _params, socket),
    do: {:noreply, assign(socket, create_form: to_form(ServiceAccounts.change()))}

  def handle_event("validate", %{"service_account" => params}, socket) do
    form = params |> ServiceAccounts.change() |> Map.put(:action, :validate) |> to_form()
    {:noreply, assign(socket, create_form: form)}
  end

  def handle_event("create", %{"service_account" => params}, socket) do
    %{current_scope: scope, current_account: account} = socket.assigns

    case ServiceAccounts.create(scope.user, account, params) do
      {:ok, service} ->
        socket =
          socket
          |> assign(create_form: nil)
          |> load(service.id)
          |> put_flash(:info, "Account created with no project access.")

        {:noreply, open_assign(socket, nil)}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, create_form: to_form(changeset))}

      {:error, :forbidden} ->
        {:noreply,
         put_flash(socket, :error, "Only owners and admins can create service accounts.")}
    end
  end

  def handle_event("close", _params, socket),
    do:
      {:noreply,
       assign(socket,
         create_form: nil,
         assign_form: nil,
         review: nil,
         review_error: nil,
         confirm: nil
       )}

  def handle_event("assign", _params, socket), do: {:noreply, open_assign(socket, nil)}

  def handle_event("edit_role", %{"project" => project_id}, socket),
    do: {:noreply, open_assign(socket, project_id)}

  def handle_event("review_form", %{"assign" => params}, socket),
    do: {:noreply, open_review(socket, params["project"], parse_role(params["role"]))}

  def handle_event("review", %{"project" => project_id} = params, socket),
    do: {:noreply, open_review(socket, project_id, parse_role(params["role"]))}

  def handle_event("apply", params, socket) do
    %{current_scope: scope, current_account: account, review: review} = socket.assigns
    confirm? = get_in(params, ["confirm", "replace"]) == "true"

    case ServiceAccounts.apply_review(
           scope.user,
           account,
           review.service,
           review.project.id,
           review.new_role,
           review.stamp,
           confirm_replace: confirm?
         ) do
      {:ok, _review} ->
        {:noreply,
         socket
         |> assign(assign_form: nil, review: nil, review_error: nil)
         |> load(review.service.id)
         |> put_flash(:info, "Access saved for #{review.project.name}.")}

      {:error, {:stale, current}} ->
        {:noreply,
         assign(socket,
           review: current,
           review_error:
             "Access, connections or the review policy changed since this review. Nothing was saved. Check the review again."
         )}

      {:error, :confirmation_required} ->
        {:noreply,
         assign(socket,
           review_error:
             "Tick the box to confirm that #{review.displaced.label} loses orchestrator, then save again."
         )}

      {:error, reason} ->
        {:noreply,
         socket
         |> assign(review: nil, assign_form: nil, review_error: nil)
         |> load(review.service.id)
         |> put_flash(:error, failure(reason))}
    end
  end

  def handle_event("confirm", %{"action" => action}, socket) when action in ~w(suspend revoke),
    do: {:noreply, assign(socket, confirm: action)}

  def handle_event(action, _params, socket) when action in ~w(suspend resume revoke) do
    %{current_scope: scope, current_account: account, selected: service} = socket.assigns

    result =
      case action do
        "suspend" -> ServiceAccounts.suspend(scope.user, account, service)
        "resume" -> ServiceAccounts.resume(scope.user, account, service)
        "revoke" -> ServiceAccounts.revoke(scope.user, account, service)
      end

    socket = socket |> assign(confirm: nil) |> load(service.id)

    case result do
      {:ok, _service} ->
        {:noreply, put_flash(socket, :info, "#{service.name} is now #{action_done(action)}.")}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, failure(reason))}
    end
  end

  def handle_event(
        "remove_grant_project",
        %{"grant" => grant_id, "project" => project_id},
        socket
      ) do
    %{current_scope: scope, current_account: account, selected: service} = socket.assigns

    socket =
      case ServiceAccounts.remove_grant_project(scope.user, account, grant_id, project_id) do
        :ok -> put_flash(socket, :info, "The project was removed from that connection.")
        {:error, reason} -> put_flash(socket, :error, failure(reason))
      end

    {:noreply, load(socket, service.id)}
  end

  def handle_event("approve_destination", %{"destination" => %{"url" => url}}, socket) do
    %{current_scope: scope, current_account: account} = socket.assigns

    case ServiceWebhooks.approve_destination(scope.user, account, String.trim(url)) do
      {:ok, destination} ->
        {:noreply,
         socket
         |> load(socket.assigns.selected && socket.assigns.selected.id)
         |> put_flash(:info, "#{destination.url_host} is now an approved destination.")}

      {:error, :forbidden} ->
        {:noreply, put_flash(socket, :error, failure(:forbidden))}

      {:error, message} ->
        {:noreply,
         assign(socket,
           destination_form:
             to_form(%{"url" => url}, as: :destination, errors: [url: {"The URL #{message}", []}])
         )}
    end
  end

  def handle_event("remove_destination", %{"destination" => id}, socket) do
    %{current_scope: scope, current_account: account} = socket.assigns

    socket =
      case ServiceWebhooks.remove_destination(scope.user, account, id) do
        :ok -> put_flash(socket, :info, "The destination was removed. Its webhooks stopped.")
        {:error, reason} -> put_flash(socket, :error, failure(reason))
      end

    {:noreply, load(socket, socket.assigns.selected && socket.assigns.selected.id)}
  end

  def handle_event("revoke_grant", %{"grant" => grant_id}, socket) do
    %{current_scope: scope, current_account: account, selected: service} = socket.assigns

    socket =
      case ServiceAccounts.revoke_grant(scope.user, account, grant_id) do
        :ok -> put_flash(socket, :info, "The connection was revoked. Its tokens no longer work.")
        {:error, reason} -> put_flash(socket, :error, failure(reason))
      end

    {:noreply, load(socket, service.id)}
  end

  defp action_done("suspend"), do: "suspended"
  defp action_done("resume"), do: "active"
  defp action_done("revoke"), do: "revoked"

  defp open_assign(socket, project_id) do
    %{current_account: account, selected: service} = socket.assigns
    assignment = project_id && Enum.find(service.assignments, &(&1.project_id == project_id))

    form =
      to_form(
        %{
          "project" => project_id,
          "role" => to_string((assignment && assignment.role) || :reader),
          "fixed" => project_id && "true"
        },
        as: :assign
      )

    assign(socket,
      assign_form: form,
      assignable: ServiceAccounts.assignable_projects(account, service),
      review: nil,
      review_error: nil
    )
  end

  defp open_review(socket, project_id, role) do
    %{current_account: account, selected: service} = socket.assigns

    case ServiceAccounts.review(account, service, project_id, role) do
      {:ok, review} ->
        assign(socket, review: review, review_error: nil)

      {:error, :not_found} ->
        put_flash(socket, :error, "Choose an active project of this account, then review again.")
    end
  end

  defp parse_role("reader"), do: :reader
  defp parse_role("orchestrator"), do: :orchestrator
  defp parse_role(_none), do: nil

  defp failure(:forbidden), do: "Only owners and admins can do that."
  defp failure(:not_active), do: "This service account is not active. Resume it first."
  defp failure(:not_found), do: "That no longer exists. The page now shows the current state."

  defp failure(:invalid_status),
    do: "The account's status changed. The page now shows the current state."

  defp failure(:revoked), do: "This service account is already revoked."

  defp failure({:policy, {:invalid_body, %{"policy.orchestrator.user_id" => [reason]}}}),
    do: "Nothing was saved. The review policy cannot name this orchestrator: it #{reason}."

  defp failure({:policy, _reason}),
    do:
      "The review policy could not be updated, so nothing was saved. Check the project's review policy and try again."

  defp failure(_reason), do: "Nothing was saved. Reload the page and try again."
end
