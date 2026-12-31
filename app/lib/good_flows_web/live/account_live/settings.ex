defmodule GoodFlowsWeb.AccountLive.Settings do
  @moduledoc """
  The account's slug and the former slugs that still lead to it. Members can
  see both; only owners can rename the account.
  """
  use GoodFlowsWeb, :live_view

  alias GoodFlows.AccountContext
  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.Account
  alias GoodFlowsWeb.Endpoint

  @impl true
  def mount(_params, _session, socket) do
    %{current_scope: scope, current_account: account} = socket.assigns

    {:ok,
     assign(socket,
       page_title: "Account settings",
       active_nav: :account_settings,
       breadcrumbs: [
         %{label: "Dashboard", to: ~p"/dashboard/accounts/#{account.slug}"},
         %{label: "Account settings"}
       ],
       owner?: AccountContext.owner?(scope.user, account),
       public_url: "#{Endpoint.url()}/p/#{account.slug}",
       former_slugs: Accounts.list_former_slugs(account),
       max_former_slugs: Accounts.max_former_slugs(),
       form: to_form(Account.slug_changeset(account, %{}))
     )}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-4 lg:space-y-6">
      <.header icon="hero-building-office">
        Account settings
        <:subtitle>{@current_account.name}</:subtitle>
      </.header>

      <.panel title="Account slug" icon="hero-link">
        <p class="mb-4 text-sm text-muted">
          The slug names this account in its URLs, such as <code class="break-words">{@public_url}</code>.
        </p>

        <.form
          :if={@owner?}
          for={@form}
          id="account-slug-form"
          class="max-w-5xl"
          phx-change="validate"
          phx-submit="save"
        >
          <.input
            field={@form[:slug]}
            label="Slug"
            autocomplete="off"
            autocapitalize="none"
            spellcheck="false"
            maxlength="64"
            hint="Use lowercase letters, numbers, and dashes."
            phx-debounce="300"
            required
          />
          <.notice kind="info">
            After a rename, the old slug keeps working and stays reserved for this account.
            An account can hold {@max_former_slugs} old slugs. After that, you can only
            switch back to one of them.
          </.notice>
          <.form_actions>
            <.button type="submit" variant="primary" phx-disable-with="Renaming…">
              Rename account
            </.button>
          </.form_actions>
        </.form>

        <div :if={!@owner?} id="account-slug-read-only">
          <p class="mb-4 text-sm text-muted">Only account owners can change the slug.</p>
          <.list>
            <:item title="Slug"><code>{@current_account.slug}</code></:item>
          </.list>
        </div>
      </.panel>

      <.panel
        id="former-slugs"
        title={"Old slugs (#{length(@former_slugs)} of #{@max_former_slugs})"}
        icon="hero-clock"
      >
        <p :if={@former_slugs == []} class="text-sm text-muted">
          This account has not been renamed.
        </p>
        <ul :if={@former_slugs != []} class="flex flex-wrap gap-2">
          <li :for={slug <- @former_slugs}>
            <.tag>{slug}</.tag>
          </li>
        </ul>
      </.panel>
    </div>
    """
  end

  @impl true
  def handle_event("validate", %{"account" => params}, socket) do
    changeset = Account.slug_changeset(socket.assigns.current_account, params)
    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"account" => params}, socket) do
    %{current_scope: scope, current_account: account} = socket.assigns

    with true <- AccountContext.owner?(scope.user, account),
         {:ok, renamed} <- Accounts.rename_account(account, params["slug"]) do
      {:noreply,
       socket
       |> put_flash(:info, "Account slug saved.")
       |> push_navigate(to: ~p"/dashboard/accounts/#{renamed.slug}/settings")}
    else
      false ->
        {:noreply,
         socket
         |> assign(owner?: false)
         |> put_flash(:error, "Only account owners can change the slug. Ask an owner to do it.")}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end
end
