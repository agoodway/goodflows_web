defmodule GoodFlowsWeb.Oauth.ConsentLive do
  @moduledoc """
  Consent screen for an account MCP OAuth client. Not an account picker.

  The member allows the scopes the client asked for as a whole, except
  `Oauth.choice_scopes/0`: each of those is a checkbox for every client,
  whether it asked or not. A box starts ticked when the client asked for its
  scope, or when the member granted it the last time they allowed this client
  for this account.
  The shared local client gets no such memory, because any program on a
  computer can use it.

  What was allowed goes back to the authorize endpoint as a signed
  `GoodFlowsWeb.Oauth.ConsentChoice`, the only thing that endpoint trusts.
  The returned query's `scope` names the same scopes for a node of the
  previous release, which reads only that: during a rolling deploy it then
  honors an unticked box and refuses a ticked one instead of dropping it.

  The controls take no input until the page is connected. Before that, a
  changed box would be reset when the page connects, and Allow would send
  the form as a plain GET.
  """

  use GoodFlowsWeb, :live_view

  alias GoodFlows.AccountContext
  alias GoodFlows.Oauth
  alias GoodFlows.Oauth.Consent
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

    chosen = Enum.filter(Oauth.choice_scopes(), &(&1 in requested or &1 in remembered))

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
      scopes: requested -- Oauth.choice_scopes(),
      choices: @choices,
      loopback_only?: uris != [] and Enum.all?(uris, &Oauth.loopback_http?/1)
    )
    |> assign_chosen(chosen)
  end

  # The scopes to grant follow from the boxes; the form shows their state.
  defp assign_chosen(socket, chosen) do
    fields = Map.new(@choices, &{to_string(&1.field), &1.scope in chosen})
    assign(socket, form: to_form(fields, as: :consent), granted: socket.assigns.scopes ++ chosen)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <article
        id="oauth-consent"
        class="rounded-xl border border-base-300/60 bg-base-100"
        aria-labelledby="oauth-consent-title"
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
        </header>

        <.form
          for={@form}
          id="oauth-consent-form"
          class={!@connected? && "consent-connecting"}
          autocomplete="off"
          phx-change="choose"
          phx-submit={JS.push("allow", loading: "#oauth-consent-actions button")}
        >
          <section id="oauth-consent-permissions" class="border-b border-base-300/40 px-5 py-4">
            <h2 class="text-xs font-medium uppercase tracking-wide text-base-content/50">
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
            <div :if={!@connected?} id="oauth-consent-connecting" role="status">
              <p class="pb-3 text-sm text-muted">
                This page is not connected to GoodFlows yet, so you cannot answer here. Reload it.
                If that does not help, check that your browser runs JavaScript for this site.
                Nothing is allowed until you choose Allow access.
              </p>
            </div>
            <p id="oauth-consent-nothing" role="status" class="text-sm text-muted">
              <span :if={@granted == []} class="mb-3 block">
                This application asked only for permissions that have a box. Tick at least one to allow it, or deny the request.
              </span>
            </p>
            <div class="flex items-center justify-end gap-3">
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
                disabled={!@connected? or @granted == []}
                phx-disable-with="Allowing..."
              >
                Allow access <.icon name="hero-arrow-right-mini" class="size-4" />
              </.button>
            </div>
          </footer>
        </.form>
      </article>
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

  @impl true
  def handle_event("choose", params, socket),
    do: {:noreply, assign_chosen(socket, chosen(params))}

  # The submitted form carries the boxes as the member saw them.
  def handle_event("allow", params, socket) do
    socket = assign_chosen(socket, chosen(params))
    %{account: account, granted: granted, query: query} = socket.assigns
    user = socket.assigns.current_scope.user

    cond do
      # An empty scope would mean the default ones.
      granted == [] ->
        {:noreply, socket}

      AccountContext.full_member?(user, account) and Oauth.valid_resource?(query["resource"]) ->
        Consent.grant!(
          user,
          query["client_id"],
          granted,
          query["resource"],
          socket.assigns.identity_basis
        )

        {:noreply,
         redirect(socket, to: "/oauth/authorize?" <> URI.encode_query(authorize_query(socket)))}

      true ->
        {:noreply, redirect(socket, to: ~p"/")}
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

    case socket.assigns.original_redirect do
      uri when is_binary(uri) -> Map.put(query, "redirect_uri", uri)
      _ -> query
    end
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
