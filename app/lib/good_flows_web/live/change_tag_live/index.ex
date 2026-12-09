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
  alias GoodFlowsWeb.Breadcrumbs
  alias GoodFlowsWeb.StoredChangeLive.Actions

  @refresh_ms 500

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
    ~H"""
    <div class="mx-auto max-w-3xl space-y-4 lg:space-y-6">
      <.header icon="hero-tag">
        Tags
        <:subtitle>
          Tags of <code>{@project.slug}</code>'s changes. Renaming or recolouring a tag changes it on every change that carries it.
        </:subtitle>
        <:actions>
          <.button id="board-link" variant="outline" size="sm" navigate={@board_path}>
            Changes board
          </.button>
        </:actions>
      </.header>

      <.panel id="new-tag-panel" title="New tag" icon="hero-plus">
        <.form
          for={@new_form}
          id="new-tag-form"
          phx-submit="create_tag"
          class="grid gap-3 sm:grid-cols-[1fr_10rem_auto] sm:items-end"
        >
          <.input field={@new_form[:name]} label="Name" autocomplete="off" />
          <.input
            field={@new_form[:color]}
            type="select"
            label="Color"
            options={color_options()}
          />
          <.button id="new-tag-create" variant="primary" size="sm">Create tag</.button>
        </.form>
      </.panel>

      <.panel id="tags-panel" title={"#{@tag_count} #{if @tag_count == 1, do: "tag", else: "tags"}"}>
        <p :if={@tag_count == 0} id="no-tags" class="text-sm text-muted">
          The project has no tags yet. Create one above, or pick tags while editing a change.
        </p>
        <ul id="tags" phx-update="stream" class="list-table">
          <li :for={{dom_id, tag} <- @streams.tags} id={dom_id} class="run-row grid-cols-1 gap-3">
            <.form
              for={tag_form(tag, @errors)}
              id={"tag-#{tag.id}-form"}
              phx-submit="update_tag"
              phx-value-id={tag.id}
              class="grid gap-3 sm:grid-cols-[minmax(6rem,auto)_1fr_9rem_auto] sm:items-end"
            >
              <span class="change-tag self-center" data-color={tag.color}>{tag.name}</span>
              <.input
                field={tag_form(tag, @errors)[:name]}
                id={"tag-#{tag.id}-name"}
                label="Name"
                autocomplete="off"
              />
              <.input
                field={tag_form(tag, @errors)[:color]}
                id={"tag-#{tag.id}-color"}
                type="select"
                label="Color"
                options={color_options()}
              />
              <div class="flex gap-2">
                <.button id={"tag-#{tag.id}-save"} variant="outline" size="sm">Save</.button>
                <.button
                  id={"tag-#{tag.id}-delete"}
                  type="button"
                  variant="ghost"
                  size="sm"
                  phx-click="confirm_delete"
                  phx-value-id={tag.id}
                >
                  Delete
                </.button>
              </div>
            </.form>
          </li>
        </ul>
      </.panel>

      <.confirm_dialog
        :if={@delete}
        id="delete-tag"
        title={"Delete tag #{@delete.tag.name}"}
        confirm_label="Delete tag"
        on_confirm="delete_tag"
        on_cancel="cancel_delete"
      >
        <p>
          {count_text(@delete.count)} carry it. Deleting
          <span class="change-tag" data-color={@delete.tag.color}>{@delete.tag.name}</span>
          removes it from every change.
        </p>
      </.confirm_dialog>
    </div>
    """
  end

  defp count_text(0), do: "No changes"
  defp count_text(1), do: "1 change"
  defp count_text(n), do: "#{n} changes"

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
