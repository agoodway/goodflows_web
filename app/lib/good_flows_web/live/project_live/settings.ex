defmodule GoodFlowsWeb.ProjectLive.Settings do
  @moduledoc """
  Project configuration and public page details. Members can inspect the
  saved settings; only account owners and admins can change them, and
  archive an active project behind a confirmation. An archived project's
  settings are read-only for everyone.
  """
  use GoodFlowsWeb, :live_view

  import GoodFlowsWeb.ProjectComponents

  alias GoodFlows.AccountContext
  alias GoodFlows.Projects
  alias GoodFlows.Projects.Project
  alias GoodFlowsWeb.ArchivedProject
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
           ],
           confirm_archive: false
         )
         |> assign_project(project)
         |> ArchivedProject.guard(~w(save))}

      {:error, :not_found} ->
        {:ok, project_not_found(socket)}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-4 lg:space-y-6">
      <.header icon="hero-cog-6-tooth">
        Project settings
        <:subtitle>
          <code class="break-all">{@project.slug}</code>
        </:subtitle>
      </.header>

      <%= if @can_manage? and not @project_archived? do %>
        <.form
          for={@form}
          id="project-settings-form"
          phx-change="validate"
          phx-submit="save"
          class="space-y-4 lg:space-y-6"
        >
          <.panel title="General" icon="hero-folder">
            <div class="grid max-w-5xl gap-4 sm:grid-cols-2">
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
            <div class="max-w-5xl">
              <.public_link :if={@public_url} url={@public_url} />
              <p class="mb-4 text-sm text-muted">
                All fields are optional. Leave a field blank to clear it.
              </p>
              <.input
                field={@form[:name]}
                label="Name"
                placeholder={@project.slug}
                phx-debounce="300"
              />
              <.input field={@form[:description]} label="Description" phx-debounce="300" />
              <div class="mb-4 grid gap-4 sm:grid-cols-2">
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
            </div>
          </.panel>
        </.form>
      <% else %>
        <.panel id="project-settings-read-only" title="Settings" icon="hero-lock-closed">
          <p class="mb-4 text-sm text-muted">
            <%= if @project_archived? do %>
              The project is archived. It must be unarchived before these settings can change.
            <% else %>
              Only account owners and admins can change these settings.
            <% end %>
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

      <.panel
        :if={@can_manage? and not @project_archived?}
        id="archive-project-panel"
        title="Archive"
        icon="hero-archive-box"
      >
        <div class="flex max-w-5xl flex-wrap items-center justify-between gap-3">
          <p class="max-w-prose text-sm text-muted">
            Retire a project nobody works on. It keeps everything it holds and can be unarchived
            from the Archived view of the Projects page.
          </p>
          <.button
            id="archive-project-btn"
            type="button"
            variant="outline"
            size="sm"
            icon="hero-archive-box"
            phx-click="confirm_archive"
          >
            Archive project
          </.button>
        </div>
      </.panel>
    </div>

    <.confirm_dialog
      :if={@confirm_archive}
      id="archive-confirm-modal"
      title="Archive project"
      confirm_label="Archive project"
      on_confirm="archive_project"
      on_cancel="cancel_archive"
    >
      <p class="font-medium">Archive “{@project.slug}”?</p>
      <p class="mt-2 text-muted">
        It leaves the project lists and public pages, and it refuses writes from the dashboard,
        the API, MCP and CI until an owner or admin unarchives it. Everything it holds is kept and
        stays readable.
      </p>
    </.confirm_dialog>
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

  def handle_event("confirm_archive", _params, socket) do
    {:noreply, assign(socket, confirm_archive: socket.assigns.can_manage?)}
  end

  def handle_event("cancel_archive", _params, socket) do
    {:noreply, assign(socket, confirm_archive: false)}
  end

  def handle_event("archive_project", _params, socket) do
    %{current_scope: scope, current_account: account, project: project} = socket.assigns
    socket = assign(socket, confirm_archive: false)

    with true <- AccountContext.admin?(scope.user, account),
         {:ok, archived} <- Projects.archive_project(account, project) do
      {:noreply,
       socket
       |> assign_project(archived)
       |> put_flash(:info, "Project “#{archived.slug}” archived.")}
    else
      false ->
        {:noreply,
         socket
         |> assign(can_manage?: false)
         |> put_flash(
           :error,
           "Only account owners and admins can archive a project. Ask an owner or admin to archive it."
         )}

      {:error, :not_found} ->
        {:noreply, project_not_found(socket)}
    end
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
    # An archived project's public pages answer 404.
    public_url =
      if project.visibility == :public and not Project.archived?(project),
        do: "#{Endpoint.url()}/p/#{socket.assigns.current_account.slug}/#{project.slug}"

    assign(socket,
      project: project,
      project_archived?: Project.archived?(project),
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
