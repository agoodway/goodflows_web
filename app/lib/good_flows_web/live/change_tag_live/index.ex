defmodule GoodFlowsWeb.ChangeTagLive.Index do
  @moduledoc """
  A project's tags page, linked from the Changes board: lists the tags by
  name ignoring case, each in its color with its name as escaped text, and
  lets any member of the account create, rename, recolour and delete them
  through `GoodFlows.ChangeTags`, as `GoodFlows.Review.dashboard_actor/1`
  of their membership, checked when each write runs
  (`GoodFlowsWeb.StoredChangeLive.Actions.as_member/2`). A refusal shows
  on the field at fault. Deleting first shows how many changes carry the
  tag and deletes it only once the member confirms.

  The page reloads its tags 500 ms after a project event.
  """
  use GoodFlowsWeb, :live_view

  alias GoodFlows.ChangeTags
  alias GoodFlows.ChangeTags.Tag
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Projects
  alias GoodFlowsWeb.ArchivedProject
  alias GoodFlowsWeb.Breadcrumbs
  alias GoodFlowsWeb.StoredChangeLive.Actions

  @refresh_ms 500

  # The tag, name, color and actions columns, the same in every row whatever
  # it holds. The color and actions widths match the new-tag form's.
  @row_columns "sm:grid-cols-[minmax(0,2fr)_minmax(0,3fr)_8rem_10.5rem]"

  @impl true
  def mount(%{"slug" => slug}, _session, socket) do
    account = socket.assigns.current_account

    case Projects.get_project(account, slug) do
      {:ok, project} ->
        if connected?(socket),
          do: Phoenix.PubSub.subscribe(GoodFlows.PubSub, ProjectEvents.topic(project.id))

        board = ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/changes"

        {:ok,
         socket
         |> assign(
           page_title: "Tags · #{project.slug}",
           active_nav: :projects,
           project: project,
           board_path: board,
           breadcrumbs: [
             %{label: "Dashboard", to: ~p"/dashboard/accounts/#{account.slug}"},
             %{label: "Projects", to: ~p"/dashboard/accounts/#{account.slug}/projects"},
             Breadcrumbs.project(account, project),
             %{label: "Changes", to: board},
             %{label: "Tags"}
           ],
           refresh_scheduled: false,
           delete: nil,
           errors: %{},
           new_form: new_form()
         )
         |> stream_configure(:tags, dom_id: &"tag-#{&1.id}")
         |> ArchivedProject.guard(~w(create_tag update_tag confirm_delete delete_tag))
         |> load()}

      {:error, :not_found} ->
        {:ok,
         socket
         |> put_flash(:error, "Project #{slug} not found. Pick a project of this account.")
         |> push_navigate(to: ~p"/dashboard/accounts/#{account.slug}/projects")}
    end
  end

  defp new_form(params \\ %{"name" => "", "color" => "gray"}, errors \\ []),
    do: to_form(params, as: :tag, errors: errors)

  defp load(socket) do
    tags = ChangeTags.list(socket.assigns.project)

    socket
    |> assign(tag_count: length(tags))
    |> stream(:tags, tags, reset: true)
  end

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :row_columns, @row_columns)

    ~H"""
    <div class="space-y-4 lg:space-y-6">
      <.header icon="hero-tag">
        Tags
        <:actions>
          <.button id="board-link" variant="outline" size="sm" navigate={@board_path}>
            Changes board
          </.button>
        </:actions>
      </.header>

      <.panel :if={!@project_archived?} id="new-tag-panel" title="New tag" icon="hero-plus">
        <.form for={@new_form} id="new-tag-form" class="max-w-5xl" phx-submit="create_tag">
          <.field_row class="sm:grid-cols-[minmax(0,1fr)_8rem_10.5rem]">
            <.input field={@new_form[:name]} label="Name" autocomplete="off" />
            <.input
              field={@new_form[:color]}
              type="select"
              label="Color"
              options={color_options()}
            />
            <:actions>
              <.button
                id="new-tag-create"
                variant="primary"
                size="sm"
                class="flex-1"
                phx-disable-with="Creating…"
              >
                Create tag
              </.button>
            </:actions>
          </.field_row>
        </.form>
      </.panel>

      <.panel id="tags-panel" title={panel_title(@tag_count)}>
        <.empty_state :if={@tag_count == 0} id="no-tags" icon="hero-tag" title="No tags yet">
          <%= if @project_archived? do %>
            The project is archived, so no tags can be added.
          <% else %>
            Create the first one above, or while editing a change.
          <% end %>
        </.empty_state>
        <div :if={@tag_count > 0} class="mb-3 space-y-4 sm:mb-1">
          <p class="text-sm text-muted">
            A new name or color shows on every change that carries the tag.
          </p>
          <%!-- Each field names itself and its tag, so these are for sight only. --%>
          <div
            aria-hidden="true"
            class={["hidden max-w-5xl gap-x-2 text-xs font-medium sm:grid", @row_columns]}
          >
            <span>Tag</span><span>Name</span><span>Color</span>
          </div>
        </div>
        <ul id="tags" phx-update="stream" class="-mx-4 -mb-4">
          <li :for={{dom_id, tag} <- @streams.tags} id={dom_id} class="run-row sm:py-2">
            <span
              :if={@project_archived?}
              class="change-tag wrap-anywhere"
              data-color={tag.color}
            >{tag.name}</span>
            <.form
              :if={!@project_archived?}
              for={tag_form(tag, @errors)}
              id={"tag-#{tag.id}-form"}
              class="max-w-5xl"
              phx-submit="update_tag"
              phx-value-id={tag.id}
            >
              <.field_row class={[
                "grid-cols-[minmax(0,1fr)_auto] max-sm:[&>.ui-field:has(input)]:col-span-full",
                @row_columns
              ]}>
                <span
                  class="change-tag justify-self-start wrap-anywhere max-sm:col-span-full"
                  data-color={tag.color}
                >{tag.name}</span>
                <.input
                  field={tag_form(tag, @errors)[:name]}
                  id={"tag-#{tag.id}-name"}
                  aria-label={"Name of #{tag.name}"}
                  autocomplete="off"
                />
                <.input
                  field={tag_form(tag, @errors)[:color]}
                  id={"tag-#{tag.id}-color"}
                  type="select"
                  aria-label={"Color of #{tag.name}"}
                  options={color_options()}
                />
                <:actions>
                  <.button
                    id={"tag-#{tag.id}-save"}
                    variant="outline"
                    size="sm"
                    class="flex-1"
                    aria-label={"Save #{tag.name}"}
                    phx-disable-with="Saving…"
                  >
                    Save
                  </.button>
                  <.button
                    id={"tag-#{tag.id}-delete"}
                    type="button"
                    variant="ghost"
                    size="sm"
                    aria-label={"Delete #{tag.name}"}
                    phx-click="confirm_delete"
                    phx-value-id={tag.id}
                  >
                    Delete
                  </.button>
                </:actions>
              </.field_row>
            </.form>
          </li>
        </ul>
      </.panel>

      <.confirm_dialog
        :if={@delete}
        id="delete-tag"
        title="Delete this tag?"
        confirm_label="Delete tag"
        on_confirm="delete_tag"
        on_cancel="cancel_delete"
      >
        <p>
          <span class="change-tag wrap-anywhere" data-color={@delete.tag.color}>{@delete.tag.name}</span>
        </p>
        <p class="mt-3">{delete_text(@delete.count)}</p>
      </.confirm_dialog>
    </div>
    """
  end

  defp panel_title(0), do: "Tags"
  defp panel_title(1), do: "1 tag"
  defp panel_title(n), do: "#{n} tags"

  defp delete_text(0), do: "No changes carry it."
  defp delete_text(1), do: "1 change carries it. Deleting the tag removes it from that change."

  defp delete_text(n),
    do: "#{n} changes carry it. Deleting the tag removes it from all of them."

  defp color_options, do: Enum.map(Tag.colors(), &{String.capitalize(&1), &1})

  defp tag_form(tag, errors) do
    {params, field_errors} =
      case Map.get(errors, tag.id) do
        nil -> {%{"name" => tag.name, "color" => tag.color}, []}
        {params, message} -> {params, [name: {message, []}]}
      end

    to_form(params, as: :tag, id: "tag-#{tag.id}", errors: field_errors)
  end

  @impl true
  def handle_event("create_tag", %{"tag" => params}, socket) do
    body = %{"name" => to_string(params["name"]), "color" => to_string(params["color"])}

    {:noreply,
     Actions.as_member(socket, fn actor ->
       case ChangeTags.create(socket.assigns.project, actor, body) do
         {:ok, tag} ->
           socket
           |> put_flash(:info, "Created tag #{tag.name}.")
           |> assign(new_form: new_form())
           |> load()

         {:error, reason} ->
           assign(socket, new_form: new_form(body, name: {Actions.tag_error(reason), []}))
       end
     end)}
  end

  def handle_event("update_tag", %{"id" => id, "tag" => params}, socket) do
    body = %{"name" => to_string(params["name"]), "color" => to_string(params["color"])}

    {:noreply,
     with_tag(socket, id, fn tag ->
       Actions.as_member(socket, fn actor ->
         case ChangeTags.update(socket.assigns.project, actor, tag.name, body) do
           {:ok, updated} ->
             socket
             |> assign(errors: Map.delete(socket.assigns.errors, id))
             |> put_flash(:info, "Saved tag #{updated.name}.")
             |> load()

           {:error, reason} ->
             socket
             |> assign(
               errors: Map.put(socket.assigns.errors, id, {body, Actions.tag_error(reason)})
             )
             |> stream_insert(:tags, tag)
         end
       end)
     end)}
  end

  def handle_event("confirm_delete", %{"id" => id}, socket) do
    {:noreply,
     with_tag(socket, id, fn tag ->
       assign(socket, delete: %{tag: tag, count: ChangeTags.change_count(tag)})
     end)}
  end

  def handle_event("cancel_delete", _params, socket), do: {:noreply, assign(socket, delete: nil)}

  def handle_event("delete_tag", _params, %{assigns: %{delete: nil}} = socket),
    do: {:noreply, socket}

  def handle_event("delete_tag", _params, %{assigns: %{delete: %{tag: tag}}} = socket) do
    socket = assign(socket, delete: nil)

    {:noreply,
     Actions.as_member(socket, fn actor ->
       case ChangeTags.delete(socket.assigns.project, actor, tag.name) do
         :ok ->
           socket |> put_flash(:info, "Deleted tag #{tag.name}.") |> load()

         {:error, _reason} ->
           socket
           |> put_flash(
             :error,
             "#{tag.name} was already deleted. The list below shows the project's current " <>
               "tags."
           )
           |> load()
       end
     end)}
  end

  # The tag the event names, read again; a tag deleted meanwhile reloads
  # the list with a message.
  defp with_tag(socket, id, fun) do
    case Enum.find(ChangeTags.list(socket.assigns.project), &(&1.id == id)) do
      nil ->
        socket
        |> put_flash(
          :error,
          "That tag was deleted meanwhile. The list below shows the project's current tags; " <>
            "pick another or create one."
        )
        |> load()

      tag ->
        fun.(tag)
    end
  end

  @impl true
  def handle_info({:project_event, _project_id}, %{assigns: %{refresh_scheduled: true}} = socket),
    do: {:noreply, socket}

  def handle_info({:project_event, _project_id}, socket) do
    Process.send_after(self(), :refresh, @refresh_ms)
    {:noreply, assign(socket, refresh_scheduled: true)}
  end

  def handle_info(:refresh, socket),
    do: {:noreply, socket |> assign(refresh_scheduled: false) |> load()}
end
