defmodule GoodFlowsWeb.StoredChangeLive.Index do
  @moduledoc """
  Lists a project's stored goodflows changes by `updated_at` newest first,
  then id, 50 per page with Load more. The state filter
  (`?state=open|done|abandoned|all`, default and fallback `open`:
  `backlog` through `in_review`) lives in the URL, beside the work
  filters: `?tag=` (tag names, a change must have all of them, matched
  ignoring case), `?priority=` (one or more priorities) and `?assignee=`
  (a member's email, or `none` for unassigned changes). A tag, priority
  or assignee the project does not have is dropped, never an error.

  Each row shows the change's title, state, whether its latest version
  is valid, invalid or not validated (`valid`), assignee, priority,
  colored tags and updated time, the latest version's listing fields, or that
  the change has no content yet, and the change requests of the project
  with that change id. Every account member can view it; it writes
  nothing.

  The page refreshes 500 ms after a project event, keeping the filters
  and every loaded row.
  """
  use GoodFlowsWeb, :live_view

  alias GoodFlowsWeb.Breadcrumbs

  import GoodFlowsWeb.ChangeRequestComponents, only: [state_badge: 1, format_time: 1]
  import GoodFlowsWeb.StoredChangeComponents

  alias GoodFlows.Accounts
  alias GoodFlows.ChangeTags
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Projects
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.Change

  @page_size 50
  @max_page_size 200
  @refresh_ms 500
  @filters ~w(open done abandoned all)
  @open ~w(backlog ready_for_human ready_for_agent in_progress in_review)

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
           page_title: "Changes · #{project.slug}",
           active_nav: :projects,
           project: project,
           breadcrumbs: [
             %{label: "Dashboard", to: ~p"/dashboard/accounts/#{account.slug}"},
             %{label: "Projects", to: ~p"/dashboard/accounts/#{account.slug}/projects"},
             Breadcrumbs.project(account, project),
             %{label: "Changes"}
           ],
           refresh_scheduled: false
         )
         |> stream_configure(:changes, dom_id: &"changes-row-#{&1.id}")}

      {:error, :not_found} ->
        {:ok,
         socket
         |> put_flash(:error, "Project #{slug} not found. Pick a project of this account.")
         |> push_navigate(to: ~p"/dashboard/accounts/#{account.slug}/projects")}
    end
  end

  @impl true
  def handle_params(_params, _uri, socket) when not is_map_key(socket.assigns, :project),
    do: {:noreply, socket}

  def handle_params(params, _uri, socket) do
    filter = if params["state"] in @filters, do: params["state"], else: "open"
    raw = Map.new(~w(tag priority assignee), &{&1, text_param(params[&1])})

    {:noreply,
     socket
     |> assign(filter: filter, raw: raw)
     |> load_rows(@page_size)
     |> init_filter_bar()}
  end

  defp text_param(value) when is_binary(value) and value != "", do: value
  defp text_param(_value), do: nil

  @impl true
  def render(assigns) do
    ~H"""
    <div class="mx-auto max-w-5xl space-y-4 lg:space-y-6">
      <.header icon="hero-document-duplicate">
        Changes
        <:subtitle>
          Goodflows changes pushed to <code>{@project.slug}</code>, planned before or while a change request builds them.
        </:subtitle>
      </.header>

      <div id="changes-filter">
        <LiveFilter.bar filter={@livefilter} theme={:neutral} variant={:neutral} />
      </div>

      <.table id="changes" rows={@streams.changes} empty={@row_count == 0}>
        <:col :let={{_id, row}} label="Change">
          <.link
            id={"change-link-#{row.id}"}
            navigate={show_path(@current_account, @project, row.id)}
            class="block break-all font-mono text-sm font-medium hover:underline"
          >
            {row.id}
          </.link>
          <span id={"change-title-#{row.id}"} class="mt-1 block break-words text-sm text-muted">
            {row.change.title}
          </span>
          <.change_tags id={"change-tags-#{row.id}"} tags={row.change.tags} class="mt-2" />
        </:col>
        <:col :let={{_id, row}} label="State">
          <span id={"change-state-#{row.id}"}>
            <.change_status_badge status={row.change.state} />
          </span>
        </:col>
        <:col :let={{_id, row}} label="Validity">
          <span id={"change-validity-#{row.id}"}>
            <.validity_badge valid={row.change.valid} />
          </span>
        </:col>
        <:col :let={{_id, row}} label="Assignee · priority">
          <span class="block">
            <.change_assignee id={"change-assignee-#{row.id}"} assignee={row.change.assignee} />
          </span>
          <span class="mt-1 block">
            <.change_priority id={"change-priority-#{row.id}"} priority={row.change.priority} />
          </span>
        </:col>
        <:col :let={{_id, row}} label="Size · door" class="text-xs">
          <span id={"change-size-#{row.id}"} class="block">
            <span :if={row.change.size} class="font-mono">{row.change.size}</span>
            <span :if={!row.change.size} class="text-muted">—</span>
          </span>
          <span id={"change-door-#{row.id}"} class="mt-1 block">
            <span :if={row.change.door} class="font-mono">{row.change.door}</span>
            <span :if={!row.change.door} class="text-muted">—</span>
          </span>
        </:col>
        <:col :let={{_id, row}} label="Capabilities">
          <span id={"change-capabilities-#{row.id}"} class="flex flex-wrap gap-1">
            <.tag :for={capability <- row.change.capabilities || []}>{capability}</.tag>
            <span :if={row.change.capabilities in [nil, []]} class="text-xs text-muted">—</span>
          </span>
        </:col>
        <:col :let={{_id, row}} label="Version" class="font-mono text-xs">
          <span id={"change-version-#{row.id}"} class="block">
            <%= if row.change.latest_version do %>
              {row.change.latest_version}
            <% else %>
              <span class="whitespace-nowrap font-sans text-muted">No content yet</span>
            <% end %>
          </span>
          <span :if={row.change.last_pushed_at} class="mt-1 block text-muted">
            Pushed
            <span id={"change-pushed-#{row.id}"}>{format_time(row.change.last_pushed_at)}</span>
          </span>
        </:col>
        <:col :let={{_id, row}} label="Updated" class="font-mono text-xs text-muted">
          <span id={"change-updated-#{row.id}"}>{format_time(row.change.updated_at)}</span>
        </:col>
        <:col :let={{_id, row}} label="Change requests">
          <ul id={"change-#{row.id}-crs"} class="space-y-1">
            <li :for={cr <- row.change_requests} class="flex items-center gap-2">
              <.text_link
                id={"change-#{row.id}-cr-#{cr.number}"}
                navigate={cr_path(@current_account, @project, cr.number)}
              >
                #{cr.number}
              </.text_link>
              <span id={"change-#{row.id}-cr-#{cr.number}-state"}>
                <.state_badge state={cr.state} />
              </span>
            </li>
            <li :if={row.change_requests == []} class="text-xs text-muted">None</li>
          </ul>
        </:col>
        <:empty_state>
          <%= if @any_changes? do %>
            <.empty_state
              id="changes-filter-empty"
              icon="hero-document-duplicate"
              title={"No #{String.downcase(filter_label(@filter))} changes#{if @work_filters? , do: " match", else: ""}"}
            >
              No stored change of this project matches {filter_description(@filter, @work)}. Show all changes to see the others.
              <:actions>
                <.button
                  id="empty-show-all"
                  variant="outline"
                  patch={list_path(@current_account, @project, "all")}
                >
                  Show all
                </.button>
              </:actions>
            </.empty_state>
          <% else %>
            <.push_empty_state id="changes-empty" account={@current_account} />
          <% end %>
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
    {rows, next} = fetch(socket, %{"limit" => @page_size, "cursor" => socket.assigns.next_cursor})

    {:noreply,
     socket
     |> assign(row_count: socket.assigns.row_count + length(rows), next_cursor: next)
     |> stream(:changes, rows)}
  end

  @impl true
  def handle_info({:livefilter, :updated, params}, socket) do
    %{current_account: account, project: project} = socket.assigns

    query =
      Enum.reject(
        [
          state: params["state"] || "open",
          tag: joined(params["tag"]),
          priority: joined(params["priority"]),
          assignee: text_param(params["assignee"])
        ],
        fn {_key, value} -> value == nil end
      )

    {:noreply,
     push_patch(socket,
       to:
         ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/changes" <>
           "?" <> URI.encode_query(query, :rfc3986)
     )}
  end

  def handle_info({:project_event, _project_id}, %{assigns: %{refresh_scheduled: true}} = socket),
    do: {:noreply, socket}

  def handle_info({:project_event, _project_id}, socket) do
    Process.send_after(self(), :refresh, @refresh_ms)
    {:noreply, assign(socket, refresh_scheduled: true)}
  end

  def handle_info(:refresh, socket) do
    socket = assign(socket, refresh_scheduled: false)
    {:noreply, load_rows(socket, max(socket.assigns.row_count, @page_size))}
  end

  defp load_rows(socket, count) do
    socket = resolve_work(socket)
    {rows, next} = fetch_rows(socket, count, nil, [])

    socket
    |> assign(
      row_count: length(rows),
      next_cursor: next,
      any_changes?:
        rows != [] or
          socket.assigns.project |> StoredChanges.state_counts() |> Map.values() |> Enum.sum() >
            0
    )
    |> stream(:changes, rows, reset: true)
  end

  defp fetch_rows(socket, remaining, cursor, acc) do
    params = %{"limit" => min(remaining, @max_page_size)}
    params = if cursor, do: Map.put(params, "cursor", cursor), else: params
    {rows, next} = fetch(socket, params)
    acc = acc ++ rows
    remaining = remaining - length(rows)

    if remaining > 0 and next != nil,
      do: fetch_rows(socket, remaining, next, acc),
      else: {acc, next}
  end

  defp fetch(socket, params) do
    page = list_page(socket, params, true)

    rows =
      Enum.map(
        page.changes,
        &%{
          id: &1.change_id,
          change: &1,
          change_requests: Map.get(page.change_requests, &1.change_id, [])
        }
      )

    {rows, page.next_cursor}
  end

  defp list_page(socket, params, retry?) do
    opts =
      case socket.assigns.filter do
        "open" -> [states: @open]
        "done" -> [states: ~w(done)]
        "abandoned" -> [states: ~w(abandoned)]
        "all" -> []
      end

    case StoredChanges.list(
           socket.assigns.project,
           Map.merge(params, work_params(socket.assigns.work)),
           opts
         ) do
      {:ok, page} ->
        page

      # A tag or member of the filters went away after they were resolved:
      # resolve them again, which drops it.
      {:error, _changeset} when retry? ->
        socket |> resolve_work() |> list_page(params, false)
    end
  end

  # The work filters of the URL, each kept only when the project has it:
  # tag names as the tags are named, priorities, and a member's email as
  # stored, or none.
  defp resolve_work(socket) do
    %{project: project, current_account: account, raw: raw} = socket.assigns
    tags = project |> ChangeTags.list() |> Enum.map(& &1.name)
    emails = account |> Accounts.member_emails() |> Map.values() |> Enum.sort()
    by_lower = Map.new(tags, &{String.downcase(&1), &1})

    tag =
      raw["tag"]
      |> split()
      |> Enum.flat_map(&List.wrap(by_lower[String.downcase(&1)]))
      |> Enum.uniq()

    priority =
      raw["priority"] |> split() |> Enum.filter(&(&1 in Change.priorities())) |> Enum.uniq()

    assignee =
      case raw["assignee"] do
        nil -> nil
        "none" -> "none"
        email -> Enum.find(emails, &(String.downcase(&1) == String.downcase(email)))
      end

    work = %{tag: tag, priority: priority, assignee: assignee}

    assign(socket,
      tag_names: tags,
      member_emails: emails,
      work: work,
      work_filters?: tag != [] or priority != [] or assignee != nil
    )
  end

  defp split(nil), do: []
  defp split(text), do: text |> String.split(",") |> Enum.map(&String.trim/1)

  defp work_params(work) do
    Map.reject(
      %{
        "tag" => if(work.tag != [], do: Enum.join(work.tag, ",")),
        "priority" => if(work.priority != [], do: Enum.join(work.priority, ",")),
        "assignee" => work.assignee
      },
      fn {_key, value} -> value == nil end
    )
  end

  # The bar's value of a multi-value filter (`cs.{a,b}`, `ov.{a,b}`,
  # `in.(a,b)`) or a plain value, as the URL's comma-joined list.
  defp joined(nil), do: nil

  defp joined(value) when is_binary(value) do
    values =
      case Regex.run(~r/\A(?:cs|ov|in)\.[{(](.*)[})]\z/s, value) do
        [_, inner] -> inner
        nil -> value
      end

    text_param(values)
  end

  defp joined(_value), do: nil

  defp init_filter_bar(socket) do
    %{filter: filter, work: work, tag_names: tags, member_emails: emails} = socket.assigns

    tag =
      LiveFilter.multi_select(:tag,
        label: "Tags",
        options: Enum.map(tags, &{&1, &1}),
        operators: [:cs],
        default_operator: :cs
      )

    priority =
      LiveFilter.multi_select(:priority,
        label: "Priority",
        options: Enum.map(Enum.reverse(Change.priorities()), &{priority_label(&1), &1}),
        operators: [:ov],
        default_operator: :ov
      )

    assignee =
      LiveFilter.select(:assignee,
        label: "Assignee",
        options: [{"Unassigned", "none"} | Enum.map(emails, &{&1, &1})],
        custom_param: "assignee",
        operators: [:eq],
        default_operator: :eq
      )

    filters =
      [LiveFilter.Filter.new(state_filter(), :eq, filter)] ++
        if(work.tag != [], do: [LiveFilter.Filter.new(tag, :cs, work.tag)], else: []) ++
        if(work.priority != [],
          do: [LiveFilter.Filter.new(priority, :ov, work.priority)],
          else: []
        ) ++
        if work.assignee, do: [LiveFilter.Filter.new(assignee, :eq, work.assignee)], else: []

    LiveFilter.init(socket, [state_filter(), tag, priority, assignee], filters)
  end

  # Names the state filter and each work filter set, for the empty state.
  defp filter_description(filter, work) do
    parts =
      ["the #{filter_label(filter)} filter"] ++
        if(work.tag != [], do: ["tags #{Enum.join(work.tag, ", ")}"], else: []) ++
        if(work.priority != [],
          do: ["priority #{Enum.map_join(work.priority, " or ", &priority_label/1)}"],
          else: []
        ) ++
        case work.assignee do
          nil -> []
          "none" -> ["no assignee"]
          email -> ["assignee #{email}"]
        end

    Enum.join(parts, " with ")
  end

  # A chip that is always shown and always set: picking a state patches
  # `?state=`, and Clear all returns to the default, open.
  defp state_filter do
    LiveFilter.select(:state,
      label: "State",
      options: Enum.map(@filters, &{filter_label(&1), &1}),
      custom_param: "state",
      default_visible: true,
      default_value: "open"
    )
  end

  defp filter_label("open"), do: "Open"
  defp filter_label("done"), do: "Done"
  defp filter_label("abandoned"), do: "Abandoned"
  defp filter_label("all"), do: "All"

  defp list_path(account, project, filter),
    do: ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/changes?state=#{filter}"

  defp show_path(account, project, change_id),
    do: ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/changes/#{change_id}"

  defp cr_path(account, project, number),
    do: ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/change-requests/#{number}"
end
