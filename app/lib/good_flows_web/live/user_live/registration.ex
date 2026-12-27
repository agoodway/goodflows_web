defmodule GoodFlowsWeb.UserLive.Registration do
  @moduledoc "Registration with an email and an account slug. Sends a magic link."
  use GoodFlowsWeb, :live_view

  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.{Account, User}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="mx-auto max-w-sm space-y-4">
        <.header>
          Register for an account
          <:subtitle>
            Already registered? <.text_link navigate={~p"/users/log-in"}>Log in</.text_link>
            to your account now.
          </:subtitle>
        </.header>

        <.panel title="Your account" icon="hero-user-plus">
          <.form for={@form} id="registration_form" phx-submit="save" phx-change="validate">
            <.input
              field={@form[:email]}
              type="email"
              label="Email"
              autocomplete="username"
              spellcheck="false"
              required
              phx-mounted={JS.focus()}
            />
            <.input
              field={@account_form[:slug]}
              label="Account slug"
              placeholder="acme"
              autocomplete="off"
              autocapitalize="none"
              spellcheck="false"
              maxlength="64"
              hint="Names your account in its URLs, including public project pages. Use lowercase letters, numbers, and dashes."
              required
            />

            <.button variant="primary" class="w-full" phx-disable-with="Creating account...">
              Create an account
            </.button>
          </.form>
        </.panel>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, %{assigns: %{current_scope: %{user: user}}} = socket)
      when not is_nil(user) do
    {:ok, redirect(socket, to: GoodFlowsWeb.UserAuth.signed_in_path(socket))}
  end

  def mount(_params, _session, socket) do
    changeset = Accounts.change_user_email(%User{}, %{}, validate_unique: false)

    {:ok,
     socket
     |> assign_form(changeset)
     |> assign_account_form(Account.slug_changeset(%Account{}, %{}))}
  end

  @impl true
  def handle_event("save", %{"user" => user_params, "account" => account_params}, socket) do
    case Accounts.register_user(user_params, account_params["slug"]) do
      {:ok, user} ->
        {:ok, _} =
          Accounts.deliver_login_instructions(
            user,
            &url(~p"/users/log-in/#{&1}")
          )

        {:noreply,
         socket
         |> put_flash(
           :info,
           "An email was sent to #{user.email}, please access it to confirm your account."
         )
         |> push_navigate(to: ~p"/users/log-in")}

      # Only one of the two fields was refused; the other keeps what was typed.
      {:error, %Ecto.Changeset{data: %Account{}} = changeset} ->
        {:noreply,
         socket |> validate(user_params, account_params) |> assign_account_form(changeset)}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, socket |> validate(user_params, account_params) |> assign_form(changeset)}
    end
  end

  def handle_event("validate", %{"user" => user_params, "account" => account_params}, socket) do
    {:noreply, validate(socket, user_params, account_params)}
  end

  defp validate(socket, user_params, account_params) do
    changeset = Accounts.change_user_email(%User{}, user_params, validate_unique: false)
    account_changeset = Account.slug_changeset(%Account{}, account_params)

    socket
    |> assign_form(Map.put(changeset, :action, :validate))
    |> assign_account_form(Map.put(account_changeset, :action, :validate))
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    form = to_form(changeset, as: "user")
    assign(socket, form: form)
  end

  defp assign_account_form(socket, changeset) do
    assign(socket, account_form: to_form(changeset, as: "account"))
  end
end
