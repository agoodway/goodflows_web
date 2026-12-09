defmodule GoodFlowsWeb.ReleaseLive.Index do
  @moduledoc """
  Lists a project's releases, newest first, 50 per page with Load more,
  drafts included (expired drafts are left out). Each row shows the
  version, the commit, the status and the file count. Every account
  member can view it; it writes nothing. The page reloads 500 ms after a
  project event.
  """
  use GoodFlowsWeb, :live_view

  import GoodFlowsWeb.ChangeRequestComponents, only: [format_time: 1]
  import GoodFlowsWeb.ReleaseComponents

  alias GoodFlows.ProjectEvents
  alias GoodFlows.Projects
  alias GoodFlows.Releases
  alias GoodFlowsWeb.Breadcrumbs

  @page_size 50
  @refresh_ms 500

  @impl true
  def mount(%{"slug" => slug}, _session, socket) do
    account = socket.assigns.current_account

    case Projects.get_project(account, slug) do
      {:ok, project} ->
        if connected?(socket),
          do: Phoenix.PubSub.subscribe(GoodFlows.PubSub, ProjectEvents.topic(project.id))

        {:ok,
         socket
         |> assign(
           page_title: "Releases · #{project.slug}",
           active_nav: :projects,
           project: project,
           breadcrumbs: [
             %{label: "Dashboard", to: ~p"/dashboard/accounts/#{account.slug}"},
             %{label: "Projects", to: ~p"/dashboard/accounts/#{account.slug}/projects"},
             Breadcrumbs.project(account, project),
             %{label: "Releases"}
           ],
           refresh_scheduled: false
         )
         |> stream_configure(:releases, dom_id: &"releases-row-#{&1.id}")
         |> load_rows(@page_size)}

      {:error, :not_found} ->
        {:ok,
         socket
         |> put_flash(:error, "Project #{slug} not found. Pick a project of this account.")
         |> push_navigate(to: ~p"/dashboard/accounts/#{account.slug}/projects")}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="mx-auto max-w-5xl space-y-4 lg:space-y-6">
      <.header icon="hero-archive-box">
        Releases
        <:subtitle>
          Versioned releases of <code>{@project.slug}</code>, with their notes and files.
        </:subtitle>
      </.header>

      <.table id="releases" rows={@streams.releases} empty={@row_count == 0}>
        <:col :let={{_id, release}} label="Version">
          <.link
            id={"release-link-#{release.id}"}
            navigate={show_path(@current_account, @project, release.version)}
            class="block break-all font-mono text-sm font-medium hover:underline"
          >
            {release.version}
          </.link>
        </:col>
        <:col :let={{_id, release}} label="Commit" class="font-mono text-xs">
          <span id={"release-commit-#{release.id}"} title={release.commit}>
            {String.slice(release.commit, 0, 12)}
          </span>
        </:col>
        <:col :let={{_id, release}} label="Status">
          <span id={"release-status-#{release.id}"}>
            <.release_status_badge status={release.status} />
          </span>
        </:col>
        <:col :let={{_id, release}} label="Files" class="font-mono text-xs">
          <span id={"release-file-count-#{release.id}"}>{release.file_count}</span>
        </:col>
        <:col :let={{_id, release}} label="Published" class="font-mono text-xs text-muted">
          <span id={"release-published-#{release.id}"}>
            {format_time(release.published_at) || "—"}
          </span>
        </:col>
        <:empty_state>
          <.empty_state id="releases-empty" icon="hero-archive-box" title="No releases yet">
            Create a release with <code>POST /api/v1/projects/{@project.slug}/releases</code>
            and a private API key, upload its files, then publish it.
            <:actions>
              <.button
                id="releases-empty-api-keys"
                variant="outline"
                navigate={~p"/dashboard/accounts/#{@current_account.slug}/api-keys"}
              >
                API keys
              </.button>
            </:actions>
          </.empty_state>
        </:empty_state>
      </.table>

      <div :if={@next_cursor} class="flex justify-center">
        <.button
          id="load-more"
          variant="outline"
          size="sm"
          phx-click="load_more"
          phx-disable-with="Loading…"
        >
          Load more
        </.button>
      </div>
    </div>
    """
  end

  @impl true
  def handle_event("load_more", _params, %{assigns: %{next_cursor: nil}} = socket),
    do: {:noreply, socket}

  def handle_event("load_more", _params, socket) do
    {:ok, page} =
      Releases.list(socket.assigns.project, %{
        "limit" => @page_size,
        "cursor" => socket.assigns.next_cursor
      })

    {:noreply,
     socket
     |> assign(
       row_count: socket.assigns.row_count + length(page.releases),
       next_cursor: page.next_cursor
     )
     |> stream(:releases, page.releases)}
  end

  @impl true
  def handle_info({:project_event, _project_id}, %{assigns: %{refresh_scheduled: true}} = socket),
    do: {:noreply, socket}

  def handle_info({:project_event, _project_id}, socket) do
    Process.send_after(self(), :refresh, @refresh_ms)
    {:noreply, assign(socket, refresh_scheduled: true)}
  end

  def handle_info(:refresh, socket) do
    socket = assign(socket, refresh_scheduled: false)
    {:noreply, load_rows(socket, min(max(socket.assigns.row_count, @page_size), 200))}
  end

  defp load_rows(socket, count) do
    {:ok, page} = Releases.list(socket.assigns.project, %{"limit" => count})

    socket
    |> assign(row_count: length(page.releases), next_cursor: page.next_cursor)
    |> stream(:releases, page.releases, reset: true)
  end

  defp show_path(account, project, version),
    do: ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/releases/#{version}"
end
