defmodule GoodFlowsWeb.Oauth.ConsentLive do
  @moduledoc """
  Consent screen for an account MCP OAuth client. Not an account picker.

  The member allows the scopes the client asked for as a whole, except
  `Oauth.choice_scopes/0`: each of those is a checkbox for every client,
  whether it asked or not. A box starts ticked when the client asked for its
  scope, or when the member granted it the last time they allowed this client
  for this account. A person is never offered or granted `mcp:webhooks`,
  which only a service identity holds; the other scopes of such a request
  still count.
  The shared local client gets no such memory, because any program on a
  computer can use it.

  What was allowed goes back to the authorize endpoint as a signed
  `GoodFlowsWeb.Oauth.ConsentChoice`, the only thing that endpoint trusts.
  The returned query's `scope` names the same scopes for a node of the
  previous release, which reads only that: during a rolling deploy it then
  honors an unticked box and refuses a ticked one instead of dropping it.

  An owner or admin may instead connect one of the account's service
  identities (`GoodFlows.ServiceAccounts.Access.consent_options/3`). The
  person stays selected until they choose another actor; a service
  identity then offers its assigned projects, none ticked, each with the
  scopes its role and the request allow. The choice is signed with the
  client, resource and person it was made for and kept apart from the
  person's own consent memory.

  Above 720 CSS px the choices sit beside the summary. At 720 px or less
  the same form is a three-step guide (identity, permissions, review), or
  two steps when there is no service identity to choose: the step lives on
  the server and only CSS hides the other steps, so resizing keeps both the
  step and the choices. A step change moves focus to the new step's
  heading. The not-connected and nothing-chosen notes sit above the steps,
  so every step shows them. Tailwind's `max-[721px]` is `width <
  721px` and `min-[721px]` is `width >= 721px`, so 720 px is the guide.

  The controls take no input until the page is connected. Before that, a
  changed box would be reset when the page connects, and Allow would send
  the form as a plain GET.
  """

  use GoodFlowsWeb, :live_view

  alias GoodFlows.AccountContext
  alias GoodFlows.Oauth
  alias GoodFlows.Oauth.Consent
  alias GoodFlows.ReviewPolicies
  alias GoodFlows.ReviewPolicies.Document
  alias GoodFlows.ServiceAccounts
  alias GoodFlows.ServiceAccounts.Access
  alias GoodFlowsWeb.Oauth.ConsentChoice

  # The checkbox of each of `Oauth.choice_scopes/0`.
  @choices [
    %{
      scope: "mcp:decide",
      field: :decide,
      label: "Approve changes and merges, and answer builders' questions, as you",
      description: "It can also send a stored change back or abandon it."
    },
    %{
      scope: "mcp:policy",
      field: :policy,
      label: "Change the review policy, as you",
      description:
        "It can replace the rules that decide whether change requests can merge. " <>
          "This works only while you are an owner or admin of the account."
    }
  ]

  # Scopes only a service identity can hold: a person's consent neither
  # lists nor grants them, even when the client asks.
  @service_only ["mcp:webhooks"]

  @impl true
  def mount(_params, session, socket) do
    {:ok, load_consent(socket, session)}
  end

  defp load_consent(socket, session) do
    socket = assign(socket, :connected?, connected?(socket))
    query = session["oauth_authorize_params"] || %{}
    original_redirect = session["oauth_original_redirect_uri"]
    identity_basis = session["oauth_identity_basis"]
    consent_nonce = session["oauth_consent_nonce"]
    user = current_user(socket)

    cond do
      is_nil(user) ->
        redirect(socket, to: ~p"/users/log-in")

      invalid_query?(query) ->
        redirect(socket, to: ~p"/")

      true ->
        assign_consent(socket, user, query, original_redirect, identity_basis, consent_nonce)
    end
  end

  defp current_user(socket) do
    case socket.assigns[:current_scope] do
      %{user: user} -> user
      _ -> nil
    end
  end

  defp invalid_query?(query) do
    not is_map(query) or query["client_id"] in [nil, ""]
  end

  defp assign_consent(socket, user, query, original_redirect, identity_basis, consent_nonce) do
    case {Oauth.get_client(query["client_id"]), Oauth.fetch_account_resource(query["resource"])} do
      {%{} = client, {:ok, account}} ->
        assign_client_consent(
          socket,
          user,
          query,
          original_redirect,
          client,
          account,
          identity_basis,
          consent_nonce
        )

      _ ->
        redirect(socket, to: ~p"/")
    end
  end

  defp assign_client_consent(
         socket,
         user,
         query,
         original_redirect,
         client,
         account,
         identity_basis,
         consent_nonce
       ) do
    if AccountContext.full_member?(user, account) do
      assign_member_consent(
        socket,
        user,
        query,
        original_redirect,
        client,
        account,
        identity_basis,
        consent_nonce
      )
    else
      redirect(socket, to: ~p"/")
    end
  end

  defp assign_member_consent(
         socket,
         user,
         query,
         original_redirect,
         client,
         account,
         identity_basis,
         consent_nonce
       ) do
    redirect_uri = original_redirect || query["redirect_uri"]
    uris = List.wrap(client.redirect_uris)
    requested = Oauth.requested_scopes(query["scope"])
    basis = identity_basis || Oauth.identity_basis(client)

    remembered =
      if Oauth.unique_identity?(basis),
        do: Consent.last_granted(user, query["client_id"], account),
        else: []

    personal = requested -- @service_only
    chosen = for %{scope: scope} <- @choices, scope in personal or scope in remembered, do: scope

    socket
    |> assign(
      auth: true,
      page_title: "Authorize application",
      query: query,
      original_redirect: original_redirect,
      client: client,
      client_name: client.name || "MCP client",
      identity_basis: basis,
      consent_nonce: consent_nonce,
      handle: user.email,
      account: account,
      resource: query["resource"],
      hostname: redirect_hostname(redirect_uri),
      requested: requested,
      scopes: personal -- Oauth.choice_scopes(),
      choices: @choices,
      actor: "self",
      picks: %{},
      loopback_only?: uris != [] and Enum.all?(uris, &Oauth.loopback_http?/1)
    )
    |> assign_services(service_options(user, account, requested))
    |> assign_chosen(chosen)
  end

  # With no service identity to choose, the guide skips the identity step.
  defp assign_services(socket, services),
    do: assign(socket, services: services, step: first_step(services))

  defp first_step([]), do: 2
  defp first_step(_services), do: 1

  # The guide's step as the counter shows it, and how many steps it has.
  defp step_number(step, services), do: step - first_step(services) + 1
  defp step_count(services), do: 4 - first_step(services)

  # The service identities the member may connect, each project with the
  # policy line the review shows.
  defp service_options(user, account, requested) do
    for option <- Access.consent_options(user, account, requested) do
      projects = Enum.map(option.projects, &Map.put(&1, :policy, policy_line(&1)))
      %{option | projects: projects}
    end
  end

  defp policy_line(%{role: :reader}), do: "View changes and checks only."

  defp policy_line(%{role: :orchestrator, project: project}) do
    version = ReviewPolicies.current(project.id)
    limits = Document.effective(version.document)["orchestrator"]

    "Policy v#{version.version} · approve changes: #{limits["approve_changes"]} · merge: " <>
      "#{limits["merge"]} · questions: #{limits["answer_questions"]} · reviews: " <>
      "#{limits["answer_reviews"]}"
  end

  # The scopes to grant follow from the boxes; the form shows their state.
  defp assign_chosen(socket, chosen) do
    fields = Map.new(@choices, &{to_string(&1.field), &1.scope in chosen})
    assign(socket, form: to_form(fields, as: :consent), granted: socket.assigns.scopes ++ chosen)
  end

  defp service(%{actor: "self"}), do: nil
  defp service(%{actor: id, services: services}), do: Enum.find(services, &(&1.service.id == id))

  defp actor_name(assigns) do
    case service(assigns) do
      nil -> assigns.handle
      option -> option.service.name
    end
  end

  # Whether Allow may be pressed: a person needs a scope, a service
  # identity a project, and a scope on each project chosen.
  defp allowed?(%{actor: "self", granted: granted}), do: granted != []

  defp allowed?(%{picks: picks}),
    do: picks != %{} and Enum.all?(picks, fn {_id, scopes} -> scopes != [] end)

  defp service_scopes(picks) do
    all = picks |> Map.values() |> List.flatten()
    Enum.filter(Oauth.scopes(), &(&1 in all))
  end

  @impl true
  def render(assigns) do
    assigns =
      assign(assigns,
        option: service(assigns),
        actor_name: actor_name(assigns),
        allowed?: allowed?(assigns)
      )

    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <article
        id="oauth-consent"
        class="rounded-xl border border-base-300/60 bg-base-100"
        aria-labelledby="oauth-consent-title"
        data-step={@step}
        phx-hook=".StepFocus"
      >
        <header class="border-b border-base-300/40 px-5 py-4">
          <p class="text-xs font-medium uppercase tracking-wide text-base-content/50">
            Authorization request
          </p>
          <h1
            id="oauth-consent-title"
            class="mt-1 text-xl font-bold tracking-tight text-base-content"
          >
            Allow {@client_name} to access {@account.name}?
          </h1>
          <p id="oauth-consent-identity" class="mt-0.5 text-sm text-base-content/50">
            Signed in as <span class="font-medium text-base-content">{@handle}</span>
          </p>
          <p
            id="oauth-consent-step"
            class="mt-1 text-sm text-muted min-[721px]:hidden"
            aria-live="polite"
          >
            Step {step_number(@step, @services)} of {step_count(@services)} · {step_title(@step)}
          </p>
        </header>

        <div :if={!@connected?} id="oauth-consent-connecting" role="status" class="px-5 pt-4">
          <p class="text-sm text-muted">
            This page is not connected to GoodFlows yet, so you cannot answer here. Reload it.
            If that does not help, check that your browser runs JavaScript for this site.
            Nothing is allowed until you choose Allow.
          </p>
        </div>
        <p id="oauth-consent-nothing" role="status" class="text-sm text-muted">
          <span :if={@option == nil and @granted == []} class="block px-5 pt-4">
            This application asked only for permissions that have a box. Tick at least one to allow it, or deny the request.
          </span>
          <span :if={@option && @picks == %{}} class="block px-5 pt-4">
            Choose at least one project to allow, or deny the request.
          </span>
        </p>

        <.form
          for={@form}
          id="oauth-consent-form"
          class={[
            "min-[721px]:grid min-[721px]:grid-cols-[minmax(0,1.45fr)_minmax(0,1fr)]",
            !@connected? && "consent-connecting"
          ]}
          autocomplete="off"
          phx-change="choose"
          phx-submit={JS.push("allow", loading: "#oauth-consent-actions button")}
        >
          <div class="min-w-0 min-[721px]:border-r min-[721px]:border-base-300/40">
            <section
              :if={@services != []}
              id="oauth-consent-actor"
              class={["border-b border-base-300/40 px-5 py-4", @step != 1 && "max-[721px]:hidden"]}
            >
              <h2
                id="oauth-consent-step-1-title"
                tabindex="-1"
                class="text-xs font-medium uppercase tracking-wide text-base-content/50"
              >
                Connect as
              </h2>
              <div
                id="oauth-consent-actor-control"
                class="mt-3 grid gap-2"
                inert={!@connected?}
                phx-hook=".NoSubmitOnEnter"
              >
                <label for="oauth-consent-actor-self" class="flex items-start gap-3 text-sm">
                  <input
                    type="radio"
                    id="oauth-consent-actor-self"
                    name="consent[actor]"
                    value="self"
                    checked={@actor == "self"}
                    class="ui-checkbox mt-0.5 shrink-0"
                  />
                  <span>
                    <span class="font-semibold text-base-content">Myself</span>
                    <span class="block text-muted">{@handle} · personal access</span>
                  </span>
                </label>
                <label
                  :for={option <- @services}
                  for={"oauth-consent-actor-#{option.service.id}"}
                  class="flex items-start gap-3 text-sm"
                >
                  <input
                    type="radio"
                    id={"oauth-consent-actor-#{option.service.id}"}
                    name="consent[actor]"
                    value={option.service.id}
                    checked={@actor == option.service.id}
                    class="ui-checkbox mt-0.5 shrink-0"
                  />
                  <span>
                    <span class="font-semibold text-base-content">{option.service.name}</span>
                    <span class="block text-muted">
                      Service account · Assigned to {Enum.map_join(
                        option.projects,
                        ", ",
                        & &1.project.name
                      )}
                    </span>
                  </span>
                </label>
              </div>
              <p class="mt-3 text-sm text-muted">
                <.link
                  navigate={~p"/dashboard/accounts/#{@account.slug}/service-accounts"}
                  class="underline"
                >
                  Manage service accounts
                </.link>
              </p>
            </section>

            <section
              :if={@option == nil}
              id="oauth-consent-permissions"
              class={["border-b border-base-300/40 px-5 py-4", @step != 2 && "max-[721px]:hidden"]}
            >
              <h2
                id="oauth-consent-step-2-title"
                tabindex="-1"
                class="text-xs font-medium uppercase tracking-wide text-base-content/50"
              >
                Permissions
              </h2>
              <ul :if={@scopes != []} class="mt-3 space-y-3">
                <li
                  :for={scope <- @scopes}
                  id={"oauth-consent-permission-#{scope_dom_id(scope)}"}
                  class="flex items-start gap-3"
                >
                  <span class="flex h-7 w-7 shrink-0 items-center justify-center rounded-lg bg-primary/10">
                    <.icon name={scope_icon(scope)} class="size-4 text-primary" />
                  </span>
                  <div class="min-w-0">
                    <p class="text-sm font-semibold text-base-content">{scope_title(scope)}</p>
                    <p class="text-sm text-base-content/60">{scope_description(scope)}</p>
                    <code class="text-xs text-base-content/40">{scope}</code>
                  </div>
                </li>
              </ul>
              <div class={[
                "mt-3 grid gap-1",
                @scopes != [] && "border-t border-base-300/40 pt-4"
              ]}>
                <%!-- Inert, not disabled: a ticked box would turn from gray to green on every load. --%>
                <div :for={choice <- @choices} class="mb-2 grid gap-1">
                  <div
                    id={"oauth-consent-#{choice.field}-control"}
                    inert={!@connected?}
                    phx-hook=".NoSubmitOnEnter"
                  >
                    <.input
                      id={"oauth-consent-#{choice.field}"}
                      field={@form[choice.field]}
                      type="checkbox"
                      class="ui-checkbox shrink-0"
                      label={choice.label}
                      aria-describedby={"oauth-consent-#{choice.field}-description oauth-consent-choice-note"}
                    />
                  </div>
                  <p id={"oauth-consent-#{choice.field}-description"} class="pl-6 text-sm text-muted">
                    {choice.description} <code>{choice.scope}</code>
                  </p>
                </div>
                <p id="oauth-consent-choice-note" class="pl-6 text-sm text-muted">
                  Your choices apply to this sign-in. Leaving a box unticked does not end access
                  this application already has.
                </p>
              </div>
            </section>

            <section
              :if={@option}
              id="oauth-consent-projects"
              class={["border-b border-base-300/40 px-5 py-4", @step != 2 && "max-[721px]:hidden"]}
            >
              <h2
                id="oauth-consent-step-2-title"
                tabindex="-1"
                class="text-xs font-medium uppercase tracking-wide text-base-content/50"
              >
                Projects and permissions
              </h2>
              <p class="mt-1 text-sm text-muted">
                Choose one or more projects. Projects assigned later won't join this connection.
              </p>
              <div
                id="oauth-consent-projects-control"
                class="mt-3 grid gap-3"
                inert={!@connected?}
                phx-hook=".NoSubmitOnEnter"
              >
                <div
                  :for={entry <- @option.projects}
                  id={"oauth-consent-project-#{entry.project.id}"}
                  class="rounded-lg border border-base-300/60 px-3 py-2"
                >
                  <.input
                    id={"oauth-consent-project-#{entry.project.id}-selected"}
                    name={"consent[projects][#{entry.project.id}][selected]"}
                    type="checkbox"
                    checked={Map.has_key?(@picks, entry.project.id)}
                    class="ui-checkbox shrink-0"
                    label={"#{entry.project.name} · #{ServiceAccounts.role_label(entry.role)}"}
                  />
                  <div :if={Map.has_key?(@picks, entry.project.id)} class="mt-1 grid gap-1 pl-6">
                    <.input
                      :for={scope <- entry.offered}
                      id={"oauth-consent-project-#{entry.project.id}-#{scope_dom_id(scope)}"}
                      name={"consent[projects][#{entry.project.id}][#{scope}]"}
                      type="checkbox"
                      checked={scope in @picks[entry.project.id]}
                      class="ui-checkbox shrink-0"
                      label={service_scope_label(scope)}
                    />
                    <p
                      :if={@picks[entry.project.id] == []}
                      id={"oauth-consent-project-#{entry.project.id}-empty"}
                      class="text-sm text-warning"
                      role="status"
                    >
                      Choose a permission or deselect the project.
                    </p>
                  </div>
                </div>
              </div>
            </section>
          </div>

          <aside
            id="oauth-consent-review"
            class={[
              "min-w-0 min-[721px]:sticky min-[721px]:top-0 min-[721px]:self-start",
              @step != 3 && "max-[721px]:hidden"
            ]}
          >
            <section id="oauth-consent-summary" class="border-b border-base-300/40 px-5 py-4">
              <h2
                id="oauth-consent-step-3-title"
                tabindex="-1"
                class="text-xs font-medium uppercase tracking-wide text-base-content/50"
              >
                Access summary
              </h2>
              <dl class="mt-3 space-y-2 text-sm">
                <div id="oauth-consent-acting-as" class="flex flex-wrap justify-between gap-x-4">
                  <dt class="text-base-content/50">Acting as</dt>
                  <dd class="font-medium text-primary">{@actor_name}</dd>
                </div>
                <div id="oauth-consent-approver" class="flex flex-wrap justify-between gap-x-4">
                  <dt class="text-base-content/50">Approver</dt>
                  <dd class="font-medium text-base-content">{@handle}</dd>
                </div>
                <div id="oauth-consent-client" class="flex flex-wrap justify-between gap-x-4">
                  <dt class="text-base-content/50">Application</dt>
                  <dd class="font-medium text-base-content">{@client_name}</dd>
                </div>
              </dl>
              <div :if={@option} id="oauth-consent-selected" class="mt-3">
                <p class="text-xs font-medium uppercase tracking-wide text-base-content/50">
                  Selected projects · {map_size(@picks)}
                </p>
                <ul class="mt-2 space-y-2">
                  <li
                    :for={entry <- @option.projects}
                    :if={Map.has_key?(@picks, entry.project.id)}
                    id={"oauth-consent-selected-#{entry.project.id}"}
                    class="text-sm"
                  >
                    <p class="font-semibold text-base-content">{entry.project.name}</p>
                    <p class="text-muted">{scope_summary(@picks[entry.project.id])}</p>
                    <p class="text-muted">{entry.policy}</p>
                    <p :if={"mcp:decide" in @picks[entry.project.id]} class="text-muted">
                      Approval lets a builder merge once checks pass.
                    </p>
                  </li>
                </ul>
                <p
                  id="oauth-consent-shared"
                  role="note"
                  class="mt-3 rounded-lg bg-warning/10 px-3 py-2 text-sm text-base-content/70"
                >
                  Anything that can use this application's connection acts as {@option.service.name}. On Grok, every bot on the Grok account can use this connection.
                </p>
              </div>
            </section>

            <section id="oauth-consent-details" class="border-b border-base-300/40 px-5 py-4">
              <h2 class="text-xs font-medium uppercase tracking-wide text-base-content/50">
                Connection details
              </h2>
              <dl class="mt-3 space-y-2 text-sm">
                <div id="oauth-consent-account" class="flex flex-wrap justify-between gap-x-4">
                  <dt class="text-base-content/50">Account</dt>
                  <dd class="font-medium text-base-content">{@account.name}</dd>
                </div>
                <div id="oauth-consent-resource" class="flex flex-wrap justify-between gap-x-4">
                  <dt class="text-base-content/50">MCP destination</dt>
                  <dd class="min-w-0 break-all"><code class="text-xs">{@resource}</code></dd>
                </div>
                <div
                  :if={@hostname}
                  id="oauth-consent-hostname"
                  class="flex flex-wrap justify-between gap-x-4"
                >
                  <dt class="text-base-content/50">Sends you back to</dt>
                  <dd class="min-w-0 break-all"><code class="text-xs">{@hostname}</code></dd>
                </div>
              </dl>
            </section>

            <aside
              :if={@loopback_only?}
              id="oauth-consent-loopback-warning"
              class="flex items-start gap-3 border-b border-base-300/40 bg-warning/10 px-5 py-3"
              role="note"
            >
              <.icon name="hero-computer-desktop" class="mt-0.5 size-4 shrink-0 text-warning" />
              <p class="text-sm text-base-content/70">
                This is an application running on this computer. Only allow it if you started it.
              </p>
            </aside>

            <footer id="oauth-consent-actions" class="px-5 py-4">
              <div class="flex items-center justify-end gap-3">
                <.button
                  id="oauth-consent-back-review"
                  type="button"
                  variant="ghost"
                  class="mr-auto min-[721px]:hidden"
                  phx-click="step"
                  phx-value-to="2"
                >
                  Back
                </.button>
                <button
                  id="oauth-consent-deny"
                  type="button"
                  class="rounded-lg px-3.5 py-2 text-sm font-medium text-base-content/70 transition-colors hover:bg-base-200 hover:text-base-content"
                  disabled={!@connected?}
                  phx-click={JS.push("deny", loading: "#oauth-consent-actions button")}
                  phx-disable-with="Denying..."
                >
                  Deny
                </button>
                <.button
                  id="oauth-consent-allow"
                  type="submit"
                  variant="primary"
                  disabled={!@connected? or !@allowed?}
                  phx-disable-with="Allowing..."
                >
                  Allow as {@actor_name} <.icon name="hero-arrow-right-mini" class="size-4" />
                </.button>
              </div>
            </footer>
          </aside>

          <nav
            :if={@step != 3}
            id="oauth-consent-wizard"
            aria-label="Consent steps"
            class="flex items-center gap-3 px-5 py-4 min-[721px]:hidden"
          >
            <button
              id="oauth-consent-wizard-deny"
              type="button"
              class="rounded-lg px-3.5 py-2 text-sm font-medium text-base-content/70 transition-colors hover:bg-base-200 hover:text-base-content"
              disabled={!@connected?}
              phx-click="deny"
            >
              Deny
            </button>
            <.button
              :if={@step == 2 and @services != []}
              id="oauth-consent-back"
              type="button"
              variant="ghost"
              class="ml-auto"
              phx-click="step"
              phx-value-to="1"
            >
              Back
            </.button>
            <.button
              id="oauth-consent-continue"
              type="button"
              variant="primary"
              class={@step == first_step(@services) && "ml-auto"}
              disabled={!@connected? or (@step == 2 and !@allowed?)}
              phx-click="step"
              phx-value-to={@step + 1}
            >
              Continue
            </.button>
          </nav>
        </.form>
      </article>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".StepFocus">
        // A step change hides the control that had focus, so the server
        // sends the new step's heading to focus once the page is patched.
        export default {
          mounted() {
            this.handleEvent("consent:focus", ({to}) => requestAnimationFrame(() => {
              const el = document.querySelector(to);
              if (el) el.focus();
            }));
          }
        }
      </script>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".NoSubmitOnEnter">
        // Enter in a form's checkbox submits the form, which here would allow
        // the request while the member is still choosing. Space toggles it.
        export default {
          mounted() {
            this.el.addEventListener("keydown", (event) => {
              if (event.key === "Enter") event.preventDefault();
            });
          }
        }
      </script>
    </Layouts.app>
    """
  end

  defp step_title(1), do: "Choose an identity"
  defp step_title(2), do: "Choose permissions"
  defp step_title(3), do: "Review access"

  @impl true
  def handle_event("choose", params, socket),
    do: {:noreply, socket |> assign_actor(params) |> assign_chosen(chosen(params))}

  def handle_event("step", %{"to" => to}, socket) do
    %{step: current, services: services} = socket.assigns

    step =
      case Integer.parse(to) do
        {n, ""} when n in 1..3 -> max(n, first_step(services))
        _other -> current
      end

    # Review needs a choice that can be allowed.
    step = if step == 3 and not allowed?(socket.assigns), do: 2, else: step
    socket = assign(socket, step: step)

    if step == current,
      do: {:noreply, socket},
      else:
        {:noreply,
         push_event(socket, "consent:focus", %{to: "#oauth-consent-step-#{step}-title"})}
  end

  # The submitted form carries the boxes as the member saw them.
  def handle_event("allow", params, socket) do
    socket = socket |> assign_actor(params) |> assign_chosen(chosen(params))
    %{account: account, granted: granted, query: query} = socket.assigns
    user = socket.assigns.current_scope.user

    cond do
      not allowed?(socket.assigns) ->
        {:noreply, socket}

      not (AccountContext.full_member?(user, account) and Oauth.valid_resource?(query["resource"])) ->
        {:noreply, redirect(socket, to: ~p"/")}

      socket.assigns.actor != "self" ->
        {:noreply,
         redirect(socket,
           to: "/oauth/authorize?" <> URI.encode_query(service_query(socket, user))
         )}

      true ->
        Consent.grant!(
          user,
          query["client_id"],
          granted,
          query["resource"],
          socket.assigns.identity_basis
        )

        {:noreply,
         redirect(socket, to: "/oauth/authorize?" <> URI.encode_query(authorize_query(socket)))}
    end
  end

  def handle_event("deny", _params, socket) do
    query = socket.assigns.query
    redirect_uri = socket.assigns.original_redirect || query["redirect_uri"]
    client = socket.assigns.client

    if Oauth.redirect_matches_client?(client, redirect_uri) do
      {:noreply, redirect(socket, external: access_denied_url(redirect_uri, query["state"]))}
    else
      {:noreply, redirect(socket, to: ~p"/")}
    end
  end

  # Changing who acts starts the project choice over; otherwise each
  # project keeps its boxes, and one just chosen starts with read (and
  # write where offered) ticked.
  defp assign_actor(socket, params) do
    %{actor: actor, services: services, picks: picks} = socket.assigns
    wanted = get_in(params, ["consent", "actor"]) || actor

    wanted =
      if wanted == "self" or Enum.any?(services, &(&1.service.id == wanted)),
        do: wanted,
        else: actor

    if wanted != actor do
      assign(socket, actor: wanted, picks: %{})
    else
      case service(socket.assigns) do
        nil ->
          socket

        option ->
          assign(socket,
            picks: picks(option, picks, get_in(params, ["consent", "projects"]) || %{})
          )
      end
    end
  end

  defp picks(option, previous, sent) do
    for entry <- option.projects,
        id = entry.project.id,
        get_in(sent, [id, "selected"]) == "true",
        into: %{} do
      case Map.fetch(previous, id) do
        {:ok, _scopes} -> {id, Enum.filter(entry.offered, &(get_in(sent, [id, &1]) == "true"))}
        :error -> {id, entry.preselected}
      end
    end
  end

  defp chosen(params) do
    for %{scope: scope, field: field} <- @choices,
        get_in(params, ["consent", to_string(field)]) == "true",
        do: scope
  end

  defp authorize_query(socket) do
    %{consent_nonce: nonce, granted: granted, query: query} = socket.assigns

    query =
      Map.merge(query, %{
        "consent_ok" =>
          ConsentChoice.sign(nonce, granted, Oauth.requested_scopes(query["scope"])),
        "scope" => Enum.join(granted, " ")
      })

    with_original_redirect(query, socket)
  end

  # The choice is bound to this request's client, resource and person.
  defp service_query(socket, user) do
    %{consent_nonce: nonce, picks: picks, query: query, actor: actor} = socket.assigns
    scopes = service_scopes(picks)

    binding = %{
      "service" => actor,
      "projects" => picks,
      "client_id" => query["client_id"],
      "resource" => query["resource"],
      "user_id" => user.id
    }

    query
    |> Map.merge(%{
      "consent_ok" =>
        ConsentChoice.sign_service(nonce, scopes, socket.assigns.requested, binding),
      "scope" => Enum.join(scopes, " ")
    })
    |> with_original_redirect(socket)
  end

  defp with_original_redirect(query, socket) do
    case socket.assigns.original_redirect do
      uri when is_binary(uri) -> Map.put(query, "redirect_uri", uri)
      _ -> query
    end
  end

  defp service_scope_label("mcp:read"), do: "Read project data"
  defp service_scope_label("mcp:write"), do: "Write reviews and update change requests"
  defp service_scope_label("mcp:decide"), do: "Make decisions within the review policy"
  defp service_scope_label("mcp:webhooks"), do: "Manage its own webhooks"
  defp service_scope_label(scope), do: scope

  defp scope_summary(scopes) do
    Enum.map_join(scopes, " · ", fn
      "mcp:read" -> "Read"
      "mcp:write" -> "Write"
      "mcp:decide" -> "Decide"
      "mcp:webhooks" -> "Webhooks"
      other -> other
    end)
  end

  defp scope_dom_id(scope) when is_binary(scope), do: String.replace(scope, ":", "-")

  defp scope_title("mcp:read"), do: "Read projects, changes, change requests and runs"
  defp scope_title("mcp:write"), do: "Change change requests and reviews"
  defp scope_title(scope), do: scope

  defp scope_description("mcp:read"),
    do:
      "Read this account's projects, stored changes and their files, change requests, reviews, review policies, builders' questions and workflow runs, and its verify runs with their evidence files."

  defp scope_description("mcp:write"),
    do:
      "Answer review items, mark review tasks done, and mark ready, close or reopen this account's change requests."

  defp scope_description(_), do: "Requested OAuth scope"

  defp scope_icon("mcp:write"), do: "hero-play"
  defp scope_icon(_scope), do: "hero-eye"

  defp redirect_hostname(uri) when is_binary(uri) do
    case URI.parse(uri) do
      %URI{host: host, port: port} when is_binary(host) and host != "" ->
        if is_integer(port), do: "#{host}:#{port}", else: host

      _ ->
        nil
    end
  end

  defp redirect_hostname(_), do: nil

  defp access_denied_url(redirect_uri, state) when is_binary(redirect_uri) do
    params = %{"error" => "access_denied"}

    params =
      if is_binary(state) and state != "", do: Map.put(params, "state", state), else: params

    uri = URI.parse(redirect_uri)
    extra = URI.encode_query(params)

    query =
      case uri.query do
        nil -> extra
        existing -> existing <> "&" <> extra
      end

    URI.to_string(%{uri | query: query})
  end
end
