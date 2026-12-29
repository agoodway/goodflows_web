defmodule GoodFlowsWeb.StoredChangeLive.Show do
  @moduledoc """
  One stored goodflows change: its latest version, or `?version=N`. Every
  account member can view it and, through
  `GoodFlowsWeb.StoredChangeLive.Actions`, move it with Move to (only the
  moves the server would allow, abandon and restore among them), approve
  it with Approve, order it in its column with Move up and Move down (not
  in Done), and edit its title, description, assignee, priority and tags. A page
  showing a version other than the latest offers no Approve and links to
  the latest version instead.

  The Change panel shows the change's title, as escaped text, its state,
  its assignee's email or Unassigned, its priority, its tags in their
  colors with literal names, and the approval that stands: the
  `approved_version`, the member who made the approving move and its time
  (`GoodFlows.StoredChanges.approval/1`), or that no approval stands. The
  Description panel shows the change's description as escaped text with its
  line breaks, and is left out when there is none. A
  change with no version says it has no content yet and shows those panels,
  its change requests and its History panel, and no file panel.

  The Version panel shows whether the version is archived and approved, and shows the version's own fields, each null as not
  given, except its `links`: a Tickets row of tags and a Threads row of
  links, each left out when the version has none. It also shows whether
  the version is valid, invalid or not validated (`validation` null) and
  the specs commit it was validated against. The Validation panel lists
  the stored errors and warnings, each with its path ("No single file"
  for a null path) and message as escaped text, and says when the stored
  list is shorter than the total. The Change requests panel lists the change requests of the
  project with this change id. What changed lists the files the version
  added, removed and changed against the version before it, with a line
  diff for each changed file unless either side is over 262,144 UTF-8
  bytes, its changed region (both sides, without the lines they share at
  the start and end) has more than 1,000 lines, or it would take the
  version's changed-region lines past 1,000
  (`GoodFlows.StoredChanges.Files`). Files shows each file: `change.md`
  expanded and the others collapsed until opened, the front matter as a
  code block and the body as Markdown rendered by
  `GoodFlowsWeb.ScenarioMarkdown` with only `http:`, `https:` and
  `mailto:` links kept; a file over the size limit shows as plain text.
  History lists the versions newest first, 50 at a time, marking the
  approved and the archived one.

  The page reloads 500 ms after a project event, keeping the version
  shown (the latest when opened without `?version`), the expanded files,
  the loaded History and an open dialog. When the change is gone, or its
  row is not the one the page loaded (deleted and created again), it
  redirects to the Changes board with a deleted flash, unless an editor
  holds unsaved edits (`GoodFlowsWeb.StoredChangeLive.Editor`). A page
  that joins again after a lost connection with a dirty draft sends the
  change's uuid; when that change is gone it waits for the draft and
  shows it read-only as deleted.
  """
  use GoodFlowsWeb, :live_view

  alias GoodFlowsWeb.Breadcrumbs

  import GoodFlowsWeb.ChangeRequestComponents, only: [state_badge: 1, format_time: 1]
  import GoodFlowsWeb.StoredChangeComponents
  import GoodFlowsWeb.WorkflowRunComponents, only: [short_sha: 1]

  alias GoodFlows.Accounts
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Projects
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.Files
  alias GoodFlowsWeb.ScenarioMarkdown
  alias GoodFlowsWeb.StoredChangeLive.Actions
  alias GoodFlowsWeb.StoredChangeLive.Editor

  @refresh_ms 500
  @draft_wait_ms 5_000
  @ordered ~w(backlog ready_for_human ready_for_agent in_progress in_review)
  @history_page 50
  @max_page_size 200
  @git_diff_step "To see what changed, compare the two versions with git diff in the change's repository."

  @impl true
  def mount(%{"slug" => slug, "change_id" => change_id}, _session, socket) do
    account = socket.assigns.current_account

    case Projects.get_project(account, slug) do
      {:ok, project} ->
        {:ok, mount_change(socket, project, change_id, draft_uuid(socket))}

      {:error, :not_found} ->
        {:ok,
         socket
         |> put_flash(:error, "Project #{slug} not found. Pick a project of this account.")
         |> push_navigate(to: ~p"/dashboard/accounts/#{account.slug}/projects")}
    end
  end

  defp mount_change(socket, project, change_id, draft_uuid) do
    case StoredChanges.get(project, change_id) do
      {:ok, %{change: change}} when draft_uuid in [nil, change.id] ->
        if connected?(socket),
          do: Phoenix.PubSub.subscribe(GoodFlows.PubSub, ProjectEvents.topic(project.id))

        page(socket, project, change_id, change.id)

      _gone when draft_uuid != nil ->
        mount_gone(socket, project, change_id, draft_uuid)

      {:error, :not_found} ->
        socket
        |> put_flash(
          :error,
          "Change #{change_id} not found in project #{project.slug}. Pick a change from the board."
        )
        |> push_navigate(to: list_path(socket.assigns.current_account, project))
    end
  end

  # The change the page's unsaved draft came from, which the browser sends
  # when it joins again after a lost connection.
  defp draft_uuid(socket) do
    with true <- connected?(socket),
         uuid when is_binary(uuid) <- get_connect_params(socket)["draft_change_uuid"],
         {:ok, uuid} <- Ecto.UUID.cast(uuid) do
      uuid
    else
      _none -> nil
    end
  end

  defp page(socket, project, change_id, change_uuid) do
    account = socket.assigns.current_account
    list = ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/changes"

    socket
    |> assign(
      page_title: "#{change_id} · #{project.slug}",
      active_nav: :projects,
      project: project,
      change_id: change_id,
      change_uuid: change_uuid,
      breadcrumbs: [
        %{label: "Dashboard", to: ~p"/dashboard/accounts/#{account.slug}"},
        %{label: "Projects", to: ~p"/dashboard/accounts/#{account.slug}/projects"},
        Breadcrumbs.project(account, project),
        %{label: "Changes", to: list},
        %{label: change_id}
      ],
      refresh_scheduled: false,
      open_files: MapSet.new(["change.md"]),
      history_count: @history_page,
      compared: nil,
      gone: false
    )
    |> Actions.init()
    |> Editor.init()
  end

  # The change was deleted, or deleted and created again, while a page
  # with unsaved edits was disconnected: the page waits for the browser's
  # draft and shows it as deleted, or redirects when none comes.
  defp mount_gone(socket, project, change_id, draft_uuid) do
    Process.send_after(self(), :draft_wait_over, @draft_wait_ms)

    socket
    |> page(project, change_id, draft_uuid)
    |> assign(gone: true)
  end

  @impl true
  def handle_params(_params, _uri, socket) when not is_map_key(socket.assigns, :change_uuid),
    do: {:noreply, socket}

  def handle_params(_params, _uri, %{assigns: %{gone: true}} = socket), do: {:noreply, socket}

  def handle_params(params, _uri, socket) do
    case parse_version(params["version"]) do
      {:ok, requested} ->
        {:noreply, socket |> assign(requested: requested) |> load()}

      :error ->
        {:noreply, not_found(socket, bad_version_message(params["version"], socket))}
    end
  end

  defp parse_version(nil), do: {:ok, nil}

  defp parse_version(version) when is_binary(version) do
    case Integer.parse(version) do
      {n, ""} when n > 0 -> {:ok, n}
      _other -> :error
    end
  end

  defp parse_version(_version), do: :error

  defp bad_version_message(version, socket) when is_binary(version),
    do:
      "Version #{version} of #{socket.assigns.change_id} not found. " <>
        "Versions are numbered from 1; pick one from the change's History."

  defp bad_version_message(_version, socket),
    do:
      "Version not found: the version in the link is not a number. Versions of " <>
        "#{socket.assigns.change_id} are numbered from 1; pick one from the change's History."

  # A read that finds the change gone, or a different change under its id
  # (deleted and created again), counts as a deletion at any step.
  defp load(socket) do
    %{project: project, change_id: change_id, requested: requested} = socket.assigns

    with {:ok, %{change: change, version: latest, change_requests: crs}} <-
           StoredChanges.get(project, change_id),
         true <- change.id == socket.assigns.change_uuid,
         {:ok, version} <- shown(socket, latest, editor_base(socket) || requested),
         {:ok, socket} <- compare(socket, version),
         {:ok, socket} <- load_history(socket) do
      assign(socket,
        change: change,
        approval: StoredChanges.approval(change),
        neighbors: board_neighbors(change),
        latest: latest,
        version: version,
        change_requests: crs,
        emails: Accounts.member_emails(socket.assigns.current_account),
        stored_depends_on: StoredChanges.stored_ids(project, depends_on(version))
      )
    else
      {:version_not_found, nil} ->
        not_found(
          socket,
          "Version #{requested} of #{change_id} not found: the change has no content yet. " <>
            "Open the change without a version, or push its files first."
        )

      {:version_not_found, latest} ->
        not_found(
          socket,
          "Version #{requested} of #{change_id} not found: the latest is version " <>
            "#{latest}. Pick a version from the change's History."
        )

      _deleted ->
        case Editor.keep_deleted(socket) do
          {:keep, socket} -> socket
          :redirect -> deleted(socket)
        end
    end
  end

  # While the editor is open the version panel shows the draft's base,
  # and Write the change's draft has none.
  defp editor_base(socket) do
    case Editor.base_version(socket) do
      0 -> :none
      n when is_integer(n) -> n
      nil -> nil
    end
  end

  # Done and abandoned changes have no board order to change.
  defp board_neighbors(%{state: state} = change) when state in @ordered,
    do: StoredChanges.board_neighbors(change)

  defp board_neighbors(_change), do: {nil, nil}

  defp same_change?(socket, version), do: version.stored_change.id == socket.assigns.change_uuid

  defp depends_on(%{depends_on: [_ | _] = ids}), do: ids
  defp depends_on(_version), do: []

  defp shown(_socket, _latest, :none), do: {:ok, nil}
  defp shown(_socket, latest, nil), do: {:ok, latest}
  defp shown(_socket, nil, _n), do: {:version_not_found, nil}
  defp shown(_socket, %{version: n} = latest, n), do: {:ok, latest}

  defp shown(socket, latest, n) do
    case fetch_version(socket, n) do
      {:error, :version_not_found} -> {:version_not_found, latest.version}
      other -> other
    end
  end

  defp fetch_version(socket, n) do
    case StoredChanges.get_version(socket.assigns.project, socket.assigns.change_id, n) do
      {:ok, version} -> if same_change?(socket, version), do: {:ok, version}, else: :deleted
      {:error, :not_found} -> :deleted
      {:error, :version_not_found} -> {:error, :version_not_found}
    end
  end

  # A version never changes, so its comparison is kept across refreshes.
  # It is computed on the connected mount only, not on the dead render.
  defp compare(socket, nil), do: {:ok, socket}
  defp compare(%{assigns: %{compared: {id, _entries}}} = socket, %{id: id}), do: {:ok, socket}

  defp compare(socket, version) do
    if connected?(socket) do
      with {:ok, previous} <- previous_files(socket, version) do
        {:ok, assign(socket, compared: {version.id, Files.compare(previous, version.files)})}
      end
    else
      {:ok, socket}
    end
  end

  defp previous_files(_socket, %{version: 1}), do: {:ok, nil}

  defp previous_files(socket, version) do
    case fetch_version(socket, version.version - 1) do
      {:ok, previous} -> {:ok, previous.files}
      {:error, :version_not_found} -> {:ok, nil}
      :deleted -> :deleted
    end
  end

  # History holds versions and moves together, newest first: the newest
  # `history_count` of both, a move after a version of the same time.
  defp load_history(socket) do
    count = socket.assigns.history_count

    with {:ok, versions, versions_next} <- fetch_history(socket, count, nil, []),
         {:ok, moves, moves_next} <- fetch_moves(socket, count, nil, []) do
      entries =
        history_order(Enum.map(versions, &{:version, &1}) ++ Enum.map(moves, &{:move, &1}))

      more? = length(entries) > count or versions_next != nil or moves_next != nil
      {:ok, assign(socket, history: Enum.take(entries, count), history_next: more?)}
    end
  end

  defp history_order(entries) do
    Enum.sort_by(
      entries,
      fn
        {:move, move} ->
          {DateTime.to_unix(move.inserted_at, :microsecond), 1, move.id}

        {:version, version} ->
          {DateTime.to_unix(version.inserted_at, :microsecond), 0, version.version}
      end,
      :desc
    )
  end

  defp fetch_moves(socket, remaining, cursor, acc) do
    params = %{"limit" => min(remaining, @max_page_size)}
    params = if cursor, do: Map.put(params, "cursor", cursor), else: params

    with {:ok, %{transitions: moves, next_cursor: next}} <-
           StoredChanges.list_transitions(
             socket.assigns.project,
             socket.assigns.change_id,
             params
           ),
         true <- Enum.all?(moves, &(&1.stored_change_id == socket.assigns.change_uuid)) do
      acc = acc ++ moves
      remaining = remaining - length(moves)

      if remaining > 0 and next != nil,
        do: fetch_moves(socket, remaining, next, acc),
        else: {:ok, acc, next}
    else
      _deleted -> :deleted
    end
  end

  defp fetch_history(socket, remaining, cursor, acc) do
    params = %{"limit" => min(remaining, @max_page_size)}
    params = if cursor, do: Map.put(params, "cursor", cursor), else: params

    with {:ok, %{versions: versions, next_cursor: next}} <-
           StoredChanges.list_versions(socket.assigns.project, socket.assigns.change_id, params),
         true <- Enum.all?(versions, &same_change?(socket, &1)) do
      acc = acc ++ versions
      remaining = remaining - length(versions)

      if remaining > 0 and next != nil,
        do: fetch_history(socket, remaining, next, acc),
        else: {:ok, acc, next}
    else
      _deleted -> :deleted
    end
  end

  defp deleted(socket) do
    %{project: project, change_id: change_id} = socket.assigns

    socket
    |> put_flash(
      :error,
      "Change #{change_id} was deleted from project #{project.slug}. Pick another change from the board."
    )
    |> push_navigate(to: list_path(socket.assigns.current_account, project))
  end

  defp not_found(socket, message) do
    socket
    |> put_flash(:error, message)
    |> push_navigate(to: list_path(socket.assigns.current_account, socket.assigns.project))
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Editor.root>
      <div :if={@gone && @editor} class="mx-auto max-w-5xl space-y-4 lg:space-y-6">
        <.header icon="hero-document-duplicate">
          <span id="change-id" class="break-all font-mono">{@change_id}</span>
          <:subtitle>Deleted</:subtitle>
        </.header>
        <Editor.editor
          editor={@editor}
          change={nil}
          change_id={@change_id}
          board_path={list_path(@current_account, @project)}
        />
      </div>
      <div :if={assigns[:change]} class="mx-auto max-w-5xl space-y-4 lg:space-y-6">
        <.header icon="hero-document-duplicate">
          <span id="change-id" class="break-all font-mono">{@change_id}</span>
          <:subtitle>
            <span id="change-subtitle">
              <%= cond do %>
                <% @version -> %>
                  <span class="font-mono">Version {@version.version}</span>
                  <span :if={@version.version == @latest.version}>· latest</span>
                <% @editor && @latest -> %>
                  Draft on no stored version · version {@latest.version} is the latest
                <% true -> %>
                  No content yet
              <% end %>
            </span>
          </:subtitle>
          <:actions>
            <.change_actions
              change={@change}
              moves={Actions.offered_moves(@change, @change_requests)}
              latest?={@version == nil or @version.version == @latest.version}
              latest_path={show_path(@current_account, @project, @change_id)}
              pending?={MapSet.member?(@pending, @change_id)}
              neighbors={@neighbors}
            />
          </:actions>
        </.header>

        <.panel id="change-panel" title="Change" icon="hero-flag">
          <.list>
            <:item title="Title">
              <span id="change-title" class="break-words">{@change.title}</span>
            </:item>
            <:item title="State">
              <span id="change-state"><.change_status_badge status={@change.state} /></span>
            </:item>
            <:item title="Assignee">
              <.change_assignee id="change-assignee" assignee={@change.assignee} />
            </:item>
            <:item title="Priority">
              <.change_priority id="change-priority" priority={@change.priority} />
            </:item>
            <:item title="Tags">
              <.change_tags id="change-tags" tags={@change.tags} class="justify-end" />
            </:item>
            <:item title="Approval">
              <%= if @change.approved_version do %>
                <span id="change-approval" class="flex flex-wrap justify-end gap-x-2 gap-y-1">
                  <span>
                    Version
                    <span id="change-approval-version" class="font-mono">{@change.approved_version}</span>
                  </span>
                  <%= if @approval do %>
                    <span>
                      moved to Ready for agent by
                      <span id="change-approval-mover">{member_email(@approval, @emails)}</span>
                    </span>
                    <span id="change-approval-at" class="font-mono text-muted">
                      {format_time(@approval.inserted_at)}
                    </span>
                  <% else %>
                    <.not_given label="No recorded move" />
                  <% end %>
                </span>
              <% else %>
                <span id="no-approval" class="text-muted">No approval stands</span>
              <% end %>
            </:item>
          </.list>
        </.panel>

        <.panel
          :if={@change.description}
          id="description-panel"
          title="Description"
          icon="hero-document-text"
        >
          <p id="change-description" class="whitespace-pre-wrap break-words text-sm" phx-no-format>{@change.description}</p>
        </.panel>

        <div :if={!@latest} id="no-content">
          <.notice kind="info">
            This change has no content yet: no version of its files has been saved. Write the change here, or push its files to
            <code>POST /changes/{@change_id}/versions</code>
            with an API key, and its first version shows here.
          </.notice>
        </div>

        <div
          :if={
            (@version && @version.version != @latest.version) ||
              (@editor && @editor.base_version == 0 && @latest)
          }
          id="not-latest-notice"
        >
          <.notice :if={@editor && !@version} kind="info">
            The draft builds on no stored version. Version {@latest.version} is the latest, and Save will show its changes as a conflict.
          </.notice>
          <.notice :if={@editor && @version} kind="info">
            The draft builds on version {@version.version}. Version {@latest.version} is the latest, and Save will show its changes as a conflict.
            <.text_link
              id="latest-version-link"
              patch={show_path(@current_account, @project, @change_id)}
            >
              Show the latest version once the editor closes
            </.text_link>
          </.notice>
          <.notice :if={!@editor} kind="info">
            This is not the latest version of the change. Version {@latest.version} is the latest.
            <.text_link
              id="latest-version-link"
              patch={show_path(@current_account, @project, @change_id)}
            >
              Show the latest version
            </.text_link>
          </.notice>
        </div>

        <.edit_offer
          :if={!@editor}
          offer={Editor.offer(@change, @version, @latest)}
          change={@change}
          latest_path={show_path(@current_account, @project, @change_id)}
        />

        <Editor.editor
          :if={@editor}
          editor={@editor}
          change={@change}
          change_id={@change_id}
          board_path={list_path(@current_account, @project)}
        />

        <.panel :if={@version} id="version-panel" title="Version" icon="hero-information-circle">
          <.list>
            <:item title="Version">
              <span id="change-version" class="font-mono">{@version.version}</span>
            </:item>
            <:item title="Archived">
              <span id="change-version-archived">{if @version.archived, do: "Yes", else: "No"}</span>
            </:item>
            <:item title="Approved">
              <span id="change-version-approved">
                {if @version.version == @change.approved_version, do: "Yes", else: "No"}
              </span>
            </:item>
            <:item title="Validity">
              <span id="change-validity">
                <.validity_badge valid={@version.validation && @version.validation["valid"]} />
              </span>
            </:item>
            <:item title="Specs commit">
              <span id="change-specs-commit">
                <%= case @version.validation do %>
                  <% nil -> %>
                    <.not_given label="Not validated" />
                  <% %{"specs_commit" => commit} when is_binary(commit) -> %>
                    <span title={commit}><.tag>{short_sha(commit)}</.tag></span>
                  <% _no_snapshot -> %>
                    <.not_given label="No specs uploaded" />
                <% end %>
              </span>
            </:item>
            <:item title="Size">
              <span id="change-size">
                <%= if @version.size do %>
                  <span class="font-mono">{@version.size}</span>
                <% else %>
                  <.not_given />
                <% end %>
              </span>
            </:item>
            <:item title="Door">
              <span id="change-door">
                <%= if @version.door do %>
                  <span class="font-mono">{@version.door}</span>
                <% else %>
                  <.not_given />
                <% end %>
              </span>
            </:item>
            <:item title="Capabilities">
              <span id="change-capabilities" class="flex flex-wrap justify-end gap-1">
                <%= case @version.capabilities do %>
                  <% nil -> %>
                    <.not_given />
                  <% [] -> %>
                    <.not_given label="None" />
                  <% capabilities -> %>
                    <.tag :for={capability <- capabilities}>{capability}</.tag>
                <% end %>
              </span>
            </:item>
            <:item title="Depends on">
              <span id="change-depends-on" class="flex flex-wrap justify-end gap-2">
                <%= case @version.depends_on do %>
                  <% nil -> %>
                    <.not_given />
                  <% [] -> %>
                    <.not_given label="None" />
                  <% depends_on -> %>
                    <%= for id <- depends_on do %>
                      <%= if id in @stored_depends_on do %>
                        <.text_link
                          id={"depends-on-#{id}"}
                          navigate={show_path(@current_account, @project, id)}
                        >
                          <span class="font-mono">{id}</span>
                        </.text_link>
                      <% else %>
                        <span id={"depends-on-#{id}"} title="Not stored in this project">
                          <.tag>{id}</.tag>
                        </span>
                      <% end %>
                    <% end %>
                <% end %>
              </span>
            </:item>
            <:item :if={link_list(@version, "tickets") != []} title="Tickets">
              <span id="change-tickets" class="inline-flex flex-wrap justify-end gap-1">
                <.tag :for={ticket <- link_list(@version, "tickets")}>{ticket}</.tag>
              </span>
            </:item>
            <:item :if={link_list(@version, "threads") != []} title="Threads">
              <span id="change-threads" class="flex flex-col items-end gap-1">
                <.text_link :for={thread <- link_list(@version, "threads")} href={thread}>
                  <span class="break-all">{thread}</span>
                </.text_link>
              </span>
            </:item>
            <:item title="Commit">
              <span id="change-commit">
                <.tag :if={@version.commit}>{short_sha(@version.commit)}</.tag>
                <.not_given :if={!@version.commit} label="No commit" />
              </span>
            </:item>
            <:item title="Branch">
              <span id="change-branch">
                <.tag :if={@version.branch}>{@version.branch}</.tag>
                <.not_given :if={!@version.branch} label="Detached HEAD" />
              </span>
            </:item>
            <:item title="Checkout">
              <span id="change-dirty">{if @version.dirty, do: "Dirty", else: "Clean"}</span>
            </:item>
            <:item title="Pushed by">
              <span id="change-pusher">{member_email(@version, @emails)}</span>
            </:item>
            <:item title="Pushed at">
              <span id="change-pushed-at" class="font-mono">{format_time(@version.inserted_at)}</span>
            </:item>
          </.list>
        </.panel>

        <.panel :if={@version} id="validation-panel" title="Validation" icon="hero-check-badge">
          <%= if @version.validation do %>
            <p class="mb-4 text-sm text-muted">
              <span :if={validated_at(@version.validation)} id="validation-at">
                Checked with the goodflows change rules at <span class="font-mono">{format_time(validated_at(@version.validation))}</span>.
              </span>
              A move to Ready for human or Ready for agent, and an archive push, check the latest version again.
            </p>
            <div class="space-y-4">
              <.findings
                id="validation-errors"
                title="Errors"
                none="No errors."
                items={@version.validation["errors"] || []}
                total={@version.validation["errors_total"]}
              />
              <.findings
                id="validation-warnings"
                title="Warnings"
                none="No warnings."
                items={@version.validation["warnings"] || []}
                total={@version.validation["warnings_total"]}
              />
            </div>
          <% else %>
            <p id="not-validated" class="text-sm text-muted">
              This version has not been validated: it was stored before the server checked changes. Moving the change to Ready for human or Ready for agent checks its latest version.
            </p>
          <% end %>
        </.panel>

        <.panel id="change-requests-panel" title="Change requests" icon="hero-arrows-right-left">
          <p :if={@change_requests == []} id="no-change-requests" class="text-sm text-muted">
            No change request exists for this change yet. One links to it when it is opened with change id <code>{@change_id}</code>.
          </p>
          <ul :if={@change_requests != []} id="linked-change-requests" class="list-table">
            <li
              :for={cr <- @change_requests}
              id={"linked-cr-row-#{cr.number}"}
              class="run-row grid-cols-[1fr_auto] items-center"
            >
              <.text_link
                id={"linked-cr-#{cr.number}"}
                navigate={cr_path(@current_account, @project, cr.number)}
              >
                <span class="font-mono">#{cr.number}</span>
              </.text_link>
              <span id={"linked-cr-#{cr.number}-state"}><.state_badge state={cr.state} /></span>
            </li>
          </ul>
        </.panel>

        <.panel
          :if={@version}
          id="version-changes-panel"
          title="What changed"
          icon="hero-arrows-up-down"
        >
          <p class="mb-3 text-sm text-muted">
            {if @version.version == 1,
              do: "Version 1 adds every file of the change.",
              else: "Compared with version #{@version.version - 1}."}
          </p>
          <p :if={!@compared} id="version-changes-pending" class="text-sm text-muted">
            Comparing the files…
          </p>
          <p
            :if={@compared && changes(@compared) == []}
            id="no-version-changes"
            class="text-sm text-muted"
          >
            No file changed.
          </p>
          <ul id="version-changes" class="space-y-3">
            <li
              :for={entry <- changes(@compared)}
              data-path={entry.path}
              data-change={entry.change}
              class="space-y-2"
            >
              <div class="flex flex-wrap items-center gap-2">
                <.status_badge kind={if entry.change == :added, do: "primary", else: "neutral"}>
                  {change_label(entry.change)}
                </.status_badge>
                <span class="break-all font-mono text-sm">{entry.path}</span>
              </div>
              <%= case entry.diff do %>
                <% {:lines, rows} -> %>
                  <div
                    data-role="line-diff"
                    class="stored-change-diff"
                    tabindex="0"
                    role="region"
                    aria-label={"Line diff of #{entry.path}"}
                  >
                    <div
                      :for={row <- rows}
                      data-op={row.op}
                      class={["stored-change-diff-line", "stored-change-diff-#{row.op}"]}
                    >
                      <%= if row.op == :skip do %>
                        <span class="stored-change-diff-text">{skip_label(row.count)}</span>
                      <% else %>
                        <span class="stored-change-diff-number">{row.old}</span>
                        <span class="stored-change-diff-number">{row.new}</span>
                        <span class="stored-change-diff-mark" aria-hidden="true">{diff_mark(row.op)}</span>
                        <span class="sr-only">{diff_name(row.op)}</span>
                        <span class="stored-change-diff-text">{row.text}</span>
                      <% end %>
                    </div>
                  </div>
                <% {:skipped, reason} -> %>
                  <p data-role="no-diff" class="text-sm text-muted">{no_diff_reason(reason)}</p>
                <% nil -> %>
              <% end %>
            </li>
          </ul>
        </.panel>

        <.panel :if={@version && !@editor} id="files-panel" title="Files" icon="hero-document-text">
          <ul id="files" class="space-y-3">
            <li
              :for={path <- file_order(@version.files)}
              id={"file-#{dom_id(path)}"}
              data-path={path}
              class="space-y-2"
            >
              <div class="flex items-center gap-2">
                <.button
                  id={"file-#{dom_id(path)}-toggle"}
                  type="button"
                  variant="ghost"
                  size="sm"
                  icon={
                    if MapSet.member?(@open_files, path),
                      do: "hero-chevron-down",
                      else: "hero-chevron-right"
                  }
                  phx-click="toggle_file"
                  phx-value-path={path}
                  aria-expanded={to_string(MapSet.member?(@open_files, path))}
                  aria-controls={MapSet.member?(@open_files, path) && "file-#{dom_id(path)}-body"}
                >
                  <span class="sr-only">
                    {if MapSet.member?(@open_files, path), do: "Hide", else: "Show"}
                  </span>
                  <span class="break-all font-mono">{path}</span>
                </.button>
              </div>
              <div
                :if={MapSet.member?(@open_files, path)}
                id={"file-#{dom_id(path)}-body"}
                data-role="file-body"
                class="space-y-3"
              >
                <.file_body text={@version.files[path]} />
              </div>
            </li>
          </ul>
        </.panel>

        <.panel id="history-panel" title="History" icon="hero-clock">
          <p :if={@history == []} id="no-history" class="text-sm text-muted">
            No versions or moves yet.
          </p>
          <p
            :if={@editor && Enum.any?(@history, &match?({:version, _}, &1))}
            id="history-editor-note"
            class="text-sm text-muted"
          >
            <%= if @version do %>
              While the editor is open, the version panel shows the draft's base, version {@version.version}. A version link here shows that version once the editor closes.
            <% else %>
              While the editor is open, a version link here shows that version once the editor closes.
            <% end %>
          </p>
          <ul id="history" class="list-table">
            <%= for entry <- @history do %>
              <%= case entry do %>
                <% {:version, version} -> %>
                  <li
                    id={"history-#{version.version}"}
                    data-kind="version"
                    class="run-row grid-cols-[1fr_auto] items-center"
                  >
                    <span class="flex min-w-0 flex-wrap items-center gap-2">
                      <.link
                        patch={version_path(@current_account, @project, @change_id, version, @latest)}
                        class="run-row-id"
                        aria-current={@version && version.version == @version.version && "page"}
                      >
                        Version {version.version}
                      </.link>
                      <span :if={version.archived} data-role="archived">
                        <.status_badge>Archived</.status_badge>
                      </span>
                      <span :if={version.version == @change.approved_version} data-role="approved">
                        <.status_badge kind="primary">Approved</.status_badge>
                      </span>
                      <span :if={@latest && version.version == @latest.version}>
                        <.status_badge kind="primary">Latest</.status_badge>
                      </span>
                      <span :if={@version && version.version == @version.version} data-role="viewed">
                        <.status_badge>Viewed</.status_badge>
                      </span>
                      <span :if={dashboard_save?(version, @emails)} data-role="dashboard">
                        <.status_badge>Saved in the dashboard</.status_badge>
                      </span>
                    </span>
                    <span class="flex flex-col items-end gap-1 font-mono text-xs text-muted">
                      <span>{member_email(version, @emails)}</span>
                      <span class="flex items-center gap-2">
                        <.tag :if={version.commit}>{short_sha(version.commit)}</.tag>
                        <span :if={!version.commit}>No commit</span>
                        <span>{format_time(version.inserted_at)}</span>
                      </span>
                    </span>
                  </li>
                <% {:move, move} -> %>
                  <li
                    id={"history-move-#{move.id}"}
                    data-kind="move"
                    class="run-row grid-cols-[1fr_auto] items-center"
                  >
                    <span class="flex min-w-0 flex-col gap-1">
                      <span class="flex flex-wrap items-center gap-2 text-sm">
                        <span data-role="from">
                          {if move.from_state,
                            do: Actions.state_label(move.from_state),
                            else: "Created"}
                        </span>
                        <span aria-hidden="true">→</span>
                        <span class="sr-only">to</span>
                        <span data-role="to">{Actions.state_label(move.to_state)}</span>
                        <span data-role="cause"><.tag>{move.cause}</.tag></span>
                        <span :if={move.version} class="text-xs text-muted">version {move.version}</span>
                        <.text_link
                          :if={move.change_request_number}
                          navigate={cr_path(@current_account, @project, move.change_request_number)}
                        >
                          <span class="font-mono">#{move.change_request_number}</span>
                        </.text_link>
                      </span>
                      <span :if={move.note} data-role="note" class="break-words text-sm text-muted">
                        {move.note}
                      </span>
                    </span>
                    <span class="flex flex-col items-end gap-1 font-mono text-xs text-muted">
                      <span data-role="mover">{mover(move, @emails)}</span>
                      <span>{format_time(move.inserted_at)}</span>
                    </span>
                  </li>
              <% end %>
            <% end %>
          </ul>
          <div :if={@history_next} class="mt-4 flex justify-center">
            <.button
              id="history-load-more"
              variant="outline"
              size="sm"
              phx-click="load_more_history"
              phx-disable-with="Loading…"
            >
              Load more
            </.button>
          </div>
        </.panel>

        <Actions.dialogs dialog={@dialog} />
      </div>
    </Editor.root>
    """
  end

  # Approve, Move to, Move up and Move down, and Edit. Approve is the move
  # to ready_for_agent; a page showing an older version links to the
  # latest instead. Move up and Move down place the change before the
  # change above it or after the one below it in its column, as the
  # card's menu does; Done and abandoned changes have neither.
  attr :change, :any, required: true
  attr :moves, :list, required: true
  attr :latest?, :boolean, required: true
  attr :latest_path, :string, required: true
  attr :pending?, :boolean, default: false
  attr :neighbors, :any, required: true

  defp change_actions(assigns) do
    assigns = assign(assigns, :others, List.delete(assigns.moves, "ready_for_agent"))

    ~H"""
    <%= if "ready_for_agent" in @moves do %>
      <.button
        :if={@latest?}
        id="approve"
        variant="primary"
        size="sm"
        icon="hero-check"
        phx-click="move"
        phx-value-id={@change.change_id}
        phx-value-to="ready_for_agent"
        disabled={@pending?}
      >
        Approve
      </.button>
      <.button
        :if={!@latest?}
        id="approve-latest"
        variant="outline"
        size="sm"
        patch={@latest_path}
      >
        Open the latest version to approve
      </.button>
    <% end %>
    <.menu :if={@others != []} label="Move to" position="end">
      <:trigger>
        <span class="flex items-center gap-1 text-sm">
          Move to <.icon name="hero-chevron-down-micro" class="size-4" />
        </span>
      </:trigger>
      <li :for={to <- @others}>
        <button
          id={"move-#{to}"}
          type="button"
          class="menu-item"
          phx-click="move"
          phx-value-id={@change.change_id}
          phx-value-to={to}
          disabled={@pending?}
        >
          {move_label(@change.state, to)}
        </button>
      </li>
    </.menu>
    <.button
      :if={elem(@neighbors, 0)}
      id="move-up"
      variant="outline"
      size="sm"
      icon="hero-arrow-up"
      phx-click="place"
      phx-value-dir="up"
    >
      Move up
    </.button>
    <.button
      :if={elem(@neighbors, 1)}
      id="move-down"
      variant="outline"
      size="sm"
      icon="hero-arrow-down"
      phx-click="place"
      phx-value-dir="down"
    >
      Move down
    </.button>
    <.button
      id="edit-change"
      variant="outline"
      size="sm"
      icon="hero-pencil-square"
      phx-click="edit"
      phx-value-id={@change.change_id}
    >
      Edit fields
    </.button>
    """
  end

  defp move_label(_from, "abandoned"), do: "Abandon"
  defp move_label("abandoned", "backlog"), do: "Restore to Backlog"
  defp move_label(_from, to), do: Actions.state_label(to)

  # A version's validation errors or warnings, each as its path (or "No
  # single file" for a null path) and message, both escaped text. When the
  # server kept fewer than it found, it says how many it shows.
  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :none, :string, required: true
  attr :items, :list, required: true
  attr :total, :any, default: nil

  defp findings(assigns) do
    ~H"""
    <section aria-labelledby={"#{@id}-title"}>
      <h3
        id={"#{@id}-title"}
        class="mb-2 font-mono text-xs font-semibold uppercase tracking-wide text-muted"
      >
        {@title}
      </h3>
      <p :if={@items == []} id={"no-#{@id}"} class="text-sm text-muted">{@none}</p>
      <ul :if={@items != []} id={@id} class="list-table">
        <li :for={item <- @items} class="run-row grid-cols-1 gap-1">
          <span data-role="path">
            <.tag :if={item["path"]}>{item["path"]}</.tag>
            <span :if={!item["path"]} class="text-xs text-muted">No single file</span>
          </span>
          <span data-role="message" class="break-words text-sm">{item["message"]}</span>
        </li>
      </ul>
      <p
        :if={is_integer(@total) and @total > length(@items)}
        id={"#{@id}-cut"}
        class="mt-2 text-sm text-muted"
      >
        Showing the first {length(@items)} of {@total}; the server stores no more with a version.
      </p>
    </section>
    """
  end

  defp validated_at(%{"validated_at" => at}) when is_binary(at) do
    case DateTime.from_iso8601(at) do
      {:ok, datetime, _offset} -> datetime
      _error -> nil
    end
  end

  defp validated_at(_validation), do: nil

  attr :text, :string, required: true

  defp file_body(assigns) do
    if Files.too_large?(assigns.text) do
      ~H"""
      <p data-role="too-large" class="text-sm text-muted">
        This file is over {format_bytes(Files.max_render_bytes())} bytes, so it shows as plain text instead of rendered Markdown. To read it rendered, open it in the change's repository.
      </p>
      <.code_block data-role="plain-text" class="stored-change-plain-text">
        <:source>{@text}</:source>
      </.code_block>
      """
    else
      {front_matter, body} = Files.split(assigns.text)
      assigns = assign(assigns, front_matter: front_matter, body: body)

      ~H"""
      <.code_block :if={@front_matter} data-role="front-matter" title="Front matter">
        <:source>{@front_matter}</:source>
      </.code_block>
      <div class="scenario-markdown">
        {ScenarioMarkdown.to_html(@body, only_scheme_links: true)}
      </div>
      """
    end
  end

  @impl true
  def handle_event("toggle_file", %{"path" => path}, socket) do
    open = socket.assigns.open_files

    open =
      if MapSet.member?(open, path), do: MapSet.delete(open, path), else: MapSet.put(open, path)

    {:noreply, assign(socket, open_files: open)}
  end

  def handle_event("load_more_history", _params, %{assigns: %{history_next: false}} = socket),
    do: {:noreply, socket}

  def handle_event("load_more_history", _params, socket) do
    socket = assign(socket, history_count: socket.assigns.history_count + @history_page)

    case load_history(socket) do
      {:ok, socket} -> {:noreply, socket}
      :deleted -> {:noreply, load(socket)}
    end
  end

  # The neighbour is read when the button is pressed, so the change is
  # placed next to the change above or below it now.
  def handle_event("place", %{"dir" => dir}, socket) when dir in ~w(up down) do
    with {:ok, %{change: change}} <-
           StoredChanges.get(socket.assigns.project, socket.assigns.change_id),
         {above, below} = board_neighbors(change),
         place when place != nil <-
           if(dir == "up", do: above && {:before, above}, else: below && {:after, below}) do
      {:noreply, Actions.place(socket, change.change_id, place, &load/1)}
    else
      _none -> {:noreply, load(socket)}
    end
  end

  def handle_event(event, params, socket) do
    cond do
      event in Actions.events() ->
        Actions.handle_event(event, params, socket, &load/1)

      event in Editor.events() ->
        {:noreply, after_editor} = Editor.handle_event(event, params, socket, &load/1)
        {:noreply, editor_closed(socket, after_editor)}

      true ->
        {:noreply, socket}
    end
  end

  # Closing the editor shows the latest version again, or, on a page kept
  # for a deleted change's draft, leaves for the board.
  defp editor_closed(%{assigns: %{editor: %{}}}, %{assigns: %{editor: nil}} = socket) do
    cond do
      socket.redirected -> socket
      socket.assigns.gone -> deleted(socket)
      true -> load(socket)
    end
  end

  defp editor_closed(_before, socket), do: socket

  @impl true
  def handle_async({:move, _id} = name, result, socket),
    do: Actions.handle_async(name, result, socket, &load/1)

  def handle_async(name, result, socket) when name in [:editor_validate, :editor_save],
    do: Editor.handle_async(name, result, socket, &load/1)

  @impl true
  def handle_info({:project_event, _project_id}, %{assigns: %{refresh_scheduled: true}} = socket),
    do: {:noreply, socket}

  def handle_info({:project_event, _project_id}, socket) do
    Process.send_after(self(), :refresh, @refresh_ms)
    {:noreply, assign(socket, refresh_scheduled: true)}
  end

  def handle_info(:draft_wait_over, %{assigns: %{gone: true, editor: nil}} = socket),
    do: {:noreply, deleted(socket)}

  def handle_info(:draft_wait_over, socket), do: {:noreply, socket}

  def handle_info(:refresh, socket) do
    socket = socket |> assign(refresh_scheduled: false) |> load() |> Actions.refresh()
    socket = if socket.redirected, do: socket, else: Editor.refresh(socket)
    {:noreply, socket}
  end

  def handle_info({name, _token} = message, socket) when name in [:editor_validate, :editor_urls],
    do: {:noreply, Editor.handle_info(message, socket)}

  defp changes({_id, entries}), do: entries
  defp changes(nil), do: []

  # change.md first, then the rest by path.
  defp file_order(files),
    do: files |> Map.keys() |> Enum.sort_by(&{&1 != "change.md", &1})

  # Base64url keeps distinct paths distinct (a.md and a_md) in an id.
  defp dom_id(path), do: Base.url_encode64(path, padding: false)

  defp skip_label(1), do: "1 unchanged line"
  defp skip_label(count), do: "#{count} unchanged lines"

  defp change_label(:added), do: "Added"
  defp change_label(:removed), do: "Removed"
  defp change_label(:changed), do: "Changed"

  defp diff_mark(:ins), do: "+"
  defp diff_mark(:del), do: "-"
  defp diff_mark(:eq), do: " "

  defp diff_name(:ins), do: "Added line:"
  defp diff_name(:del), do: "Removed line:"
  defp diff_name(:eq), do: "Unchanged line:"

  defp no_diff_reason(:too_large),
    do:
      "No line diff: one of its two versions is over #{format_bytes(Files.max_render_bytes())} bytes. " <>
        @git_diff_step

  defp no_diff_reason(:too_many_lines),
    do:
      "No line diff: its two versions differ across more than " <>
        "#{format_bytes(Files.max_diff_lines())} lines together. " <> @git_diff_step

  defp no_diff_reason(:version_budget),
    do:
      "No line diff: the files listed before it use up this version's limit of " <>
        "#{format_bytes(Files.max_version_diff_lines())} changed lines in line diffs. " <>
        @git_diff_step

  defp format_bytes(n) do
    n
    |> Integer.to_string()
    |> String.reverse()
    |> String.replace(~r/(\d{3})(?=\d)/, "\\1,")
    |> String.reverse()
  end

  defp link_list(%{links: %{} = links}, key), do: Map.get(links, key, [])
  defp link_list(_version, _key), do: []

  defp member_email(%{account_user_id: id}, emails), do: Map.get(emails, id, "a former member")

  # A null key marks a dashboard save only while its pusher is still a
  # member: a removed member's keys are deleted too, nulling the key.
  defp dashboard_save?(%{api_key_id: nil, account_user_id: id}, emails) when is_binary(id),
    do: Map.has_key?(emails, id)

  defp dashboard_save?(_version, _emails), do: false

  defp mover(%{cause: "change_request"}, _emails), do: "The server"
  defp mover(%{account_user_id: nil}, _emails), do: "a former member"
  defp mover(move, emails), do: member_email(move, emails)

  # Edit, Write the change, or why neither is offered.
  attr :offer, :any, required: true
  attr :change, :any, required: true
  attr :latest_path, :string, required: true

  defp edit_offer(assigns) do
    ~H"""
    <div class="flex flex-wrap items-center gap-2">
      <%= case @offer do %>
        <% :edit -> %>
          <.button
            id="edit-content"
            variant="primary"
            size="sm"
            icon="hero-pencil-square"
            phx-click="edit_content"
          >
            Edit
          </.button>
        <% :write -> %>
          <.button
            id="write-change"
            variant="primary"
            size="sm"
            icon="hero-pencil-square"
            phx-click="write_change"
          >
            Write the change
          </.button>
        <% {:no, reason} -> %>
          <p id="edit-unavailable" class="text-sm text-muted">
            <%= case reason do %>
              <% :not_latest -> %>
                This is not the latest version, so it cannot be edited.
                <.text_link patch={@latest_path}>Open the latest version to edit it</.text_link>
              <% :abandoned_empty -> %>
                This change is Abandoned and has no content, so it cannot be written. Restore it to Backlog to write it.
              <% {:state, state} -> %>
                {no_edit_reason(state)}
            <% end %>
          </p>
      <% end %>
    </div>
    """
  end

  defp no_edit_reason(state) when state in ~w(in_progress in_review),
    do:
      "The change is #{Actions.state_label(state)}, so its files are read-only: a build edits " <>
        "the change until its change request is merged or closed."

  defp no_edit_reason("done"),
    do: "The change is Done, so its files are read-only."

  defp no_edit_reason("abandoned"),
    do: "The change is Abandoned, so its files are read-only. Restore it to Backlog to edit it."

  defp no_edit_reason(state),
    do: "The change is #{Actions.state_label(state)}, so its files are read-only."

  defp list_path(account, project),
    do: ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/changes"

  defp show_path(account, project, change_id),
    do: ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/changes/#{change_id}"

  defp version_path(account, project, change_id, %{version: n}, %{version: n}),
    do: show_path(account, project, change_id)

  defp version_path(account, project, change_id, version, _latest),
    do:
      ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/changes/#{change_id}?#{%{version: version.version}}"

  defp cr_path(account, project, number),
    do: ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/change-requests/#{number}"
end
