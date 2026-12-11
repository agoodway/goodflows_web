defmodule GoodFlowsWeb.ProjectLive.Settings do
  @moduledoc """
  Project configuration and public page details. Members can inspect the
  saved settings; only account owners and admins can change them.
  """
  use GoodFlowsWeb, :live_view

  import GoodFlowsWeb.ProjectComponents

  alias GoodFlows.AccountContext
  alias GoodFlows.Projects
  alias GoodFlows.Projects.Project
  alias GoodFlowsWeb.Breadcrumbs
  alias GoodFlowsWeb.Endpoint

  @optional_fields ~w(name description homepage_url repository_url install_command)

  @impl true
  def mount(%{"slug" => slug}, _session, socket) do
    %{current_scope: scope, current_account: account} = socket.assigns

    case Projects.get_project(account, slug) do
      {:ok, project} ->
        {:ok,
         socket
         |> assign(
           page_title: "Project settings · #{project.slug}",
           active_nav: :projects,
           can_manage?: AccountContext.admin?(scope.user, account),
           breadcrumbs: [
             %{label: "Dashboard", to: ~p"/dashboard/accounts/#{account.slug}"},
             %{label: "Projects", to: ~p"/dashboard/accounts/#{account.slug}/projects"},
             Breadcrumbs.project(account, project),
             %{label: "Settings"}
           ]
         )
         |> assign_project(project)}

      {:error, :not_found} ->
        {:ok, project_not_found(socket)}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="mx-auto max-w-5xl space-y-4 lg:space-y-6">
      <.header icon="hero-cog-6-tooth">
        Project settings
        <:subtitle>
          <code class="break-all">{@project.slug}</code>
        </:subtitle>
      </.header>

      <%= if @can_manage? do %>
        <.form
          for={@form}
          id="project-settings-form"
          phx-change="validate"
          phx-submit="save"
          class="space-y-4 lg:space-y-6"
        >
          <.panel title="General" icon="hero-folder">
            <div class="grid gap-x-4 sm:grid-cols-2 sm:-mb-4">
              <.default_branch_input field={@form[:default_branch]} />
              <.input
                field={@form[:visibility]}
                type="select"
                label="Visibility"
                options={[{"Private", :private}, {"Public", :public}]}
                hint="Anyone can view a public project's details and download its published releases."
              />
            </div>
          </.panel>

          <.panel title="Public page" icon="hero-globe-alt">
            <.public_link :if={@public_url} url={@public_url} />
            <p class="mb-4 text-sm text-muted">
              All fields are optional. Leave a field blank to clear it.
            </p>
            <.input field={@form[:name]} label="Name" placeholder={@project.slug} phx-debounce="300" />
            <.input field={@form[:description]} label="Description" phx-debounce="300" />
            <div class="grid gap-x-4 sm:grid-cols-2">
              <.input
                field={@form[:homepage_url]}
                label="Homepage URL"
                placeholder="https://example.com"
                phx-debounce="300"
              />
              <.input
                field={@form[:repository_url]}
                label="Repository URL"
                placeholder="https://github.com/org/project"
                phx-debounce="300"
              />
            </div>
            <.input
              field={@form[:install_command]}
              label="Install command"
              spellcheck="false"
              phx-debounce="300"
            />
            <.form_actions>
              <.button
                id="save-project-settings"
                type="submit"
                variant="primary"
                phx-disable-with="Saving…"
              >
                Save changes
              </.button>
            </.form_actions>
          </.panel>
        </.form>
      <% else %>
        <.panel id="project-settings-read-only" title="Settings" icon="hero-lock-closed">
          <p class="mb-4 text-sm text-muted">
            Only account owners and admins can change these settings.
          </p>
          <.public_link :if={@public_url} url={@public_url} />
          <.list>
            <:item title="Default branch">
              <.tag>{@project.default_branch}</.tag>
            </:item>
            <:item title="Visibility"><.visibility_badge visibility={@project.visibility} /></:item>
            <:item title="Name">{@project.name || "Not set"}</:item>
            <:item title="Description">{@project.description || "Not set"}</:item>
            <:item title="Homepage URL">{@project.homepage_url || "Not set"}</:item>
            <:item title="Repository URL">{@project.repository_url || "Not set"}</:item>
            <:item title="Install command">
              <code>{@project.install_command || "Not set"}</code>
            </:item>
          </.list>
        </.panel>
      <% end %>
    </div>
    """
  end

  attr :url, :string, required: true

  defp public_link(assigns) do
    ~H"""
    <div class="mb-4 flex items-center gap-2 text-sm">
      <span class="min-w-0 break-all font-mono">
        <.text_link id="public-project-url" href={@url}>{@url}</.text_link>
      </span>
      <.copy_button id="copy-public-url" value={@url} label="Copy public URL" />
    </div>
    """
  end

  @impl true
  def handle_event("validate", %{"project" => params}, socket) do
    changeset = Project.update_changeset(socket.assigns.project, settings(params))
    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"project" => params}, socket) do
    %{current_scope: scope, current_account: account, project: project} = socket.assigns

    with true <- AccountContext.admin?(scope.user, account),
         {:ok, updated} <- Projects.save_settings(account, project, settings(params)) do
      {:noreply, socket |> assign_project(updated) |> put_flash(:info, "Project settings saved.")}
    else
      false ->
        {:noreply,
         socket
         |> assign(can_manage?: false)
         |> put_flash(
           :error,
           "Only account owners and admins can change project settings. Ask an owner or admin to make this change."
         )}

      {:error, :not_found} ->
        {:noreply, project_not_found(socket)}

      {:error, {:stale, current}} ->
        {:noreply,
         socket
         |> assign_project(current)
         |> put_flash(
           :error,
           "Settings changed since you opened this page. Review the current visibility and reapply your edits."
         )}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp settings(params) do
    Map.new(params, fn
      {field, value} when field in @optional_fields and is_binary(value) ->
        {field, if(String.trim(value) == "", do: nil, else: value)}

      pair ->
        pair
    end)
  end

  defp assign_project(socket, project) do
    public_url =
      if project.visibility == :public,
        do: "#{Endpoint.url()}/p/#{socket.assigns.current_account.slug}/#{project.slug}"

    assign(socket,
      project: project,
      public_url: public_url,
      form: to_form(Project.update_changeset(project, %{}))
    )
  end

  defp project_not_found(socket) do
    socket
    |> put_flash(:error, "Project not found. Choose another project.")
    |> push_navigate(to: ~p"/dashboard/accounts/#{socket.assigns.current_account.slug}/projects")
  end
end
