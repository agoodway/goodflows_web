defmodule GoodFlowsWeb.ReleaseLive.Show do
  @moduledoc """
  One release of a project: its version, commit and status, its notes
  rendered as Markdown (`GoodFlowsWeb.ScenarioMarkdown` with only
  `http:`, `https:` and `mailto:` links), and its files with size and
  SHA-256. A published release has a download link per file, which goes
  to `GoodFlowsWeb.ReleaseFileController`; the page itself never holds a
  presigned URL. The Deployments card lists every deployment of the
  release, newest first, with its environment, the caller's `external_id`
  when it has one, status and start and finish times. Every account member
  can view it; it writes nothing.
  An unknown version or expired draft goes back to the Releases page.
  """
  use GoodFlowsWeb, :live_view

  import GoodFlowsWeb.ChangeRequestComponents, only: [format_time: 1]
  import GoodFlowsWeb.ReleaseComponents

  alias GoodFlows.Deployments
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Projects
  alias GoodFlows.Releases
  alias GoodFlowsWeb.Breadcrumbs
  alias GoodFlowsWeb.ScenarioMarkdown

  @refresh_ms 500

  @impl true
  def mount(%{"slug" => slug, "version" => version}, _session, socket) do
    account = socket.assigns.current_account

    with {:project, {:ok, project}} <- {:project, Projects.get_project(account, slug)},
         {:ok, release} <- Releases.get(project, version) do
      if connected?(socket),
        do: Phoenix.PubSub.subscribe(GoodFlows.PubSub, ProjectEvents.topic(project.id))

      {:ok,
       assign(socket,
         page_title: "#{release.version} · #{project.slug}",
         active_nav: :projects,
         project: project,
         release: release,
         deployments: Deployments.for_release(release),
         breadcrumbs: [
           %{label: "Dashboard", to: ~p"/dashboard/accounts/#{account.slug}"},
           %{label: "Projects", to: ~p"/dashboard/accounts/#{account.slug}/projects"},
           Breadcrumbs.project(account, project),
           %{label: "Releases", to: list_path(account, project.slug)},
           %{label: release.version}
         ],
         refresh_scheduled: false
       )}
    else
      {:project, {:error, :not_found}} ->
        {:ok,
         socket
         |> put_flash(:error, "Project #{slug} not found. Pick a project of this account.")
         |> push_navigate(to: ~p"/dashboard/accounts/#{account.slug}/projects")}

      {:error, :not_found} ->
        {:ok,
         socket
         |> put_flash(:error, "Release #{version} not found. Pick a release of this project.")
         |> push_navigate(to: list_path(account, slug))}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="mx-auto max-w-5xl space-y-4 lg:space-y-6">
      <.header icon="hero-archive-box">
        <span id="release-version" class="font-mono">{@release.version}</span>
        <:subtitle>
          Commit <code id="release-commit" class="break-all">{@release.commit}</code>
        </:subtitle>
        <:actions>
          <span id="release-status"><.release_status_badge status={@release.status} /></span>
        </:actions>
      </.header>

      <.panel id="release-details" title="Details" icon="hero-information-circle">
        <.list>
          <:item title="Created">
            <span class="font-mono text-xs">{format_time(@release.inserted_at)}</span>
          </:item>
          <:item title="Published">
            <span id="release-published-at" class="font-mono text-xs">
              {format_time(@release.published_at) || "Not yet: this release is a draft"}
            </span>
          </:item>
        </.list>
      </.panel>

      <.panel id="release-notes-card" title="Notes" icon="hero-document-text">
        <p :if={@release.notes == ""} id="release-notes-empty" class="text-sm text-muted">
          This release has no notes.
        </p>
        <div :if={@release.notes != ""} id="release-notes" class="scenario-markdown">
          {ScenarioMarkdown.to_html(@release.notes, only_scheme_links: true)}
        </div>
      </.panel>

      <.panel id="release-files-card" title="Files" icon="hero-paper-clip">
        <p :if={@release.status == "draft"} id="release-draft-note" class="mb-3 text-sm text-muted">
          Files download once the release is published.
        </p>
        <.table id="release-files" rows={@release.files} empty={@release.files == []}>
          <:col :let={f} label="Name">
            <span id={"release-file-#{f.id}"} class="break-all font-mono text-sm">{f.name}</span>
          </:col>
          <:col :let={f} label="Size (bytes)" class="font-mono text-xs">
            <span id={"release-file-size-#{f.id}"}>{format_bytes(f.size)}</span>
          </:col>
          <:col :let={f} label="SHA-256" class="font-mono text-xs">
            <span id={"release-file-sha256-#{f.id}"} class="break-all">{f.sha256}</span>
          </:col>
          <:col :let={f} label="Download">
            <.text_link
              :if={@release.status == "published"}
              id={"release-file-download-#{f.id}"}
              href={file_path(@current_account, @project, @release, f)}
              aria-label={"Download #{f.name}"}
            >
              Download
            </.text_link>
            <span :if={@release.status != "published"} class="text-xs text-muted">—</span>
          </:col>
          <:empty_state>
            <p id="release-files-empty" class="text-sm text-muted">This release has no files.</p>
          </:empty_state>
        </.table>
      </.panel>

      <.panel id="release-deployments-card" title="Deployments" icon="hero-rocket-launch">
        <.table id="release-deployments" rows={@deployments} empty={@deployments == []}>
          <:col :let={d} label="Environment">
            <div class="min-w-0 max-md:text-right">
              <span id={"deployment-environment-#{d.id}"} class="break-all font-mono text-sm">
                {d.environment}
              </span>
              <p :if={d.external_id} class="mt-1 text-xs text-muted">
                External ID
                <span id={"deployment-external-id-#{d.id}"} class="break-all font-mono">{d.external_id}</span>
              </p>
            </div>
          </:col>
          <:col :let={d} label="Status">
            <span id={"deployment-status-#{d.id}"}>
              <.deployment_status_badge status={d.status} />
            </span>
          </:col>
          <:col :let={d} label="Started" class="font-mono text-xs">
            <span id={"deployment-time-#{d.id}"}>{format_time(d.started_at)}</span>
          </:col>
          <:col :let={d} label="Finished" class="font-mono text-xs">
            <span id={"deployment-finished-at-#{d.id}"}>{format_time(d.finished_at) || "—"}</span>
          </:col>
          <:empty_state>
            <p id="release-deployments-empty" class="text-sm text-muted">
              This release has not been deployed.
            </p>
          </:empty_state>
        </.table>
      </.panel>
    </div>
    """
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

    case Releases.get(socket.assigns.project, socket.assigns.release.version) do
      {:ok, release} ->
        {:noreply,
         assign(socket, release: release, deployments: Deployments.for_release(release))}

      {:error, :not_found} ->
        %{current_account: account, project: project} = socket.assigns

        {:noreply,
         socket
         |> put_flash(:error, "Release #{socket.assigns.release.version} was deleted.")
         |> push_navigate(to: list_path(account, project.slug))}
    end
  end

  defp list_path(account, slug),
    do: ~p"/dashboard/accounts/#{account.slug}/projects/#{slug}/releases"

  defp file_path(account, project, release, file),
    do:
      ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/releases/#{release.version}/files/#{file.name}"
end
