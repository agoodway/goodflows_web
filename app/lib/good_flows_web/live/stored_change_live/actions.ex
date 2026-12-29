defmodule GoodFlowsWeb.StoredChangeLive.Actions do
  @moduledoc """
  The writes the Changes board (`GoodFlowsWeb.StoredChangeLive.Index`)
  and a change's detail page (`GoodFlowsWeb.StoredChangeLive.Show`) share:
  moves with their dialogs, the inline field edits with the tag picker,
  and New change, which the project overview's Changes card
  (`GoodFlowsWeb.ProjectLive.Show`) also offers.

  Every write checks the signed-in user's membership of the account when
  it runs; a user who is no longer a member writes nothing and is sent to
  `/dashboard`, which opens an account they still belong to. A write is
  made as `GoodFlows.Review.dashboard_actor/1` of that membership, through
  the same server functions the API routes call, so the server's rules
  decide it and credit it to the member with no key.

  A move runs in `Phoenix.LiveView.start_async/3`, so a slow gate does not
  hold up the page or its refreshes; a change whose move is in flight
  takes no other move until it returns. The approving move, sending a
  change back from `ready_for_agent`, abandoning and restoring open the
  move dialog first: the approve dialog names the latest version and its
  stored validity, and confirming sends the approving move with that
  version. A move refused while its dialog is open shows the reason in the
  dialog; after `version_conflict` the dialog shows the new latest version
  and waits for another confirm.

  The host LiveView passes its own `reload` function, called after each
  write and each move result, and routes `events/0`, `handle_async/4` and
  `refresh/1` here.
  """
  use GoodFlowsWeb, :html

  import Phoenix.LiveView,
    only: [
      start_async: 3,
      put_flash: 3,
      push_event: 3,
      push_navigate: 2,
      redirect: 2,
      connected?: 1
    ]

  import GoodFlowsWeb.StoredChangeComponents

  alias GoodFlows.Accounts
  alias GoodFlows.ChangeTags
  alias GoodFlows.Review
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.Change

  @labels %{
    "backlog" => "Backlog",
    "ready_for_human" => "Ready for human",
    "ready_for_agent" => "Ready for agent",
    "in_progress" => "In progress",
    "in_review" => "In review",
    "done" => "Done",
    "abandoned" => "Abandoned"
  }

  @events ~w(move confirm_move cancel_dialog edit save_title draft_description save_description
             save_assignee save_priority pick_tags save_tags new_tag new_change create_change)

  @doc "The events `handle_event/4` takes."
  @spec events() :: [String.t()]
  def events, do: @events

  @doc "The words for a change state."
  @spec state_label(String.t()) :: String.t()
  def state_label(state), do: Map.get(@labels, state, state)

  @doc "Sets the assigns the actions read: no dialog and no move in flight."
  @spec init(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def init(socket), do: assign(socket, dialog: nil, pending: MapSet.new())

  @doc """
  The moves offered for a change, in board order: only those the server
  would allow given its state, whether it has a version and whether one of
  its `change_requests` is `draft` or `open`. Never the start move, nor a
  move into `in_progress`, `in_review` or `done`.
  """
  @spec offered_moves(Change.t(), [StoredChanges.link()]) :: [String.t()]
  def offered_moves(%Change{} = change, change_requests) do
    has_version? = change.latest_version != nil
    active? = Enum.any?(change_requests, &(&1.state in ~w(draft open)))

    targets =
      case change.state do
        "backlog" -> ~w(ready_for_human ready_for_agent abandoned)
        "ready_for_human" -> ~w(backlog ready_for_agent abandoned)
        "ready_for_agent" -> ~w(backlog ready_for_human abandoned)
        "in_progress" -> ~w(abandoned)
        "in_review" -> ~w(abandoned)
        "abandoned" -> ~w(backlog)
        _done -> []
      end

    Enum.filter(targets, fn
      to when to in ~w(ready_for_human ready_for_agent) -> has_version?
      "abandoned" -> not active?
      _to -> true
    end)
  end

  @doc """
  Whether a move from `from` to `to` opens the move dialog before it is
  sent: approving, sending back from `ready_for_agent`, abandoning and
  restoring do.
  """
  @spec dialog?(String.t(), String.t()) :: boolean()
  def dialog?(from, to),
    do: to in ~w(ready_for_agent abandoned) or from in ~w(ready_for_agent abandoned)

  @doc """
  The signed-in user's membership of the account, or nil when they are no
  longer a member.
  """
  @spec membership(Phoenix.LiveView.Socket.t()) :: GoodFlows.Accounts.AccountUser.t() | nil
  def membership(socket),
    do:
      Accounts.get_account_user(socket.assigns.current_scope.user, socket.assigns.current_account)

  @doc """
  Runs `fun` with the dashboard actor of the signed-in member, or sends a
  user who is no longer a member to `/dashboard` with nothing written.
  """
  @spec as_member(Phoenix.LiveView.Socket.t(), (Review.actor() -> Phoenix.LiveView.Socket.t())) ::
          Phoenix.LiveView.Socket.t()
  def as_member(socket, fun) do
    case membership(socket) do
      nil ->
        socket
        |> Phoenix.Component.assign(dialog: nil)
        |> put_flash(
          :error,
          "You are no longer a member of #{socket.assigns.current_account.name}, so nothing was " <>
            "changed. Pick an account you belong to."
        )
        |> redirect(to: ~p"/dashboard")

      account_user ->
        fun.(Review.dashboard_actor(account_user))
    end
  end

  @doc """
  Asks for the move of `change` to `to`: opens the move dialog when the
  move needs one, else sends it. `place` is the `{side, neighbor_id}` a
  drop asked for, sent as a placement after the move succeeds.
  """
  @spec request_move(Phoenix.LiveView.Socket.t(), Change.t(), String.t(), tuple() | nil, fun()) ::
          Phoenix.LiveView.Socket.t()
  def request_move(socket, %Change{} = change, to, place, reload) do
    cond do
      MapSet.member?(socket.assigns.pending, change.change_id) ->
        put_flash(
          socket,
          :error,
          "A move of #{change.change_id} is still waiting on the server; wait for it to " <>
            "finish, then try again."
        )

      dialog?(change.state, to) ->
        assign(socket,
          dialog: %{
            kind: :move,
            change_id: change.change_id,
            from: change.state,
            to: to,
            version: change.latest_version,
            valid: change.valid,
            place: place,
            error: nil,
            pending?: false,
            form: to_form(%{"note" => ""}, as: :move)
          }
        )

      true ->
        send_move(socket, change.change_id, %{"to" => to}, place, reload)
    end
  end

  defp send_move(socket, change_id, body, place, reload) do
    as_member(socket, fn actor ->
      project = socket.assigns.project

      socket
      |> assign(pending: MapSet.put(socket.assigns.pending, change_id))
      |> Phoenix.Component.assign(
        :pending_places,
        Map.put(pending_places(socket), change_id, place)
      )
      |> start_async({:move, change_id}, fn ->
        StoredChanges.move(project, actor, change_id, body)
      end)
      |> reload.()
    end)
  end

  defp pending_places(socket), do: Map.get(socket.assigns, :pending_places, %{})

  # Changes whose move dialog was closed while their move was still pending.
  defp closed_moves(socket), do: Map.get(socket.assigns, :closed_moves, MapSet.new())

  @doc """
  Handles a move's result: places the change when a drop asked for it,
  closes the dialog, or shows why the server refused the move, then calls
  `reload`.
  """
  @spec handle_async({:move, String.t()}, term(), Phoenix.LiveView.Socket.t(), fun()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_async({:move, change_id}, result, socket, reload) do
    place = Map.get(pending_places(socket), change_id)
    closed? = MapSet.member?(closed_moves(socket), change_id)

    socket =
      socket
      |> assign(
        pending: MapSet.delete(socket.assigns.pending, change_id),
        pending_places: Map.delete(pending_places(socket), change_id),
        closed_moves: MapSet.delete(closed_moves(socket), change_id)
      )

    socket =
      case result do
        {:ok, {:ok, change}} when closed? ->
          socket
          |> put_flash(:info, "#{change_id} moved to #{state_label(change.state)}.")
          |> moved(change, place, false)

        {:ok, {:ok, change}} ->
          moved(socket, change, place, true)

        {:ok, {:error, reason}} ->
          refused(socket, change_id, reason)

        {:exit, _reason} ->
          refused(socket, change_id, :validation_unfinished)
      end

    {:noreply, reload.(socket)}
  end

  # A move whose dialog the member closed while it waited does not take
  # focus back to its card: the member may be doing something else by now.
  defp moved(socket, change, place, focus?) do
    socket = close_move_dialog(socket, change.change_id)
    socket = if focus?, do: focus_card(socket, change.change_id), else: socket

    case place do
      nil -> socket
      {side, neighbor} -> as_member(socket, &place_moved(socket, &1, change, side, neighbor))
    end
  end

  defp place_moved(socket, actor, change, side, neighbor) do
    body = %{"rank" => %{Atom.to_string(side) => neighbor}}

    case StoredChanges.update(socket.assigns.project, actor, change.change_id, body) do
      {:ok, _change} ->
        socket

      {:error, :not_found} ->
        put_flash(
          socket,
          :error,
          "#{change.change_id} moved to #{state_label(change.state)}, but it was deleted " <>
            "before it could be placed, so it is no longer on the board."
        )

      {:error, _reason} ->
        put_flash(
          socket,
          :error,
          "#{change.change_id} moved to #{state_label(change.state)}, but it could not be " <>
            "placed next to #{neighbor}, which is no longer on the board; it keeps its " <>
            "old place in the board order. Use Move up or Move down to place it."
        )
    end
  end

  @doc """
  Places the change `id` directly `side` (`:before` or `:after`) the change
  `neighbor`, as Move up, Move down and a drop within a column send it,
  then calls `reload` unless the member was sent away.
  """
  @spec place(Phoenix.LiveView.Socket.t(), String.t(), {atom(), String.t()}, fun()) ::
          Phoenix.LiveView.Socket.t()
  def place(socket, id, {side, neighbor}, reload) do
    socket
    |> as_member(fn actor ->
      body = %{"rank" => %{Atom.to_string(side) => neighbor}}

      case StoredChanges.update(socket.assigns.project, actor, id, body) do
        {:ok, _change} ->
          focus_card(socket, id)

        {:error, :not_found} ->
          put_flash(socket, :error, "#{id} was deleted, so it was not placed.")

        {:error, _reason} ->
          put_flash(
            socket,
            :error,
            "#{id} could not be placed next to #{neighbor}, which is no longer on the board; " <>
              "it keeps its place. Use Move up or Move down to place it among the cards shown now."
          )
      end
    end)
    |> then(&if &1.redirected, do: &1, else: reload.(&1))
  end

  # A move or placement re-renders the board's columns, which removes the
  # focused menu button; the board's hook puts focus on the card's link.
  defp focus_card(socket, id), do: push_event(socket, "focus_card", %{id: id})

  defp close_move_dialog(%{assigns: %{dialog: %{kind: :move, change_id: id}}} = socket, id),
    do: assign(socket, dialog: nil)

  defp close_move_dialog(socket, _change_id), do: socket

  defp refused(%{assigns: %{dialog: %{kind: :move, change_id: id} = dialog}} = socket, id, reason) do
    dialog = %{dialog | pending?: false, error: move_error(id, dialog.to, reason)}

    dialog =
      case reason do
        {:version_conflict, latest} when latest > 0 ->
          valid =
            case StoredChanges.get(socket.assigns.project, id) do
              {:ok, %{change: change}} -> change.valid
              _gone -> nil
            end

          %{dialog | version: latest, valid: valid}

        _other ->
          dialog
      end

    assign(socket, dialog: dialog)
  end

  # No dialog of this move is open, such as one the member closed while it
  # waited: the flash names the change and, on a version conflict, points
  # to the menu or detail page instead of a dialog that is gone.
  defp refused(socket, id, {:version_conflict, latest}) when latest > 0,
    do:
      put_flash(
        socket,
        :error,
        "#{id}: version #{latest} was pushed meanwhile and is now the latest, so it was not " <>
          "approved; read it, then approve it again from its menu or detail page."
      )

  defp refused(socket, id, reason) do
    message = move_error(id, nil, reason)

    message =
      if names_change?(reason), do: message, else: "#{id} was not moved: " <> message

    put_flash(socket, :error, message)
  end

  # Whether move_error/3's text for `reason` already names the change.
  defp names_change?({:transition_not_allowed, _from, _to}), do: true
  defp names_change?({:state_derived, from, _to}), do: from in ~w(in_progress in_review done)
  defp names_change?({:change_request_active, _crs}), do: true
  defp names_change?({:version_conflict, 0}), do: true
  defp names_change?(:not_found), do: true
  defp names_change?(_reason), do: false

  @doc "Says why the server refused a move of `change_id`, and what to do next."
  @spec move_error(String.t(), String.t() | nil, term()) :: String.t()
  def move_error(id, _to, {:transition_not_allowed, from, to}),
    do:
      "#{id} can't move from #{state_label(from)} to #{state_label(to)}; pick a move its menu " <>
        "offers."

  def move_error(id, _to, {:state_derived, from, _target}), do: change_request_columns(id, from)

  def move_error(id, _to, {:change_request_active, crs}) do
    numbers = Enum.map_join(crs, ", ", &"##{&1.number} (#{&1.state})")
    "Change requests #{numbers} still work on #{id}; close them, then abandon the change."
  end

  def move_error(_id, _to, :approver_forbidden),
    do:
      "The project's approver policy (scenarios.approver) does not let you approve this " <>
        "version; ask a member it allows to approve it."

  def move_error(id, _to, {:version_conflict, 0}),
    do: "#{id} has no content yet; push its files before approving it."

  def move_error(_id, _to, {:version_conflict, latest}),
    do:
      "Version #{latest} was pushed meanwhile and is now the latest; read it, then confirm " <>
        "again to approve version #{latest}."

  def move_error(_id, _to, {:change_invalid, result}),
    do:
      "The latest version does not validate against the project's specs " <>
        "(#{result["errors_total"] || length(result["errors"] || [])} errors); fix them, push " <>
        "the change, and try again."

  def move_error(_id, _to, {:invalid_body, errors}),
    do:
      Enum.map_join(errors, " ", fn {field, messages} ->
        "#{field} #{Enum.join(messages, "; ")}."
      end)

  def move_error(id, _to, :not_found), do: "#{id} was deleted, so it was not moved."

  def move_error(_id, _to, :validation_unfinished),
    do:
      "Validating the change could not finish, so nothing changed. This is a temporary " <>
        "failure; try again."

  # Why a move Move to does not offer, such as the start move, is sent
  # nothing: the rule that rules it out, as the server would name it.
  defp not_offered(change, _crs, to) when to in ~w(in_progress in_review done),
    do: change_request_columns(change.change_id, change.state)

  defp not_offered(%{latest_version: nil} = change, _crs, to)
       when to in ~w(ready_for_human ready_for_agent),
       do:
         "#{change.change_id} has no content yet: push its files to give it a version, then " <>
           "move it to #{state_label(to)}."

  defp not_offered(change, crs, "abandoned") when change.state != "abandoned" do
    case Enum.filter(crs, &(&1.state in ~w(draft open))) do
      [] -> not_allowed(change, "abandoned")
      active -> move_error(change.change_id, "abandoned", {:change_request_active, active})
    end
  end

  defp not_offered(change, _crs, to), do: not_allowed(change, to)

  defp not_allowed(change, to),
    do:
      "#{change.change_id} can't move from #{state_label(change.state)} to " <>
        "#{state_label(to)} from the dashboard, so nothing was sent; pick a move its menu offers."

  @doc """
  Why a drop or move of `change_id`, now in `from`, into or out of a change
  request column sends nothing, and what to do instead.
  """
  @spec change_request_columns(String.t(), String.t()) :: String.t()
  def change_request_columns(change_id, "done"),
    do:
      "#{change_id} is in Done, so it was not moved: change requests drive In progress, " <>
        "In review and Done, and a done change stays in Done."

  def change_request_columns(change_id, from) when from in ~w(in_progress in_review),
    do:
      "#{change_id} is in #{state_label(from)}, so it was not moved: change requests drive " <>
        "In progress, In review and Done. To take it out, close its change request, then " <>
        "abandon it from its menu."

  def change_request_columns(_change_id, _from),
    do:
      "Change requests drive In progress, In review and Done: open, ready or merge a change " <>
        "request to move a change there."

  @doc """
  Handles the shared events: `move` (from Move to, by `id` and `to`),
  `confirm_move` and `cancel_dialog`, the edit dialog's `edit`,
  `save_title`, `draft_description`, `save_description`, `save_assignee`,
  `save_priority`, `pick_tags`, `save_tags`
  and `new_tag`, and New change's `new_change` and `create_change`.
  """
  @spec handle_event(String.t(), map(), Phoenix.LiveView.Socket.t(), fun()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_event("move", %{"id" => id, "to" => to}, socket, reload) do
    case StoredChanges.get(socket.assigns.project, id) do
      {:ok, %{change: change, change_requests: crs}} ->
        if to in offered_moves(change, crs) do
          {:noreply, request_move(socket, change, to, nil, reload)}
        else
          {:noreply, socket |> put_flash(:error, not_offered(change, crs, to)) |> reload.()}
        end

      {:error, :not_found} ->
        {:noreply, socket |> put_flash(:error, move_error(id, to, :not_found)) |> reload.()}
    end
  end

  def handle_event(
        "confirm_move",
        _params,
        %{assigns: %{dialog: %{kind: :move, pending?: true}}} = socket,
        _reload
      ),
      do: {:noreply, socket}

  def handle_event(
        "confirm_move",
        params,
        %{assigns: %{dialog: %{kind: :move} = dialog}} = socket,
        reload
      ) do
    note = params |> get_in(["move", "note"]) |> to_string() |> String.trim()

    body =
      %{"to" => dialog.to}
      |> then(&if note != "", do: Map.put(&1, "note", note), else: &1)
      |> then(
        &if dialog.to == "ready_for_agent", do: Map.put(&1, "version", dialog.version), else: &1
      )

    dialog = %{dialog | pending?: true, error: nil, form: to_form(%{"note" => note}, as: :move)}

    {:noreply,
     socket
     |> assign(dialog: dialog)
     |> send_move(dialog.change_id, body, dialog.place, reload)}
  end

  def handle_event("confirm_move", _params, socket, _reload), do: {:noreply, socket}

  # A move already sent can't be taken back: closing its dialog leaves the
  # move in `pending`, so it is not sent again, and its result is reported
  # by flash when it arrives.
  def handle_event(
        "cancel_dialog",
        _params,
        %{assigns: %{dialog: %{kind: :move, pending?: true} = dialog}} = socket,
        reload
      ) do
    {:noreply,
     socket
     |> assign(dialog: nil)
     |> Phoenix.Component.assign(
       :closed_moves,
       MapSet.put(closed_moves(socket), dialog.change_id)
     )
     |> put_flash(
       :info,
       "The move of #{dialog.change_id} to #{state_label(dialog.to)} was already sent, so it " <>
         "was not cancelled; the board will show its result."
     )
     |> reload.()}
  end

  def handle_event("cancel_dialog", _params, socket, reload),
    do: {:noreply, socket |> assign(dialog: nil) |> reload.()}

  def handle_event("edit", %{"id" => id}, socket, _reload) do
    case StoredChanges.get(socket.assigns.project, id) do
      {:ok, %{change: change}} ->
        tags = ChangeTags.list(socket.assigns.project)

        {:noreply,
         assign(socket,
           dialog: %{
             kind: :edit,
             change_id: id,
             change: change,
             title_form: to_form(%{"title" => change.title}, as: :edit),
             description_form: to_form(%{"description" => change.description}, as: :edit),
             emails:
               socket.assigns.current_account
               |> Accounts.member_emails()
               |> Map.values()
               |> Enum.sort(),
             tags: tags,
             picked: Enum.map(change.tags, &%{id: &1.id, name: &1.name}),
             message: nil,
             gone: [],
             error: nil,
             new_tag_form: to_form(%{"name" => ""})
           }
         )}

      {:error, :not_found} ->
        {:noreply, put_flash(socket, :error, "#{id} was deleted.")}
    end
  end

  def handle_event(event, params, %{assigns: %{dialog: %{kind: :edit}}} = socket, reload)
      when event in ~w(save_title draft_description save_description save_assignee save_priority
                       pick_tags save_tags new_tag) do
    {:noreply, socket |> edit_event(event, params) |> reload.()}
  end

  def handle_event("new_change", _params, socket, _reload) do
    {:noreply,
     assign(socket,
       dialog: %{
         kind: :new,
         form: to_form(%{"id" => "", "title" => "", "description" => ""}, as: :change)
       }
     )}
  end

  def handle_event("create_change", %{"change" => params}, socket, _reload) do
    body = %{
      "id" => to_string(params["id"]),
      "title" => to_string(params["title"]),
      "description" => to_string(params["description"])
    }

    {:noreply,
     as_member(socket, fn actor ->
       %{project: project, current_account: account} = socket.assigns

       case StoredChanges.create(project, actor, body) do
         {:ok, change} ->
           push_navigate(socket,
             to:
               ~p"/dashboard/accounts/#{account.slug}/projects/#{project.slug}/changes/#{change.change_id}"
           )

         {:error, reason} ->
           errors = create_errors(reason)
           assign(socket, dialog: %{kind: :new, form: to_form(body, as: :change, errors: errors)})
       end
     end)}
  end

  def handle_event(_event, _params, socket, _reload), do: {:noreply, socket}

  defp create_errors({:invalid_body, errors}) do
    for {field, messages} <- errors,
        message <- messages,
        do: {field_key(field), {message, []}}
  end

  defp create_errors({:change_exists, change}),
    do: [
      id:
        {"change_exists: the project already has a change #{change.change_id}; pick another id",
         []}
    ]

  defp create_errors(:not_found), do: [id: {"the project was deleted", []}]

  defp field_key("title"), do: :title
  defp field_key("description"), do: :description
  defp field_key(_id), do: :id

  defp edit_event(socket, "save_title", %{"edit" => %{"title" => title}}) do
    save_field(socket, %{"title" => title}, fn dialog, reason ->
      message =
        case reason do
          {:invalid_body, %{"title" => messages}} -> Enum.join(messages, "; ")
          other -> edit_error(other)
        end

      %{
        dialog
        | title_form: to_form(%{"title" => title}, as: :edit, errors: [title: {message, []}])
      }
    end)
  end

  # Keeps the text being written, so saving another field does not reset it.
  defp edit_event(socket, "draft_description", %{"edit" => %{"description" => text}}) do
    form = to_form(%{"description" => text}, as: :edit)
    assign(socket, dialog: %{socket.assigns.dialog | description_form: form})
  end

  defp edit_event(socket, "save_description", %{"edit" => %{"description" => text}}) do
    socket = edit_event(socket, "draft_description", %{"edit" => %{"description" => text}})

    save_field(socket, %{"description" => text}, fn dialog, reason ->
      message =
        case reason do
          {:invalid_body, %{"description" => messages}} -> Enum.join(messages, "; ")
          other -> edit_error(other)
        end

      %{
        dialog
        | description_form:
            to_form(%{"description" => text}, as: :edit, errors: [description: {message, []}])
      }
    end)
  end

  defp edit_event(socket, "save_assignee", %{"edit" => %{"assignee" => email}}) do
    assignee = if email in [nil, ""], do: nil, else: email
    save_field(socket, %{"assignee" => assignee}, &%{&1 | error: edit_error(&2)})
  end

  defp edit_event(socket, "save_priority", %{"edit" => %{"priority" => priority}}),
    do: save_field(socket, %{"priority" => priority}, &%{&1 | error: edit_error(&2)})

  defp edit_event(%{assigns: %{dialog: dialog}} = socket, "pick_tags", params) do
    ids = List.wrap(params["picked"])
    picked = for tag <- dialog.tags, tag.id in ids, do: %{id: tag.id, name: tag.name}
    assign(socket, dialog: %{dialog | picked: picked})
  end

  defp edit_event(socket, "save_tags", params) do
    socket =
      if Map.has_key?(params, "picked"), do: edit_event(socket, "pick_tags", params), else: socket

    names = Enum.map(socket.assigns.dialog.picked, & &1.name)

    save_field(socket, %{"tags" => names}, fn dialog, reason ->
      case reason do
        {:unknown_tag, _names} -> {:retry_tags, dialog}
        other -> %{dialog | error: edit_error(other)}
      end
    end)
  end

  defp edit_event(%{assigns: %{dialog: dialog}} = socket, "new_tag", %{"name" => name}) do
    name = String.trim(to_string(name))
    tags = ChangeTags.list(socket.assigns.project)

    case Enum.find(tags, &(String.downcase(&1.name) == String.downcase(name))) do
      %{} = tag ->
        assign(socket, dialog: pick(%{dialog | tags: tags}, tag))

      nil ->
        as_member(socket, &create_tag(socket, &1, dialog, name))
    end
  end

  defp edit_event(socket, _event, _params), do: socket

  defp create_tag(socket, actor, dialog, name) do
    case ChangeTags.create(socket.assigns.project, actor, %{"name" => name}) do
      {:ok, tag} ->
        dialog = pick(%{dialog | tags: ChangeTags.list(socket.assigns.project)}, tag)
        assign(socket, dialog: %{dialog | new_tag_form: to_form(%{"name" => ""})})

      {:error, reason} ->
        form = to_form(%{"name" => name}, errors: [name: {tag_error(reason), []}])
        assign(socket, dialog: %{dialog | new_tag_form: form})
    end
  end

  defp pick(dialog, tag) do
    picked =
      if Enum.any?(dialog.picked, &(&1.id == tag.id)),
        do: dialog.picked,
        else: dialog.picked ++ [%{id: tag.id, name: tag.name}]

    %{dialog | picked: picked, message: nil}
  end

  # Sends one field edit as the member; on a refusal `on_error` turns the
  # dialog into one showing it, or asks to send the tags again.
  defp save_field(socket, body, on_error) do
    as_member(socket, fn actor ->
      dialog = %{socket.assigns.dialog | error: nil, message: nil}
      %{project: project} = socket.assigns

      case StoredChanges.update(project, actor, dialog.change_id, body) do
        {:ok, change} ->
          assign(socket, dialog: saved(dialog, change))

        {:error, reason} ->
          refused_edit(socket, actor, on_error.(dialog, reason))
      end
    end)
  end

  defp refused_edit(socket, actor, {:retry_tags, dialog}), do: retry_tags(socket, actor, dialog)
  defp refused_edit(socket, _actor, dialog), do: assign(socket, dialog: dialog)

  # A save also names each picked tag deleted since the last save; the
  # server took it off the change when it was deleted.
  defp saved(dialog, change) do
    %{
      dialog
      | change: change,
        title_form: to_form(%{"title" => change.title}, as: :edit),
        picked: Enum.map(change.tags, &%{id: &1.id, name: &1.name}),
        message: deleted_message(dialog.gone),
        gone: []
    }
  end

  # The server refused a tag name: the project's tags are read again, each
  # picked tag still there is sent under its current name, and the ones
  # gone are named as deleted.
  defp retry_tags(socket, actor, dialog) do
    tags = ChangeTags.list(socket.assigns.project)
    by_id = Map.new(tags, &{&1.id, &1})
    {kept, gone} = Enum.split_with(dialog.picked, &Map.has_key?(by_id, &1.id))
    names = Enum.map(kept, &by_id[&1.id].name)
    dialog = %{dialog | tags: tags, gone: dialog.gone ++ gone}

    case StoredChanges.update(socket.assigns.project, actor, dialog.change_id, %{"tags" => names}) do
      {:ok, change} ->
        assign(socket, dialog: saved(dialog, change))

      {:error, reason} ->
        assign(socket, dialog: %{dialog | error: edit_error(reason)})
    end
  end

  defp deleted_message([]), do: nil

  defp deleted_message(gone) do
    "#{Enum.map_join(gone, ", ", & &1.name)} #{if length(gone) == 1, do: "was", else: "were"} " <>
      "deleted meanwhile, so the change was saved without it. Its tags now are the ones " <>
      "picked below."
  end

  defp unpicked_message(gone) do
    "#{Enum.map_join(gone, ", ", & &1.name)} #{if length(gone) == 1, do: "was", else: "were"} " <>
      "deleted meanwhile, so the change no longer carries " <>
      "#{if length(gone) == 1, do: "it", else: "them"} and the picker shows the project's " <>
      "current tags. Save tags to keep the ones picked below."
  end

  defp edit_error(:not_found), do: "The change was deleted, so nothing was saved."

  defp edit_error(:unknown_assignee),
    do: "That person is no longer a member of this account; pick another member or Unassigned."

  defp edit_error({:unknown_tag, names}),
    do: "The project has no tag named #{Enum.join(names, ", ")}; pick one of its tags."

  defp edit_error({:invalid_body, errors}),
    do:
      Enum.map_join(errors, " ", fn {field, messages} ->
        "#{field} #{Enum.join(messages, "; ")}."
      end)

  defp edit_error(_other), do: "The change could not be saved; try again."

  @doc "Says why the server refused a tag create or edit."
  @spec tag_error(term()) :: String.t()
  def tag_error({:tag_exists, tag}),
    do: "tag_exists: the project already has a tag #{tag.name}, ignoring case; pick another name"

  def tag_error(:tag_limit),
    do:
      "the project already holds #{ChangeTags.max_tags()} tags; delete one it no longer needs first"

  def tag_error({:invalid_body, errors}),
    do: errors |> Map.values() |> List.flatten() |> Enum.join("; ")

  def tag_error({:not_found, _detail}),
    do: "the tag was deleted meanwhile; reload the page to see the project's current tags"

  def tag_error(:not_found), do: "the project was deleted"

  @doc """
  After a refresh, keeps an open dialog as it is but shows each picked tag
  under its current name. A picked tag the project no longer has is
  unpicked and named as deleted.
  """
  @spec refresh(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def refresh(%{assigns: %{dialog: %{kind: :edit} = dialog}} = socket) do
    if connected?(socket) do
      tags = ChangeTags.list(socket.assigns.project)
      by_id = Map.new(tags, &{&1.id, &1.name})
      {kept, gone} = Enum.split_with(dialog.picked, &Map.has_key?(by_id, &1.id))
      picked = Enum.map(kept, &%{&1 | name: by_id[&1.id]})
      dialog = %{dialog | tags: tags, picked: picked, gone: dialog.gone ++ gone}
      dialog = if gone == [], do: dialog, else: %{dialog | message: unpicked_message(dialog.gone)}
      assign(socket, dialog: dialog)
    else
      socket
    end
  end

  def refresh(socket), do: socket

  ## Components

  @doc "Renders the open dialog: a move, the field edits or New change."
  attr :dialog, :map, default: nil
  attr :members, :list, default: []

  def dialogs(assigns) do
    ~H"""
    <.move_dialog :if={match?(%{kind: :move}, @dialog)} dialog={@dialog} />
    <.edit_dialog :if={match?(%{kind: :edit}, @dialog)} dialog={@dialog} />
    <.new_change_dialog :if={match?(%{kind: :new}, @dialog)} dialog={@dialog} />
    """
  end

  attr :dialog, :map, required: true

  defp move_dialog(assigns) do
    ~H"""
    <.editor_dialog id="move-dialog" title={move_title(@dialog)} on_cancel="cancel_dialog">
      <.form for={@dialog.form} id="move-dialog-form" phx-submit="confirm_move" class="space-y-4">
        <p class="text-sm">
          Move <span class="font-mono">{@dialog.change_id}</span>
          from {state_label(@dialog.from)} to {state_label(@dialog.to)}.
        </p>
        <div :if={@dialog.to == "ready_for_agent"} class="space-y-2 text-sm">
          <p>
            You approve version <span id="move-dialog-version" class="font-mono">{@dialog.version}</span>, the latest. Its stored validity:
            <span id="move-dialog-validity"><.validity_badge valid={@dialog.valid} /></span>
          </p>
          <p class="text-muted">
            The server validates the version again before it approves it.
          </p>
        </div>
        <.input field={@dialog.form[:note]} type="textarea" label="Note (optional)" />
        <div :if={@dialog.error} id="move-dialog-error">
          <.notice kind="warning">{@dialog.error}</.notice>
        </div>
        <.dialog_actions>
          <.button
            id="move-dialog-cancel"
            type="button"
            variant="ghost"
            phx-click="cancel_dialog"
          >
            {if @dialog.pending?, do: "Close", else: "Cancel"}
          </.button>
          <.button
            id="move-dialog-confirm"
            variant="primary"
            disabled={@dialog.pending?}
          >
            {cond do
              @dialog.pending? -> "Waiting on the server…"
              @dialog.to == "ready_for_agent" -> "Approve version #{@dialog.version}"
              true -> "Move to #{state_label(@dialog.to)}"
            end}
          </.button>
        </.dialog_actions>
      </.form>
    </.editor_dialog>
    """
  end

  defp move_title(%{to: "ready_for_agent"}), do: "Approve for an agent"
  defp move_title(%{to: "abandoned"}), do: "Abandon the change"
  defp move_title(%{from: "abandoned"}), do: "Restore the change"
  defp move_title(%{to: to}), do: "Send back to #{state_label(to)}"

  attr :dialog, :map, required: true

  defp edit_dialog(assigns) do
    ~H"""
    <.editor_dialog id="edit-dialog" title={"Edit #{@dialog.change_id}"} on_cancel="cancel_dialog">
      <div class="space-y-5">
        <.form
          for={@dialog.title_form}
          id="edit-title-form"
          phx-submit="save_title"
          class="flex items-end gap-2"
        >
          <div class="min-w-0 flex-1">
            <.input field={@dialog.title_form[:title]} label="Title" />
          </div>
          <.button id="edit-title-save" variant="outline" size="sm">Save title</.button>
        </.form>
        <.form
          for={@dialog.description_form}
          id="edit-description-form"
          phx-change="draft_description"
          phx-submit="save_description"
          class="space-y-2"
        >
          <.input
            field={@dialog.description_form[:description]}
            type="textarea"
            label="Description"
            phx-debounce="blur"
          />
          <.button id="edit-description-save" variant="outline" size="sm">
            Save description
          </.button>
        </.form>
        <div class="grid gap-4 sm:grid-cols-2">
          <.form for={%{}} as={:edit} id="edit-assignee-form" phx-change="save_assignee">
            <.input
              name="edit[assignee]"
              id="edit-assignee"
              type="select"
              label="Assignee"
              value={@dialog.change.assignee && @dialog.change.assignee.user.email}
              options={[{"Unassigned", ""} | Enum.map(@dialog.emails, &{&1, &1})]}
            />
          </.form>
          <.form for={%{}} as={:edit} id="edit-priority-form" phx-change="save_priority">
            <.input
              name="edit[priority]"
              id="edit-priority"
              type="select"
              label="Priority"
              value={Atom.to_string(@dialog.change.priority)}
              options={Enum.map(Enum.reverse(Change.priorities()), &{priority_label(&1), &1})}
            />
          </.form>
        </div>
        <div :if={@dialog.error} id="edit-dialog-error">
          <.notice kind="warning">{@dialog.error}</.notice>
        </div>
        <section aria-labelledby="tag-picker-title" class="space-y-3">
          <h3 id="tag-picker-title" class="text-sm font-medium">Tags</h3>
          <div :if={@dialog.message} id="tag-picker-message">
            <.notice kind="info">{@dialog.message}</.notice>
          </div>
          <.form for={%{}} id="tag-picker-form" phx-change="pick_tags" phx-submit="save_tags">
            <input type="hidden" name="picked[]" value="" />
            <p :if={@dialog.tags == []} class="text-sm text-muted">
              The project has no tags yet; create one below.
            </p>
            <ul class="flex flex-wrap gap-2">
              <li :for={tag <- @dialog.tags}>
                <label class="tag-pick">
                  <input
                    type="checkbox"
                    name="picked[]"
                    value={tag.id}
                    checked={Enum.any?(@dialog.picked, &(&1.id == tag.id))}
                  />
                  <span class="change-tag" data-color={tag.color}>{tag.name}</span>
                </label>
              </li>
            </ul>
            <div class="mt-3">
              <.button id="tag-picker-save" variant="outline" size="sm">Save tags</.button>
            </div>
          </.form>
          <.form
            for={@dialog.new_tag_form}
            id="tag-picker-new-form"
            phx-submit="new_tag"
            class="flex items-end gap-2"
          >
            <div class="min-w-0 flex-1">
              <.input field={@dialog.new_tag_form[:name]} label="New tag" />
            </div>
            <.button id="tag-picker-create" variant="ghost" size="sm">Create and pick</.button>
          </.form>
        </section>
        <.dialog_actions>
          <.button type="button" variant="ghost" phx-click="cancel_dialog">Done</.button>
        </.dialog_actions>
      </div>
    </.editor_dialog>
    """
  end

  attr :dialog, :map, required: true

  defp new_change_dialog(assigns) do
    ~H"""
    <.editor_dialog id="new-change-dialog" title="New change" on_cancel="cancel_dialog">
      <.form for={@dialog.form} id="new-change-form" phx-submit="create_change" class="space-y-4">
        <.input
          field={@dialog.form[:id]}
          label="Id"
          placeholder="add-login"
          autocomplete="off"
        />
        <.input field={@dialog.form[:title]} label="Title" autocomplete="off" />
        <.input
          field={@dialog.form[:description]}
          type="textarea"
          label="Description (optional)"
        />
        <p class="text-sm text-muted">
          The change starts in Backlog. Write its files on its page or push them when you are ready.
        </p>
        <.dialog_actions>
          <.button type="button" variant="ghost" phx-click="cancel_dialog">Cancel</.button>
          <.button id="new-change-create" variant="primary">Create change</.button>
        </.dialog_actions>
      </.form>
    </.editor_dialog>
    """
  end
end
