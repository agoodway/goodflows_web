defmodule GoodFlowsWeb.StoredChangeLive.Index do
  @moduledoc """
  The Changes page of a project: the board, or with `?view=list` the
  list. Any other `view` shows the board.

  The board has the columns Backlog, Ready for human, Ready for agent, In
  progress, In review and Done. Every column but Done shows its first 50
  changes in the project's board order (`sort=rank`) with Load more; Done
  shows its 50 changes most recently moved into `done` (`done_at`) newest
  first, with Load more. A card shows the change's title, id, tags,
  type, priority, validity, assignee and linked change requests, with an unset
  field left to assistive technology, and a menu with
  Move to (only the moves the server would allow,
  `GoodFlowsWeb.StoredChangeLive.Actions.offered_moves/2`), Move up and
  Move down (not in Done), and Edit. Dragging a card (the colocated
  `.Board` hook) sends the same actions: a drop into another column sends
  the move, then a placement beside the card it was dropped next to; a
  drop within a column sends the placement. A drop into or out of In
  progress, In review or Done, within Done, or of a change with no
  version into Ready for human or Ready for agent sends nothing and says
  why. The board takes the list's tag, assignee and priority filters, kept
  in the URL, and orders among the cards shown.

  The list shows the project's stored changes by `updated_at` newest
  first, then id, 50 per page with Load more. The state filter
  (`?state=open|done|abandoned|all`, default and fallback `open`:
  `backlog` through `in_review`) lives in the URL, beside the work
  filters: `?tag=` (tag names, a change must have all of them, matched
  ignoring case), `?priority=` (one or more priorities) and `?assignee=`
  (a member's email, or `none` for unassigned changes). A tag, priority
  or assignee the project does not have is dropped, never an error. Each
  row shows the change's title, id and colored tags with the latest
  version's listing fields, or its type and that it has no content yet,
  under them, then its state with its change requests, its priority, its
  assignee and its updated time.

  Both have New change and a link to the project's tags page. Writes go
  through `GoodFlowsWeb.StoredChangeLive.Actions` as the signed-in member.
  The page refreshes 500 ms after a project event, keeping the filters,
  every loaded card or row, and an open dialog.
  """
  use GoodFlowsWeb, :live_view

  alias GoodFlowsWeb.ArchivedProject
  alias GoodFlowsWeb.Breadcrumbs

  import GoodFlowsWeb.ChangeRequestComponents, only: [state_badge: 1, format_time: 1]
  import GoodFlowsWeb.StoredChangeComponents

  alias GoodFlows.Accounts
  alias GoodFlows.ChangeTags
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Projects
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.Change
  alias GoodFlowsWeb.StoredChangeLive.Actions

  @page_size 50
  @max_page_size 200
  @refresh_ms 500
  @filters ~w(open done abandoned all)
  @open ~w(backlog ready_for_human ready_for_agent in_progress in_review)
  @columns ~w(backlog ready_for_human ready_for_agent in_progress in_review done)
  @driven ~w(in_progress in_review done)
  # Refused while the project is archived (`GoodFlowsWeb.ArchivedProject`).
  @write_events ~w(drop place move confirm_move edit save_edit create_tag new_change
                   create_change)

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
           refresh_scheduled: false,
           view: :board,
           columns: %{}
         )
         |> Actions.init()
         |> ArchivedProject.guard(@write_events)
         |> stream_configure(:changes, dom_id: &"changes-row-#{&1.id}")
         |> configure_columns()}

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
    view = if params["view"] == "list", do: :list, else: :board

    {:noreply,
     socket
     |> assign(filter: filter, raw: raw, view: view, columns: %{}, row_count: 0)
     |> load()
     |> init_filter_bar()}
  end

  defp configure_columns(socket) do
    Enum.reduce(@columns, socket, fn state, socket ->
      stream_configure(socket, column_stream(state), dom_id: &"card-#{&1.id}")
    end)
  end

  defp column_stream("backlog"), do: :column_backlog
  defp column_stream("ready_for_human"), do: :column_ready_for_human
  defp column_stream("ready_for_agent"), do: :column_ready_for_agent
  defp column_stream("in_progress"), do: :column_in_progress
  defp column_stream("in_review"), do: :column_in_review
  defp column_stream("done"), do: :column_done

  defp load(%{assigns: %{view: :list}} = socket),
    do: load_rows(socket, max(Map.get(socket.assigns, :row_count, 0), @page_size))

  defp load(socket), do: load_board(socket)

  defp text_param(value) when is_binary(value) and value != "", do: value
  defp text_param(_value), do: nil

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-4 lg:space-y-6">
      <.header icon="hero-document-duplicate">
        Changes
        <:subtitle>
          Goodflows changes of <code>{@project.slug}</code>, planned before or while a change request builds them.
        </:subtitle>
        <:actions>
          <nav aria-label="Changes view" class="view-switch">
            <.link
              id="view-board"
              patch={changes_path(@current_account, @project, %{})}
              aria-current={@view == :board && "page"}
            >
              <.icon name="hero-view-columns-micro" class="size-4" /> Board
            </.link>
            <.link
              id="view-list"
              patch={changes_path(@current_account, @project, %{view: "list"})}
              aria-current={@view == :list && "page"}
            >
              <.icon name="hero-list-bullet-micro" class="size-4" /> List
            </.link>
          </nav>
          <.button
            id="tags-link"
            variant="outline"
            size="sm"
            icon="hero-tag"
            navigate={~p"/dashboard/accounts/#{@current_account.slug}/projects/#{@project.slug}/tags"}
          >
            Tags
          </.button>
          <.button
            :if={!@project_archived?}
            id="new-change"
            variant="primary"
            size="sm"
            icon="hero-plus"
            phx-click="new_change"
          >
            New change
          </.button>
        </:actions>
      </.header>

      <div id="changes-filter">
        <LiveFilter.bar filter={@livefilter} theme={:neutral} variant={:neutral} />
      </div>

      {if @view == :board, do: board(assigns), else: change_list(assigns)}

      <Actions.dialogs dialog={@dialog} />
    </div>
    """
  end

  defp change_list(assigns) do
    ~H"""
    <div class="changes-list">
      <.table id="changes" rows={@streams.changes} empty={@row_count == 0}>
        <:col :let={{_id, row}} label="Change" class="changes-list-change">
          <.link
            id={"change-link-#{row.id}"}
            navigate={show_path(@current_account, @project, row.id)}
            class="change-name"
          >
            <span id={"change-title-#{row.id}"} class="change-name-title">{row.change.title}</span>
          </.link>
          <.change_id copy_id={"change-copy-#{row.id}"} id={row.id} />
          <.change_tags id={"change-tags-#{row.id}"} tags={row.change.tags} class="mt-2" quiet />
          <div class="changes-list-meta">
            <.change_type id={"change-type-#{row.id}"} of={row.change} />
            <span id={"change-version-#{row.id}"}>
              {if row.change.latest_version,
                do: "Version #{row.change.latest_version}",
                else: "No content yet"}
            </span>
            <span id={"change-validity-#{row.id}"} class={!row.change.latest_version && "sr-only"}>
              <.validity_badge valid={row.change.valid} quiet />
            </span>
            <span :if={row.change.last_pushed_at}>
              Pushed
              <span id={"change-pushed-#{row.id}"} class="font-mono">{format_time(
                row.change.last_pushed_at
              )}</span>
            </span>
          </div>
          <div :if={row.change.latest_version} class="changes-list-meta">
            <.version_field id={"change-size-#{row.id}"} label="Size" value={row.change.size} />
            <.version_field id={"change-door-#{row.id}"} label="Door" value={row.change.door} />
            <.version_field
              id={"change-capabilities-#{row.id}"}
              label="Capabilities"
              value={
                row.change.capabilities not in [nil, []] && Enum.join(row.change.capabilities, ", ")
              }
            />
          </div>
        </:col>
        <:col :let={{_id, row}} label="State">
          <span id={"change-state-#{row.id}"}>
            <.change_status_badge status={row.change.state} />
          </span>
          <ul
            :if={row.change_requests != []}
            id={"change-#{row.id}-crs"}
            class="change-crs"
            aria-label="Change requests"
          >
            <li :for={cr <- row.change_requests}>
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
          </ul>
        </:col>
        <:col :let={{_id, row}} label="Priority">
          <.change_priority id={"change-priority-#{row.id}"} priority={row.change.priority} quiet />
        </:col>
        <:col :let={{_id, row}} label="Assignee" class="changes-list-assignee">
          <.change_assignee id={"change-assignee-#{row.id}"} assignee={row.change.assignee} quiet />
        </:col>
        <:col :let={{_id, row}} label="Updated" class="changes-list-updated">
          <span id={"change-updated-#{row.id}"}>{format_time(row.change.updated_at)}</span>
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
            <.push_empty_state
              id="changes-empty"
              account={@current_account}
              new_change={!@project_archived?}
            />
          <% end %>
        </:empty_state>
      </.table>

      <div :if={@next_cursor} class="mt-4 flex justify-center">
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

  # A change's id under its title. It sits outside the title's link, so copying
  # it does not open the change.
  attr :id, :string, required: true
  attr :copy_id, :string, required: true

  defp change_id(assigns) do
    ~H"""
    <div class="change-name-id">
      <span>{@id}</span>
      <.copy_button id={@copy_id} value={@id} label={"Copy change id #{@id}"} />
    </div>
    """
  end

  # A field of the latest version beside its label. An unset one is only read
  # by assistive technology.
  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :value, :any, required: true

  defp version_field(assigns) do
    ~H"""
    <span id={@id} class={["break-words", !@value && "sr-only"]}>
      {@label}
      <span :if={@value} class="font-mono">{@value}</span>
      <span :if={!@value}>not given</span>
    </span>
    """
  end

  defp board(assigns) do
    assigns = assign(assigns, :driven, @driven)

    ~H"""
    <%= if @any_changes? do %>
      <div :if={@board_empty? and @work_filters?} id="board-filter-empty">
        <.notice kind="info">
          No change matches {work_description(@work)}. Clear the filters to see every change.
        </.notice>
      </div>
      <div
        id="board"
        phx-hook=".Board"
        class="change-board"
        style={"--board-columns: #{column_widths(@columns)}"}
        aria-describedby="board-help"
      >
        <p id="board-help" class="sr-only">
          Drag a card to another column to move it, or within a column to order it. Each card's menu offers the same moves.
        </p>
        <section
          :for={state <- @column_states}
          id={"column-#{state}"}
          class={["board-column", rail?(@columns, state) && "board-column-rail"]}
          data-state={state}
          aria-labelledby={"column-#{state}-title"}
        >
          <header class="board-column-header">
            <h2 id={"column-#{state}-title"}>{Actions.state_label(state)}</h2>
            <span :if={@columns[state].ids != []} class="board-column-count" title="Cards shown">
              {length(@columns[state].ids)}
            </span>
          </header>
          <div class="board-column-body">
            <ol id={"column-#{state}-cards"} phx-update="stream" class="board-column-cards">
              <li
                :for={{dom_id, card} <- @streams[column_stream(state)]}
                id={dom_id}
                data-change-id={card.id}
                draggable={if @project_archived?, do: "false", else: "true"}
                class={["board-card", MapSet.member?(@pending, card.id) && "board-card-pending"]}
              >
                <.card
                  card={card}
                  state={state}
                  account={@current_account}
                  project={@project}
                  pending?={MapSet.member?(@pending, card.id)}
                  archived?={@project_archived?}
                />
              </li>
            </ol>
            <div :if={@columns[state].next} class="board-column-more">
              <.button
                id={"column-#{state}-more"}
                variant="ghost"
                size="sm"
                phx-click="load_more_column"
                phx-value-state={state}
                phx-disable-with="Loading…"
              >
                Load more
              </.button>
            </div>
            <p :if={state in @driven} class="board-column-note">
              Change requests move changes here.
            </p>
          </div>
        </section>
      </div>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".Board">
        // Drag and drop for the board's cards. It never moves a card
        // itself: a drop pushes "drop" with the card, the column and the
        // visible card it landed before or after, and the server's
        // re-render puts every card where the server has it. Re-rendering
        // the columns re-inserts their cards, which drops focus: a blur
        // that no pointer press or focus move caused puts focus back on
        // the element with the same id. After a move or placement the
        // server pushes "focus_card" for the card's link, since the menu
        // button that had focus is gone.
        export default {
          mounted() {
            this.dragged = null;
            this.pointerAt = 0;
            this.onPointer = () => { this.pointerAt = performance.now(); };
            window.addEventListener("pointerdown", this.onPointer, true);
            this.handleEvent("focus_card", ({id}) => {
              const link = document.getElementById(`card-${id}-link`);
              if (link) link.focus();
            });
            this.el.addEventListener("focusout", e => {
              const id = e.target.id;
              if (!id || e.relatedTarget || performance.now() - this.pointerAt < 500) return;
              requestAnimationFrame(() => {
                const active = document.activeElement;
                if (active && active !== document.body) return;
                const el = document.getElementById(id);
                if (el) el.focus();
              });
            });
            // Re-inserting a card also closes its open menu, with no toggle
            // event: open it again before focus goes back into it.
            this.menu = null;
            this.el.addEventListener("toggle", e => {
              if (e.newState === "open") this.menu = e.target.id;
              else if (this.menu === e.target.id) this.menu = null;
            }, true);
            this.observer = new MutationObserver(() => {
              if (!this.menu) return;
              const menu = document.getElementById(this.menu);
              if (!menu) this.menu = null;
              else if (!menu.matches(":popover-open")) menu.showPopover();
            });
            this.observer.observe(this.el, {childList: true, subtree: true});
            const marker = (el, side) => {
              this.el.querySelectorAll("[data-drop]").forEach(m => m.removeAttribute("data-drop"));
              if (el) el.setAttribute("data-drop", side);
            };
            this.el.addEventListener("dragstart", e => {
              const card = e.target.closest("[data-change-id]");
              if (!card) return;
              this.dragged = card.dataset.changeId;
              e.dataTransfer.effectAllowed = "move";
              e.dataTransfer.setData("text/plain", this.dragged);
              card.setAttribute("data-dragging", "");
            });
            this.el.addEventListener("dragend", e => {
              const card = e.target.closest("[data-change-id]");
              if (card) card.removeAttribute("data-dragging");
              marker(null);
              this.dragged = null;
            });
            const spot = e => {
              const column = e.target.closest("[data-state]");
              if (!column) return null;
              const cards = [...column.querySelectorAll("[data-change-id]")]
                .filter(c => c.dataset.changeId !== this.dragged);
              const list = column.querySelector(".board-column-cards");
              if (cards.length && getComputedStyle(list).gridTemplateColumns.includes(" "))
                return pairSpot(e, column, cards);
              const below = cards.find(c => {
                const box = c.getBoundingClientRect();
                return e.clientY < box.top + box.height / 2;
              });
              if (below) return {column, card: below, side: "before"};
              const last = cards[cards.length - 1];
              return {column, card: last || column, side: last ? "after" : "into"};
            };
            // A wide column shows its cards two across, read row by row.
            const pairSpot = (e, column, cards) => {
              const rowOf = card => cards.filter(c => c.offsetTop === card.offsetTop);
              const inRow = cards.find(c =>
                rowOf(c).some(r => e.clientY < r.getBoundingClientRect().bottom));
              const row = rowOf(inRow || cards[cards.length - 1]);
              const right = row.find(c => {
                const box = c.getBoundingClientRect();
                return e.clientX < box.left + box.width / 2;
              });
              return right
                ? {column, card: right, side: "before", mark: "left"}
                : {column, card: row[row.length - 1], side: "after", mark: "right"};
            };
            this.el.addEventListener("dragover", e => {
              if (!this.dragged) return;
              const at = spot(e);
              if (!at) return;
              e.preventDefault();
              e.dataTransfer.dropEffect = "move";
              marker(at.card, at.mark || at.side);
            });
            this.el.addEventListener("drop", e => {
              if (!this.dragged) return;
              const at = spot(e);
              marker(null);
              if (!at) return;
              e.preventDefault();
              const payload = {id: this.dragged, to: at.column.dataset.state};
              if (at.side === "before") payload.before = at.card.dataset.changeId;
              if (at.side === "after") payload.after = at.card.dataset.changeId;
              this.dragged = null;
              this.pushEvent("drop", payload);
            });
          },
          destroyed() {
            this.observer.disconnect();
            window.removeEventListener("pointerdown", this.onPointer, true);
          }
        }
      </script>
    <% else %>
      <.push_empty_state
        id="changes-empty"
        account={@current_account}
        new_change={!@project_archived?}
      />
    <% end %>
    """
  end

  # A column with cards takes the free width; an empty one is a rail.
  defp column_widths(columns) do
    Enum.map_join(@columns, " ", fn state ->
      cond do
        rail?(columns, state) -> "2.75rem"
        columns[state].ids == [] -> "minmax(7rem, 1fr)"
        true -> "minmax(11rem, 1fr)"
      end
    end)
  end

  # An empty column folds to a rail with its name, unless the whole board is empty.
  defp rail?(columns, state),
    do: columns[state].ids == [] and Enum.any?(columns, fn {_, c} -> c.ids != [] end)

  attr :card, :map, required: true
  attr :state, :string, required: true
  attr :account, :any, required: true
  attr :project, :any, required: true
  attr :pending?, :boolean, default: false
  attr :archived?, :boolean, default: false

  defp card(assigns) do
    assigns =
      assign(assigns,
        id: assigns.card.id,
        change: assigns.card.change,
        moves: Actions.offered_moves(assigns.card.change, assigns.card.change_requests)
      )

    ~H"""
    <div class="board-card-head">
      <.link
        id={"card-#{@id}-link"}
        navigate={show_path(@account, @project, @id)}
        class="change-name"
        draggable="false"
      >
        <span id={"card-#{@id}-title"} class="change-name-title">{@change.title}</span>
      </.link>
      <.change_id copy_id={"card-#{@id}-copy"} id={@id} />
      <.popover
        :if={!@archived?}
        id={"card-#{@id}-menu"}
        align="end"
        arrow={false}
        class="board-card-panel"
      >
        <:trigger
          variant="ghost"
          size="sm"
          class="board-card-menu"
          aria-label={"Actions for #{@id}"}
        >
          <.icon name="hero-ellipsis-horizontal-micro" class="size-4" />
        </:trigger>
        <ul>
          <li :if={@moves != []} class="board-menu-title">Move to</li>
          <li :for={to <- @moves}>
            <button
              id={"card-#{@id}-move-#{to}"}
              type="button"
              class="menu-item"
              phx-click={JS.push("move") |> hide_popover("card-#{@id}-menu")}
              phx-value-id={@id}
              phx-value-to={to}
              disabled={@pending?}
            >
              {Actions.state_label(to)}
            </button>
          </li>
          <li :if={@state != "done" and not @card.first?}>
            <button
              id={"card-#{@id}-up"}
              type="button"
              class="menu-item"
              phx-click={JS.push("place") |> hide_popover("card-#{@id}-menu")}
              phx-value-id={@id}
              phx-value-dir="up"
            >
              Move up
            </button>
          </li>
          <li :if={@state != "done" and not @card.last?}>
            <button
              id={"card-#{@id}-down"}
              type="button"
              class="menu-item"
              phx-click={JS.push("place") |> hide_popover("card-#{@id}-menu")}
              phx-value-id={@id}
              phx-value-dir="down"
            >
              Move down
            </button>
          </li>
          <li>
            <button
              id={"card-#{@id}-edit"}
              type="button"
              class="menu-item"
              phx-click={JS.push("edit") |> hide_popover("card-#{@id}-menu")}
              phx-value-id={@id}
            >
              Edit fields
            </button>
          </li>
        </ul>
      </.popover>
    </div>
    <.change_tags id={"card-#{@id}-tags"} tags={@change.tags} quiet />
    <div class="board-card-meta">
      <.change_type id={"card_type-#{@id}"} of={@change} />
      <.change_priority id={"card-#{@id}-priority"} priority={@change.priority} quiet />
      <span id={"card-#{@id}-validity"} class={!@change.latest_version && "sr-only"}>
        <.validity_badge valid={@change.valid} quiet />
      </span>
      <span :if={!@change.latest_version}>No content yet</span>
      <span :if={@pending?}>Moving…</span>
    </div>
    <.change_assignee id={"card-#{@id}-assignee"} assignee={@change.assignee} quiet />
    <ul :if={@card.change_requests != []} class="change-crs" aria-label="Change requests">
      <li :for={cr <- @card.change_requests}>
        <.text_link
          id={"card-#{@id}-cr-#{cr.number}"}
          navigate={cr_path(@account, @project, cr.number)}
        >
          #{cr.number}
        </.text_link>
        <.state_badge state={cr.state} />
      </li>
    </ul>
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

  def handle_event("load_more_column", %{"state" => state}, socket) when state in @columns do
    columns =
      Map.update!(socket.assigns.columns, state, &%{&1 | limit: length(&1.ids) + @page_size})

    {:noreply, socket |> assign(columns: columns) |> load_board()}
  end

  def handle_event("drop", %{"id" => id, "to" => to} = params, socket) when to in @columns do
    place =
      cond do
        is_binary(params["before"]) and params["before"] != id -> {:before, params["before"]}
        is_binary(params["after"]) and params["after"] != id -> {:after, params["after"]}
        true -> nil
      end

    case StoredChanges.get(socket.assigns.project, id) do
      {:ok, %{change: change}} ->
        {:noreply, drop(socket, change, to, place)}

      {:error, :not_found} ->
        {:noreply,
         socket |> put_flash(:error, Actions.move_error(id, to, :not_found)) |> load_board()}
    end
  end

  def handle_event("place", %{"id" => id, "dir" => dir}, socket) when dir in ~w(up down) do
    ids =
      Enum.find_value(socket.assigns.columns, [], fn {state, column} ->
        if state != "done" and id in column.ids, do: column.ids
      end)

    place = neighbor(ids, Enum.find_index(ids, &(&1 == id)), dir)
    {:noreply, if(place, do: Actions.place(socket, id, place, &load_board/1), else: socket)}
  end

  def handle_event(event, params, socket) do
    if event in Actions.events(),
      do: Actions.handle_event(event, params, socket, &load/1),
      else: {:noreply, socket}
  end

  # The placement Move up or Move down sends: before the card above, or
  # after the card below, among the cards shown.
  defp neighbor(_ids, nil, _dir), do: nil
  defp neighbor(ids, index, "up") when index > 0, do: {:before, Enum.at(ids, index - 1)}

  defp neighbor(ids, index, "down") when index < length(ids) - 1,
    do: {:after, Enum.at(ids, index + 1)}

  defp neighbor(_ids, _index, _dir), do: nil

  defp drop(socket, change, to, place) do
    cond do
      message = drop_refusal(change, to) ->
        socket |> put_flash(:error, message) |> load_board()

      change.state == to and place != nil ->
        Actions.place(socket, change.change_id, place, &load_board/1)

      change.state == to ->
        load_board(socket)

      true ->
        Actions.request_move(socket, change, to, place, &load_board/1)
    end
  end

  # Why a drop sends nothing, or nil when it is sent.
  defp drop_refusal(%{state: "done"}, "done"),
    do: "Done is ordered by when each change was done, so its cards can't be reordered."

  defp drop_refusal(%{state: from}, to) when from == to, do: nil

  defp drop_refusal(%{state: from} = change, to) when from in @driven or to in @driven,
    do: Actions.change_request_columns(change.change_id, from)

  defp drop_refusal(%{latest_version: nil} = change, to)
       when to in ~w(ready_for_human ready_for_agent),
       do:
         "#{change.change_id} has no content yet: push its files to give it a version, then " <>
           "move it to #{Actions.state_label(to)}."

  defp drop_refusal(_change, _to), do: nil

  @impl true
  def handle_async({:move, _id} = name, result, socket),
    do: Actions.handle_async(name, result, socket, &load/1)

  @impl true
  def handle_info({:livefilter, :updated, params}, socket) do
    %{current_account: account, project: project, view: view} = socket.assigns

    query =
      Enum.reject(
        [
          view: if(view == :list, do: "list"),
          state: if(view == :list, do: params["state"] || "open"),
          tag: joined(params["tag"]),
          priority: joined(params["priority"]),
          assignee: text_param(params["assignee"])
        ],
        fn {_key, value} -> value == nil end
      )

    {:noreply, push_patch(socket, to: changes_path(account, project, query))}
  end

  def handle_info({:project_event, _project_id}, %{assigns: %{refresh_scheduled: true}} = socket),
    do: {:noreply, socket}

  def handle_info({:project_event, _project_id}, socket) do
    Process.send_after(self(), :refresh, @refresh_ms)
    {:noreply, assign(socket, refresh_scheduled: true)}
  end

  def handle_info(:refresh, socket) do
    {:noreply, socket |> assign(refresh_scheduled: false) |> load() |> Actions.refresh()}
  end

  # Each column's cards as loaded so far (at least 50), read again.
  defp load_board(socket) do
    socket = resolve_work(socket)

    reads =
      for state <- @columns do
        limit = max(get_in(socket.assigns.columns, [state, :limit]) || 0, @page_size)
        {rows, next} = fetch_rows(socket, limit, nil, [], &column_page(&1, state, &2))
        {state, rows, next, limit}
      end

    {socket, columns} =
      Enum.reduce(latest_reads(reads), {socket, %{}}, fn {state, rows, next, limit},
                                                         {socket, columns} ->
        last = length(rows) - 1

        cards =
          rows
          |> Enum.with_index()
          |> Enum.map(fn {row, i} -> Map.merge(row, %{first?: i == 0, last?: i == last}) end)

        socket = stream(socket, column_stream(state), cards, reset: true)

        {socket,
         Map.put(columns, state, %{ids: Enum.map(rows, & &1.id), next: next, limit: limit})}
      end)

    any? =
      Enum.any?(columns, fn {_state, column} -> column.ids != [] end) or
        socket.assigns.project |> StoredChanges.state_counts() |> Map.values() |> Enum.sum() > 0

    assign(socket,
      columns: columns,
      column_states: @columns,
      any_changes?: any?,
      board_empty?: Enum.all?(columns, fn {_state, column} -> column.ids == [] end)
    )
  end

  # Each column is its own query, so a change that moves between two of them
  # is in both results. The later one is where it is now.
  defp latest_reads(reads) do
    {reads, _seen} =
      List.foldr(reads, {[], MapSet.new()}, fn {state, rows, next, limit}, {reads, seen} ->
        rows = Enum.reject(rows, &MapSet.member?(seen, &1.id))
        {[{state, rows, next, limit} | reads], MapSet.union(seen, MapSet.new(rows, & &1.id))}
      end)

    reads
  end

  defp column_page(socket, "done", params),
    do: page(socket, params, [sort: "done"], true)

  defp column_page(socket, state, params),
    do: page(socket, Map.merge(params, %{"state" => state, "sort" => "rank"}), [], true)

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

  defp fetch_rows(socket, remaining, cursor, acc, read \\ &list_page(&1, &2, true)) do
    params = %{"limit" => min(remaining, @max_page_size)}
    params = if cursor, do: Map.put(params, "cursor", cursor), else: params
    {rows, next} = fetch(socket, params, read)
    acc = acc ++ rows
    remaining = remaining - length(rows)

    if remaining > 0 and next != nil,
      do: fetch_rows(socket, remaining, next, acc, read),
      else: {acc, next}
  end

  defp fetch(socket, params, read \\ &list_page(&1, &2, true)) do
    page = read.(socket, params)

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

    page(socket, params, opts, retry?)
  end

  defp page(socket, params, opts, retry?) do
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
        socket |> resolve_work() |> page(params, opts, false)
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

    state = if socket.assigns.view == :list, do: [state_filter()], else: []

    filters =
      if(state != [], do: [LiveFilter.Filter.new(state_filter(), :eq, filter)], else: []) ++
        if(work.tag != [], do: [LiveFilter.Filter.new(tag, :cs, work.tag)], else: []) ++
        if(work.priority != [],
          do: [LiveFilter.Filter.new(priority, :ov, work.priority)],
          else: []
        ) ++
        if work.assignee, do: [LiveFilter.Filter.new(assignee, :eq, work.assignee)], else: []

    LiveFilter.init(socket, state ++ [tag, priority, assignee], filters)
  end

  # Names the state filter and each work filter set, for the empty state.
  defp filter_description(filter, work) do
    Enum.join(["the #{filter_label(filter)} filter" | work_parts(work)], " with ")
  end

  defp work_description(work), do: Enum.join(work_parts(work), " with ")

  defp work_parts(work) do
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
    do: changes_path(account, project, view: "list", state: filter)

  defp changes_path(account, project, query) do
    path = ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/changes"
    if Enum.empty?(query), do: path, else: path <> "?" <> URI.encode_query(query, :rfc3986)
  end

  defp show_path(account, project, change_id),
    do: ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/changes/#{change_id}"

  defp cr_path(account, project, number),
    do: ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/change-requests/#{number}"
end
