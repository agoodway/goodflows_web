defmodule GoodFlowsWeb.StoredChangeLive.Show do
  @moduledoc """
  One stored goodflows change: its latest version, or `?version=N`. Every
  account member can view it and, through
  `GoodFlowsWeb.StoredChangeLive.Actions`, move it with Move to (only the
  moves the server would allow, abandon and restore among them), approve
  it with Approve, order it in its column with Move up and Move down (not
  in Done), all but Approve in the Move menu, and edit its title, description, assignee, priority and tags. A page
  showing a version other than the latest offers no Approve and links to
  the latest version instead.

  The header shows the change's title, as escaped text, its state, the
  type of the version (or, with no version, the change's own), the
  version, the version's validity with its error count, which opens the
  Validation panel, and the change's id. The change's description, when it
  has one, follows as escaped text with its line breaks. A change with no
  version says it has no content yet and shows no panel about a version.

  The main column holds what a reviewer reads. The Validation panel, open
  at first when the version has errors, lists the stored errors and warnings, each with its path
  ("No single file" for a null path) and message as escaped text, and says
  when the stored list is shorter than the total. Files shows each file:
  `change.md` expanded and the others collapsed until opened, the front
  matter as a code block behind a disclosure and the body as Markdown
  rendered by `GoodFlowsWeb.ScenarioMarkdown` with only `http:`, `https:`
  and `mailto:` links kept; a file over the size limit shows as plain text.
  What changed lists the files the version added, removed and changed
  against the version before it, with a line diff for each changed file
  unless either side is over 262,144 UTF-8 bytes, its changed region (both
  sides, without the lines they share at the start and end) has more than
  1,000 lines, or it would take the version's changed-region lines past
  1,000 (`GoodFlows.StoredChanges.Files`). History lists the versions and
  moves newest first, 50 at a time, marking the approved and the archived
  version.

  The side column, which follows the main one on a narrow screen, holds the
  facts. Details shows the assignee's email or Unassigned, the priority,
  the tags in their colors with literal names, and the approval that
  stands: the `approved_version`, the member who made the approving move
  and its time (`GoodFlows.StoredChanges.approval/1`), or Not approved. The
  Change requests panel lists the change requests of the project with this
  change id. The Version panel shows the version's own fields, each null as
  not given, except its `links`: a Tickets row of tags and a Threads row of
  links, each left out when the version has none. Its Source and status
  disclosure holds the commit, branch and checkout, the specs commit the
  version was validated against, and whether it is approved and archived.
  An open editor takes the full width above both columns.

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

  alias GoodFlowsWeb.ArchivedProject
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
  # The Actions and Editor events that only change what the page shows.
  # Every other event of theirs, and place, is refused while the project
  # is archived (`GoodFlowsWeb.ArchivedProject`), so a new event is refused
  # unless it is listed here. A draft restored while the project is
  # archived opens read-only, with no Save.
  @read_events ~w(cancel_dialog draft_edit toggle_new_tag editor_cancel discard_confirm
                  discard_cancel select_file draft_change add_spec add_scenarios remove_file
                  add_artifact remove_artifact save_confirm_cancel upload_progress conflict_discard
                  restore_draft)
  @max_page_size 200
  @git_diff_step "To see what changed, compare the two versions with git diff in the change's repository."

  @impl true
  def mount(%{"slug" => slug, "change_id" => change_id}, _session, socket) do
    account = socket.assigns.current_account

    case Projects.get_project(account, slug) do
      {:ok, project} ->
        {:ok,
         socket
         |> mount_change(project, change_id, draft_uuid(socket))
         |> ArchivedProject.guard(write_events(), &Editor.archived_refusal/1)}

      {:error, :not_found} ->
        {:ok,
         socket
         |> put_flash(:error, "Project #{slug} not found. Pick a project of this account.")
         |> push_navigate(to: ~p"/dashboard/accounts/#{account.slug}/projects")}
    end
  end

  defp write_events, do: ["place" | Actions.events() ++ Editor.events()] -- @read_events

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
    assigns =
      assign(
        assigns,
        :offer,
        assigns[:change] && Editor.offer(assigns.change, assigns.version, assigns.latest)
      )

    ~H"""
    <Editor.root>
      <div :if={@gone && @editor} class="space-y-4 lg:space-y-6">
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
      <div :if={assigns[:change]} class="space-y-4 lg:space-y-6">
        <div class="[&>header>div:first-child]:items-start xl:[&>header]:flex-nowrap xl:[&>header]:items-start">
          <.header icon="hero-document-duplicate">
            <span id="change-title" class="break-words">{@change.title}</span>
            <:subtitle>
              <span class="mt-1 flex flex-wrap items-center gap-x-3 gap-y-1">
                <span id="change-state" class="inline-flex">
                  <.change_status_badge status={@change.state} />
                </span>
                <.change_type id="change-type" of={@version || @change} />
                <.validity :if={@version} validation={@version.validation} />
                <span id="change-subtitle">
                  <%= cond do %>
                    <% @version -> %>
                      Version
                      <span id="change-version">{@version.version}</span><span :if={
                        @version.version == @latest.version
                      }>, latest</span>
                    <% @editor && @latest -> %>
                      Draft on no stored version, version {@latest.version} is the latest
                    <% true -> %>
                      No content yet
                  <% end %>
                </span>
                <span class="inline-flex min-w-0 items-center gap-1">
                  <span id="change-id" class="break-all font-mono text-xs">{@change_id}</span>
                  <.copy_button id="copy-change-id" value={@change_id} label="Copy change id" />
                </span>
              </span>
            </:subtitle>
            <:actions>
              <.change_actions
                :if={!@project_archived?}
                change={@change}
                moves={Actions.offered_moves(@change, @change_requests)}
                latest?={@version == nil or @version.version == @latest.version}
                invalid?={@version != nil and match?(%{"valid" => false}, @version.validation)}
                latest_path={show_path(@current_account, @project, @change_id)}
                pending?={MapSet.member?(@pending, @change_id)}
                neighbors={@neighbors}
              />
            </:actions>
          </.header>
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

        <Editor.editor
          :if={@editor}
          editor={@editor}
          change={@change}
          change_id={@change_id}
          board_path={list_path(@current_account, @project)}
        />

        <div class="change-page-columns">
          <div :if={@change.description || @version || !@editor} class="change-page-main">
            <section :if={@change.description} id="description-panel">
              <h2 class="sr-only">Description</h2>
              <p
                id="change-description"
                class="change-prose whitespace-pre-wrap break-words"
                phx-no-format
              >{@change.description}</p>
            </section>

            <div :if={!@latest && !@editor} class="list-table">
              <.empty_state id="no-content" icon="hero-document-text" title="Nothing written yet">
                This change has no content yet.
                <span :if={@offer == :write}>
                  Write it here, or push its files with an API key to <code class="break-words">POST /changes/{@change_id}/versions</code>.
                </span>
                <:actions>
                  <.edit_offer
                    :if={!@project_archived?}
                    offer={@offer}
                    latest_path={show_path(@current_account, @project, @change_id)}
                  />
                </:actions>
              </.empty_state>
            </div>

            <.validation_panel
              :if={@version}
              version={@version.version}
              validation={@version.validation}
            />

            <.panel
              :if={@version && !@editor}
              id="files-panel"
              title="Files"
              icon="hero-document-text"
              class="change-panel-flush"
            >
              <:actions>
                <.edit_offer
                  :if={@offer == :edit and !@project_archived?}
                  offer={:edit}
                  latest_path={show_path(@current_account, @project, @change_id)}
                />
              </:actions>
              <div
                :if={@offer != :edit}
                class="border-b border-[var(--line-soft)] px-4 py-3"
              >
                <.edit_offer
                  :if={!@project_archived?}
                  offer={@offer}
                  latest_path={show_path(@current_account, @project, @change_id)}
                />
              </div>
              <ul id="files">
                <li
                  :for={path <- file_order(@version.files)}
                  id={"file-#{dom_id(path)}"}
                  data-path={path}
                  class="change-file"
                >
                  <.button
                    id={"file-#{dom_id(path)}-toggle"}
                    type="button"
                    variant="ghost"
                    size="sm"
                    class="w-full justify-start"
                    icon={
                      if MapSet.member?(@open_files, path),
                        do: "hero-chevron-down-mini",
                        else: "hero-chevron-right-mini"
                    }
                    phx-click="toggle_file"
                    phx-value-path={path}
                    aria-expanded={to_string(MapSet.member?(@open_files, path))}
                    aria-controls={MapSet.member?(@open_files, path) && "file-#{dom_id(path)}-body"}
                  >
                    <span class="sr-only">
                      {if MapSet.member?(@open_files, path), do: "Hide", else: "Show"}
                    </span>
                    <span class="min-w-0 whitespace-normal break-all text-left">{path}</span>
                  </.button>
                  <div
                    :if={MapSet.member?(@open_files, path)}
                    id={"file-#{dom_id(path)}-body"}
                    data-role="file-body"
                    class="space-y-4 px-3 pb-4 pt-2"
                  >
                    <.file_body
                      id={"file-#{dom_id(path)}-front-matter"}
                      path={path}
                      text={@version.files[path]}
                    />
                  </div>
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
                    <span class="break-all font-mono text-[0.8125rem]">{entry.path}</span>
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
                            <span class="stored-change-diff-mark" aria-hidden="true">{diff_mark(
                              row.op
                            )}</span>
                            <span class="sr-only">{diff_name(row.op)}</span>
                            <span class="stored-change-diff-text">{row.text}</span>
                          <% end %>
                        </div>
                      </div>
                    <% {:skipped, reason} -> %>
                      <p data-role="no-diff" class="max-w-[65ch] text-sm text-muted">
                        {no_diff_reason(reason)}
                      </p>
                    <% nil -> %>
                  <% end %>
                </li>
              </ul>
            </.panel>
          </div>

          <div class="change-page-side">
            <.panel id="change-panel" title="Details" icon="hero-flag" class="change-facts">
              <.list>
                <:item title="Assignee">
                  <.change_assignee id="change-assignee" assignee={@change.assignee} />
                </:item>
                <:item title="Priority">
                  <.change_priority id="change-priority" priority={@change.priority} />
                </:item>
                <:item title="Tags">
                  <.change_tags id="change-tags" tags={@change.tags} />
                </:item>
                <:item title="Approval">
                  <%= if @change.approved_version do %>
                    <span id="change-approval" class="flex flex-col gap-1">
                      <span>
                        Version <span id="change-approval-version">{@change.approved_version}</span>
                        <%= if @approval do %>
                          by
                          <span id="change-approval-mover">{member_email(@approval, @emails)}</span>
                        <% end %>
                      </span>
                      <span :if={@approval} id="change-approval-at" class="font-mono text-muted">
                        {format_time(@approval.inserted_at)}
                      </span>
                      <.not_given :if={!@approval} label="No recorded move" />
                    </span>
                  <% else %>
                    <span id="no-approval" class="text-muted">Not approved</span>
                  <% end %>
                </:item>
              </.list>
            </.panel>

            <.panel
              id="change-requests-panel"
              title="Change requests"
              icon="hero-arrows-right-left"
            >
              <p :if={@change_requests == []} id="no-change-requests" class="text-xs text-muted">
                No change request yet. One opened with this change's id shows here.
              </p>
              <ul :if={@change_requests != []} id="linked-change-requests" class="space-y-2">
                <li
                  :for={cr <- @change_requests}
                  id={"linked-cr-row-#{cr.number}"}
                  class="flex items-center gap-2 text-sm"
                >
                  <.text_link
                    id={"linked-cr-#{cr.number}"}
                    navigate={cr_path(@current_account, @project, cr.number)}
                  >
                    <span class="font-mono">#{cr.number}</span>
                  </.text_link>
                  <span id={"linked-cr-#{cr.number}-state"} class="inline-flex">
                    <.state_badge state={cr.state} />
                  </span>
                </li>
              </ul>
            </.panel>

            <.version_panel
              :if={@version}
              version={@version}
              approved?={@version.version == @change.approved_version}
              emails={@emails}
              stored_depends_on={@stored_depends_on}
              account={@current_account}
              project={@project}
            />
          </div>

          <.panel
            id="history-panel"
            title="History"
            icon="hero-clock"
            class="change-page-history change-panel-flush"
          >
            <p :if={@history == []} id="no-history" class="px-4 py-3 text-sm text-muted">
              No versions or moves yet.
            </p>
            <p
              :if={@editor && Enum.any?(@history, &match?({:version, _}, &1))}
              id="history-editor-note"
              class="border-b border-[var(--line-soft)] px-4 py-3 text-sm text-muted"
            >
              <span class="block max-w-[65ch]">
                <%= if @version do %>
                  While the editor is open, the version panel shows the draft's base, version {@version.version}. A version link here shows that version once the editor closes.
                <% else %>
                  While the editor is open, a version link here shows that version once the editor closes.
                <% end %>
              </span>
            </p>
            <ul id="history">
              <%= for entry <- @history do %>
                <%= case entry do %>
                  <% {:version, version} -> %>
                    <li id={"history-#{version.version}"} data-kind="version" class="change-event">
                      <span class="flex min-w-0 flex-wrap items-center gap-2">
                        <.link
                          patch={
                            version_path(@current_account, @project, @change_id, version, @latest)
                          }
                          class="run-row-id"
                          aria-current={@version && version.version == @version.version && "page"}
                        >
                          Version {version.version}
                        </.link>
                        <span :if={version.archived} data-role="archived" class="inline-flex">
                          <.status_badge>Archived</.status_badge>
                        </span>
                        <span
                          :if={version.version == @change.approved_version}
                          data-role="approved"
                          class="inline-flex"
                        >
                          <.status_badge kind="primary">Approved</.status_badge>
                        </span>
                        <span :if={@latest && version.version == @latest.version} class="inline-flex">
                          <.status_badge>Latest</.status_badge>
                        </span>
                        <span
                          :if={@version && version.version == @version.version}
                          data-role="viewed"
                          class="inline-flex"
                        >
                          <.status_badge>Viewed</.status_badge>
                        </span>
                      </span>
                      <span class="change-event-time">{format_time(version.inserted_at)}</span>
                      <span class="change-event-by">
                        <%= if dashboard_save?(version, @emails) do %>
                          <span data-role="dashboard">Saved in the dashboard</span>
                        <% else %>
                          Pushed
                        <% end %>
                        by {member_email(version, @emails)}
                        <span :if={version.commit}>
                          from commit <span class="font-mono">{short_sha(version.commit)}</span>
                        </span>
                      </span>
                    </li>
                  <% {:move, move} -> %>
                    <li id={"history-move-#{move.id}"} data-kind="move" class="change-event">
                      <span class="flex min-w-0 flex-wrap items-center gap-x-1.5 gap-y-1">
                        <%= if move.from_state do %>
                          <span data-role="from">{Actions.state_label(move.from_state)}</span>
                          <span aria-hidden="true" class="text-muted">→</span>
                          <span class="sr-only">to</span>
                        <% else %>
                          <span data-role="from">Created</span>
                          <span>in</span>
                        <% end %>
                        <span data-role="to">{Actions.state_label(move.to_state)}</span>
                      </span>
                      <span class="change-event-time">{format_time(move.inserted_at)}</span>
                      <span class="change-event-by">
                        {if move.from_state, do: "Moved by", else: "By"}
                        <span data-role="mover">{mover(move, @emails)}</span>
                        <span data-role="cause">{cause(move)}</span>
                        <.text_link
                          :if={move.change_request_number}
                          navigate={cr_path(@current_account, @project, move.change_request_number)}
                        >
                          <span class="font-mono">#{move.change_request_number}</span>
                        </.text_link>
                      </span>
                      <span :if={move.note} data-role="note" class="change-event-note">{move.note}</span>
                    </li>
                <% end %>
              <% end %>
            </ul>
            <div
              :if={@history_next}
              class="flex justify-center border-t border-[var(--line-soft)] p-3"
            >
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
        </div>

        <Actions.dialogs dialog={@dialog} />
      </div>
    </Editor.root>
    """
  end

  # Approve, Edit details and the Move menu. Approve is the move to
  # ready_for_agent; a page showing an older version links to the latest
  # instead, and an invalid version, which the server would refuse, gets a
  # quieter button. Move up and Move down place the change before the
  # change above it or after the one below it in its column, as the
  # card's menu does; Done and abandoned changes have neither.
  attr :change, :any, required: true
  attr :moves, :list, required: true
  attr :latest?, :boolean, required: true
  attr :invalid?, :boolean, required: true
  attr :latest_path, :string, required: true
  attr :pending?, :boolean, default: false
  attr :neighbors, :any, required: true

  defp change_actions(assigns) do
    {above, below} = assigns.neighbors

    assigns =
      assign(assigns,
        states: assigns.moves -- ~w(ready_for_agent abandoned),
        abandon?: "abandoned" in assigns.moves,
        up?: above != nil,
        down?: below != nil
      )

    ~H"""
    <%= if "ready_for_agent" in @moves do %>
      <.button
        :if={@latest?}
        id="approve"
        variant={if @invalid?, do: "outline", else: "primary"}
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
    <.button
      id="edit-change"
      variant="outline"
      size="sm"
      icon="hero-pencil-square"
      phx-click="edit"
      phx-value-id={@change.change_id}
    >
      Edit details
    </.button>
    <.menu
      :if={@states != [] or @abandon? or @up? or @down?}
      label="Move this change"
      position="end"
      trigger_class="ui-button ui-button-outline ui-button-sm"
      panel_class="right-0 z-20 mt-1 w-52"
    >
      <:trigger>Move <.icon name="hero-chevron-down-micro" class="size-4" /></:trigger>
      <li :if={@states != []} class="px-2.5 pb-0.5 pt-1.5 text-xs text-muted">Move to</li>
      <li :for={to <- @states}>
        <.move_item change={@change} to={to} pending?={@pending?}>
          {if @change.state == "abandoned", do: "Restore to Backlog", else: Actions.state_label(to)}
        </.move_item>
      </li>
      <li :if={@up? or @down?} class="px-2.5 pb-0.5 pt-1.5 text-xs text-muted">
        Order in {Actions.state_label(@change.state)}
      </li>
      <li :if={@up?}>
        <button id="move-up" type="button" class="menu-item" phx-click="place" phx-value-dir="up">
          <.icon name="hero-arrow-up-micro" class="size-4" /> Move up
        </button>
      </li>
      <li :if={@down?}>
        <button id="move-down" type="button" class="menu-item" phx-click="place" phx-value-dir="down">
          <.icon name="hero-arrow-down-micro" class="size-4" /> Move down
        </button>
      </li>
      <li :if={@abandon?} class="change-menu-apart">
        <.move_item change={@change} to="abandoned" pending?={@pending?}>Abandon</.move_item>
      </li>
    </.menu>
    """
  end

  attr :change, :any, required: true
  attr :to, :string, required: true
  attr :pending?, :boolean, required: true
  slot :inner_block, required: true

  defp move_item(assigns) do
    ~H"""
    <button
      id={"move-#{@to}"}
      type="button"
      class="menu-item"
      phx-click="move"
      phx-value-id={@change.change_id}
      phx-value-to={@to}
      disabled={@pending?}
    >
      {render_slot(@inner_block)}
    </button>
    """
  end

  # The version's validity beside the title, with its error count, as a
  # link that opens the Validation panel.
  attr :validation, :any, required: true

  defp validity(assigns) do
    assigns = assign(assigns, :errors, total(assigns.validation, "errors"))

    ~H"""
    <a
      id="change-validity"
      href="#validation-panel"
      phx-click={JS.set_attribute({"open", "open"}, to: "#validation-panel > details")}
      class="group inline-flex min-h-6 items-center gap-2"
    >
      <.validity_badge valid={@validation && @validation["valid"]} />
      <span
        :if={@errors > 0}
        class="text-base-content underline decoration-[var(--line)] underline-offset-2 group-hover:decoration-current"
      >{count_noun(@errors, "error")}</span>
    </a>
    """
  end

  # Starts open when the version has errors. The member's choice then lasts
  # through refreshes, and the id gives each version its own start.
  attr :version, :integer, required: true
  attr :validation, :any, required: true

  defp validation_panel(assigns) do
    ~H"""
    <div id="validation-panel" class="scroll-mt-4">
      <details
        id={"validation-version-#{@version}"}
        open={total(@validation, "errors") > 0}
        phx-mounted={JS.ignore_attributes(["open"])}
        class="section-card change-disclosure group"
      >
        <summary class="section-card-header">
          <.icon name="hero-check-badge" class="size-4 shrink-0" />
          <h2>Validation</h2>
          <span
            id="validation-summary"
            class="ml-auto font-sans text-xs font-normal normal-case tracking-normal text-muted"
          >
            {validation_summary(@validation)}
          </span>
          <.icon
            name="hero-chevron-right-mini"
            class="size-4 shrink-0 text-muted transition-transform group-open:rotate-90"
          />
        </summary>
        <div class="section-card-body">
          <%= if @validation do %>
            <p class="mb-4 max-w-[65ch] text-sm text-muted">
              <span :if={validated_at(@validation)} id="validation-at">
                Checked with the goodflows change rules at <span class="font-mono text-xs">{format_time(validated_at(@validation))}</span>.
              </span>
              The latest version is checked again when it moves to Ready for human or Ready for agent, and when it is pushed as archived.
            </p>
            <div class="space-y-4">
              <.findings
                id="validation-errors"
                title="Errors"
                none="No errors."
                items={@validation["errors"] || []}
                total={@validation["errors_total"]}
              />
              <.findings
                id="validation-warnings"
                title="Warnings"
                none="No warnings."
                items={@validation["warnings"] || []}
                total={@validation["warnings_total"]}
              />
            </div>
          <% else %>
            <p id="not-validated" class="max-w-[65ch] text-sm text-muted">
              This version has not been validated: it was stored before the server checked changes. Moving the change to Ready for human or Ready for agent checks its latest version.
            </p>
          <% end %>
        </div>
      </details>
    </div>
    """
  end

  defp validation_summary(nil), do: "Not checked"

  defp validation_summary(validation) do
    case {total(validation, "errors"), total(validation, "warnings")} do
      {0, 0} -> "No errors or warnings"
      {0, warnings} -> count_noun(warnings, "warning")
      {errors, 0} -> count_noun(errors, "error")
      {errors, warnings} -> "#{count_noun(errors, "error")}, #{count_noun(warnings, "warning")}"
    end
  end

  # The server keeps the full count when it stored fewer than it found.
  defp total(nil, _key), do: 0
  defp total(validation, key), do: validation["#{key}_total"] || length(validation[key] || [])

  # The opened version's own fields: what it declares and who pushed it,
  # then where it came from behind a disclosure.
  attr :version, :any, required: true
  attr :approved?, :boolean, required: true
  attr :emails, :map, required: true
  attr :stored_depends_on, :any, required: true
  attr :account, :any, required: true
  attr :project, :any, required: true

  defp version_panel(assigns) do
    ~H"""
    <.panel
      id="version-panel"
      title={"Version #{@version.version}"}
      icon="hero-information-circle"
      class="change-facts"
    >
      <.list>
        <:item title="Size">
          <span id="change-size">
            <span :if={@version.size} class="font-mono">{@version.size}</span>
            <.not_given :if={!@version.size} />
          </span>
        </:item>
        <:item title="Door">
          <span id="change-door">
            <span :if={@version.door} class="font-mono">{@version.door}</span>
            <.not_given :if={!@version.door} />
          </span>
        </:item>
        <:item title="Capabilities">
          <span id="change-capabilities" class="flex flex-wrap gap-1">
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
          <span id="change-depends-on" class="flex flex-col items-start gap-1">
            <%= case @version.depends_on do %>
              <% nil -> %>
                <.not_given />
              <% [] -> %>
                <.not_given label="None" />
              <% depends_on -> %>
                <%= for id <- depends_on do %>
                  <%= if id in @stored_depends_on do %>
                    <.text_link id={"depends-on-#{id}"} navigate={show_path(@account, @project, id)}>
                      <span class="font-mono">{id}</span>
                    </.text_link>
                  <% else %>
                    <span id={"depends-on-#{id}"}>
                      <span class="font-mono">{id}</span>
                      <span class="block text-muted">Not in this project</span>
                    </span>
                  <% end %>
                <% end %>
            <% end %>
          </span>
        </:item>
        <:item :if={link_list(@version, "tickets") != []} title="Tickets">
          <span id="change-tickets" class="flex flex-wrap gap-1">
            <.tag :for={ticket <- link_list(@version, "tickets")}>{ticket}</.tag>
          </span>
        </:item>
        <:item :if={link_list(@version, "threads") != []} title="Threads">
          <span id="change-threads" class="flex flex-col items-start gap-1">
            <.text_link :for={thread <- link_list(@version, "threads")} href={thread}>
              <span class="break-all">{thread}</span>
            </.text_link>
          </span>
        </:item>
        <:item title="Pushed by">
          <span class="flex flex-col gap-1">
            <span id="change-pusher">{member_email(@version, @emails)}</span>
            <span id="change-pushed-at" class="font-mono text-muted">
              {format_time(@version.inserted_at)}
            </span>
          </span>
        </:item>
      </.list>
      <details
        id="version-source"
        phx-mounted={JS.ignore_attributes(["open"])}
        class="change-disclosure group -ml-1 mt-2"
      >
        <summary class="flex min-h-6 items-center gap-1 text-xs text-muted hover:text-base-content">
          <.icon
            name="hero-chevron-right-mini"
            class="size-4 transition-transform group-open:rotate-90"
          /> Source and status
        </summary>
        <div class="ml-1 mt-2">
          <.list>
            <:item title="Commit">
              <span id="change-commit">
                <.tag :if={@version.commit}>{short_sha(@version.commit)}</.tag>
                <.not_given :if={!@version.commit} label="No commit" />
              </span>
            </:item>
            <:item title="Branch">
              <span id="change-branch">
                <span :if={@version.branch} class="font-mono">{@version.branch}</span>
                <.not_given :if={!@version.branch} label="Detached HEAD" />
              </span>
            </:item>
            <:item title="Checkout">
              <span id="change-dirty">{if @version.dirty, do: "Dirty", else: "Clean"}</span>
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
            <:item title="Approved">
              <span id="change-version-approved">{if @approved?, do: "Yes", else: "No"}</span>
            </:item>
            <:item title="Archived">
              <span id="change-version-archived">{if @version.archived, do: "Yes", else: "No"}</span>
            </:item>
          </.list>
        </div>
      </details>
    </.panel>
    """
  end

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
        <li :for={item <- @items} class="run-row">
          <span data-role="path">
            <.tag :if={item["path"]}>{item["path"]}</.tag>
            <span :if={!item["path"]} class="text-xs text-muted">No single file</span>
          </span>
          <span data-role="message" class="max-w-[65ch] break-words">{item["message"]}</span>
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

  # The front matter is closed until asked for: it is often longer than the
  # text it introduces.
  attr :id, :string, required: true
  attr :path, :string, required: true
  attr :text, :string, required: true

  defp file_body(assigns) do
    if Files.too_large?(assigns.text) do
      ~H"""
      <p data-role="too-large" class="max-w-[65ch] text-sm text-muted">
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
      <details
        :if={@front_matter}
        id={@id}
        phx-mounted={JS.ignore_attributes(["open"])}
        class="change-disclosure group"
      >
        <summary class="flex min-h-6 items-center gap-1 text-xs text-muted hover:text-base-content">
          <.icon
            name="hero-chevron-right-mini"
            class="size-4 transition-transform group-open:rotate-90"
          />
          {if @path == "change.md",
            do: "Front matter: goals, decisions and other fields",
            else: "Front matter"}
        </summary>
        <.code_block data-role="front-matter" class="mt-2">
          <:source>{@front_matter}</:source>
        </.code_block>
      </details>
      <div class="scenario-markdown change-document">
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

  # Why a move was made, after "Moved by" its mover; a member's own move
  # needs no more words. A change request's number follows its cause.
  defp cause(%{cause: "change_request"}), do: "for change request"
  defp cause(%{cause: "push", version: n}) when is_integer(n), do: "by pushing version #{n}"
  defp cause(%{cause: "push"}), do: "by a push"
  defp cause(%{version: n}) when is_integer(n), do: "at version #{n}"
  defp cause(_move), do: nil

  defp mover(%{cause: "change_request"}, _emails), do: "the server"
  defp mover(%{account_user_id: nil}, _emails), do: "a former member"
  defp mover(move, emails), do: member_email(move, emails)

  # Edit files, Write the change, or why neither is offered.
  attr :offer, :any, required: true
  attr :latest_path, :string, required: true

  defp edit_offer(assigns) do
    ~H"""
    <%= case @offer do %>
      <% :edit -> %>
        <.button
          id="edit-content"
          variant="outline"
          size="sm"
          class="-my-1"
          icon="hero-pencil-square"
          phx-click="edit_content"
        >
          Edit files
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
        <p id="edit-unavailable" class="max-w-[65ch] text-sm text-muted">
          <%= case reason do %>
            <% :not_latest -> %>
              Only the latest version can be edited.
              <.text_link patch={@latest_path}>Open the latest version to edit it</.text_link>
            <% :abandoned_empty -> %>
              This change is Abandoned and has no content, so it cannot be written. Restore it to Backlog to write it.
            <% {:state, state} -> %>
              {no_edit_reason(state)}
          <% end %>
        </p>
    <% end %>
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
