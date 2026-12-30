defmodule GoodFlowsWeb.StoredChangeLive.Actions do
  @moduledoc """
  The writes the Changes board (`GoodFlowsWeb.StoredChangeLive.Index`)
  and a change's detail page (`GoodFlowsWeb.StoredChangeLive.Show`) share:
  moves with their dialogs, the edit dialog with its tag picker, and New
  change, which the project overview's Changes card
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
  move dialog first: the approve dialog names the latest version, its
  type and its stored validity, and confirming sends the approving move with that
  version. A move refused while its dialog is open shows the reason in the
  dialog; after `version_conflict` the dialog shows the new latest version
  and waits for another confirm. A move of a change that was deleted and
  created again meanwhile is refused, and the member has to start it again.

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
  alias GoodFlows.ReviewPolicies.Orchestrator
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

  @events ~w(move confirm_move cancel_dialog edit draft_edit save_edit toggle_new_tag create_tag
             new_change create_change)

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
            stored_change_id: change.id,
            from: change.state,
            to: to,
            version: change.latest_version,
            valid: change.valid,
            type: Change.type(change),
            place: place,
            error: nil,
            pending?: false,
            form: to_form(%{"note" => ""}, as: :move)
          }
        )

      true ->
        send_move(socket, {change.change_id, change.id}, %{"to" => to}, place, reload)
    end
  end

  defp send_move(socket, {change_id, stored_change_id}, body, place, reload) do
    as_member(socket, fn actor ->
      project = socket.assigns.project

      socket
      |> assign(pending: MapSet.put(socket.assigns.pending, change_id))
      |> Phoenix.Component.assign(
        :pending_places,
        Map.put(pending_places(socket), change_id, place)
      )
      |> start_async({:move, change_id}, fn ->
        StoredChanges.move(project, actor, change_id, body, stored_change_id: stored_change_id)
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
    assign(socket, dialog: newer_version(dialog, reason, socket.assigns.project))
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

  # After a version conflict the dialog shows the latest version, its
  # validity and its type from one read, so they belong together even when
  # another version was pushed since the refusal.
  defp newer_version(dialog, {:version_conflict, refused}, project) when refused > 0 do
    %{stored_change_id: id} = dialog

    case StoredChanges.get(project, dialog.change_id) do
      {:ok, %{change: %{id: ^id, latest_version: latest} = change}} ->
        %{
          dialog
          | version: latest,
            valid: change.valid,
            type: Change.type(change),
            error: move_error(dialog.change_id, dialog.to, {:version_conflict, latest})
        }

      {:ok, _replaced} ->
        %{dialog | error: move_error(dialog.change_id, dialog.to, :change_replaced)}

      {:error, :not_found} ->
        %{dialog | error: move_error(dialog.change_id, dialog.to, :not_found)}
    end
  end

  defp newer_version(dialog, _reason, _project), do: dialog

  # Whether move_error/3's text for `reason` already names the change.
  defp names_change?({:transition_not_allowed, _from, _to}), do: true
  defp names_change?({:state_derived, from, _to}), do: from in ~w(in_progress in_review done)
  defp names_change?({:change_request_active, _crs}), do: true
  defp names_change?({:version_conflict, 0}), do: true
  defp names_change?(:not_found), do: true
  defp names_change?(:change_replaced), do: true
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

  def move_error(_id, _to, {:orchestrator_forbidden, reason}),
    do: Orchestrator.refusal(reason) <> "."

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

  def move_error(id, _to, :change_replaced),
    do:
      "#{id} was deleted and created again as another change, so it was not moved. Read the " <>
        "new change, then start the move again from its menu or detail page."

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
  `draft_edit`, `save_edit`, `toggle_new_tag` and `create_tag`, and New
  change's `new_change` and `create_change`.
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
     |> send_move({dialog.change_id, dialog.stored_change_id}, body, dialog.place, reload)}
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
      {:ok, %{change: change}} -> {:noreply, assign(socket, dialog: edit(socket, change))}
      {:error, :not_found} -> {:noreply, put_flash(socket, :error, "#{id} was deleted.")}
    end
  end

  def handle_event(
        "save_edit",
        %{"edit" => params},
        %{assigns: %{dialog: %{kind: :edit} = dialog}} = socket,
        reload
      ) do
    socket = as_member(socket, &save_edit(socket, &1, draft(dialog, params), nil))
    {:noreply, if(socket.redirected, do: socket, else: reload.(socket))}
  end

  def handle_event(event, params, %{assigns: %{dialog: %{kind: :edit} = dialog}} = socket, _load)
      when event in ~w(draft_edit toggle_new_tag create_tag),
      do: {:noreply, edit_event(socket, dialog, event, params)}

  def handle_event("new_change", _params, socket, _reload) do
    {:noreply,
     assign(socket,
       dialog: %{
         kind: :new,
         form:
           to_form(%{"id" => "", "title" => "", "type" => "feature", "description" => ""},
             as: :change
           ),
         focus: nil
       }
     )}
  end

  def handle_event("create_change", %{"change" => params}, socket, _reload) do
    body = %{
      "id" => to_string(params["id"]),
      "title" => to_string(params["title"]),
      "type" => to_string(params["type"] || "feature"),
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
           errors = create_errors(reason, body["id"])
           first = Enum.find(~w(title id type description)a, &errors[&1])
           dialog = %{kind: :new, form: to_form(body, as: :change, errors: errors)}
           assign(socket, dialog: focus(dialog, "#change_#{first}"))
       end
     end)}
  end

  def handle_event(_event, _params, socket, _reload), do: {:noreply, socket}

  # The id's rule is the field's hint, so its error does not repeat it.
  defp create_errors({:invalid_body, errors}, id) do
    for {field, messages} <- errors, message <- messages do
      case field_key(field) do
        :id when id == "" -> {:id, {"can't be blank; give the change an id", []}}
        :id -> {:id, {"doesn't follow the rule above; use only what it allows", []}}
        key -> {key, {message, []}}
      end
    end
  end

  defp create_errors({:change_exists, change}, _id),
    do: [id: {"the project already has a change #{change.change_id}; pick another id", []}]

  defp create_errors(:not_found, _id), do: [id: {"the project was deleted", []}]

  defp field_key("title"), do: :title
  defp field_key("type"), do: :type
  defp field_key("description"), do: :description
  defp field_key(_id), do: :id

  # `opened` holds the fields as the dialog opened with them, so a save
  # sends only what the member changed.
  defp edit(socket, change) do
    fields = %{
      "title" => change.title,
      "description" => change.description || "",
      "assignee" => (change.assignee && change.assignee.user.email) || "",
      "priority" => Atom.to_string(change.priority)
    }

    %{
      kind: :edit,
      change_id: change.change_id,
      opened: Map.put(fields, "tags", Enum.map(change.tags, & &1.id)),
      form: to_form(fields, as: :edit),
      emails:
        socket.assigns.current_account |> Accounts.member_emails() |> Map.values() |> Enum.sort(),
      tags: ChangeTags.list(socket.assigns.project),
      picked: Enum.map(change.tags, &%{id: &1.id, name: &1.name}),
      gone: [],
      new_tag: nil,
      error: nil,
      focus: nil
    }
  end

  defp edit_event(socket, dialog, "draft_edit", %{"edit" => params}),
    do: assign(socket, dialog: draft(dialog, params))

  defp edit_event(socket, %{new_tag: %{}} = dialog, "draft_edit", %{
         "new_tag" => %{"name" => name}
       }),
       do: assign(socket, dialog: %{dialog | new_tag: new_tag_form(name)})

  defp edit_event(socket, %{new_tag: nil} = dialog, "toggle_new_tag", _params) do
    dialog = %{dialog | new_tag: new_tag_form("")}
    assign(socket, dialog: focus(dialog, "#tag-picker-new-name"))
  end

  defp edit_event(socket, dialog, "toggle_new_tag", _params),
    do: assign(socket, dialog: %{dialog | new_tag: nil})

  defp edit_event(socket, dialog, "create_tag", %{"new_tag" => %{"name" => name}}) do
    name = String.trim(name)
    dialog = sync_tags(dialog, ChangeTags.list(socket.assigns.project))

    case Enum.find(dialog.tags, &(String.downcase(&1.name) == String.downcase(name))) do
      %{} = tag -> assign(socket, dialog: pick(dialog, tag))
      nil -> as_member(socket, &create_tag(socket, &1, dialog, name))
    end
  end

  defp edit_event(socket, _dialog, _event, _params), do: socket

  defp create_tag(socket, actor, dialog, name) do
    project = socket.assigns.project

    case ChangeTags.create(project, actor, %{"name" => name}) do
      {:ok, tag} ->
        assign(socket, dialog: dialog |> sync_tags(ChangeTags.list(project)) |> pick(tag))

      {:error, reason} ->
        form = new_tag_form(name, name: {tag_error(reason), []})
        assign(socket, dialog: focus(%{dialog | new_tag: form}, "#tag-picker-new-name"))
    end
  end

  defp new_tag_form(name, errors \\ []),
    do: to_form(%{"name" => name}, as: :new_tag, errors: errors)

  defp pick(dialog, tag) do
    picked = Enum.reject(dialog.picked, &(&1.id == tag.id)) ++ [%{id: tag.id, name: tag.name}]
    focus(%{dialog | picked: picked, new_tag: nil}, "#edit-tag-#{tag.id}")
  end

  # Asks the browser to focus `selector` once, when the dialog renders next.
  defp focus(dialog, selector),
    do: Map.put(dialog, :focus, {System.unique_integer([:positive]), selector})

  # Keeps what the member typed and picked. An error stays until its field changes.
  defp draft(dialog, params) do
    ids = List.wrap(params["tags"])
    picked = for tag <- dialog.tags, tag.id in ids, do: %{id: tag.id, name: tag.name}
    fields = Map.merge(dialog.form.params, Map.take(params, Map.keys(dialog.form.params)))

    errors =
      Enum.filter(dialog.form.errors, fn
        {:tags, _error} -> tag_ids(picked) == tag_ids(dialog.picked)
        {field, _error} -> fields["#{field}"] == dialog.form.params["#{field}"]
      end)

    %{dialog | picked: picked, form: to_form(fields, as: :edit, errors: errors)}
  end

  defp tag_ids(tags), do: MapSet.new(tags, & &1.id)

  # Sends the changed fields as one edit. When the server refuses a tag
  # name, the project's tags are read again and the edit is sent once more
  # without the tags that are gone, `dropped`, which the flash then names.
  defp save_edit(socket, actor, dialog, dropped) do
    %{project: project} = socket.assigns
    body = changed_fields(dialog)

    result =
      if body == %{},
        do: :unchanged,
        else: StoredChanges.update(project, actor, dialog.change_id, body)

    case result do
      {:error, {:unknown_tag, _names}} when dropped == nil ->
        synced = sync_tags(dialog, ChangeTags.list(project))
        save_edit(socket, actor, synced, synced.gone -- dialog.gone)

      {:error, reason} ->
        assign(socket, dialog: refuse_edit(dialog, reason))

      _saved when dropped in [nil, []] ->
        assign(socket, dialog: nil)

      _saved ->
        socket
        |> assign(dialog: nil)
        |> put_flash(
          :info,
          "#{deleted_tags(dropped)}, so #{dialog.change_id} does not carry #{them(dropped)}."
        )
    end
  end

  defp changed_fields(%{opened: opened, form: form, picked: picked}) do
    fields =
      for {field, value} <- form.params,
          normalized(value) != normalized(opened[field]),
          into: %{} do
        {field, if(field == "assignee" and value == "", do: nil, else: value)}
      end

    if tag_ids(picked) == MapSet.new(opened["tags"]),
      do: fields,
      else: Map.put(fields, "tags", Enum.map(picked, & &1.name))
  end

  # The server stores text trimmed with LF line breaks; a browser may send CRLF.
  defp normalized(text), do: text |> String.replace("\r\n", "\n") |> String.trim()

  # Shows the project's current `tags`: each picked tag under its current
  # name, without the ones deleted since, which `gone` names.
  defp sync_tags(dialog, tags) do
    names = Map.new(tags, &{&1.id, &1.name})
    {kept, gone} = Enum.split_with(dialog.picked, &Map.has_key?(names, &1.id))

    %{
      dialog
      | tags: tags,
        picked: Enum.map(kept, &%{&1 | name: names[&1.id]}),
        opened: Map.update!(dialog.opened, "tags", fn ids -> Enum.filter(ids, &names[&1]) end),
        gone: dialog.gone ++ gone
    }
  end

  defp deleted_tags([tag]), do: "#{tag.name} was deleted meanwhile"

  defp deleted_tags(tags),
    do: "#{Enum.map_join(tags, ", ", & &1.name)} were deleted meanwhile"

  defp them([_tag]), do: "it"
  defp them(_tags), do: "them"

  defp refuse_edit(dialog, :not_found),
    do: %{dialog | error: "The change was deleted, so nothing was saved."}

  defp refuse_edit(dialog, reason) do
    errors = edit_errors(reason)
    form = to_form(dialog.form.params, as: :edit, errors: errors)
    first = Enum.find(~w(title description assignee priority tags)a, &errors[&1])

    focus(
      %{dialog | form: form, error: nil},
      if(first == :tags, do: "#tag-picker-new", else: "#edit-#{first}")
    )
  end

  defp edit_errors({:invalid_body, errors}) do
    for {field, messages} <- errors,
        message <- messages,
        do: {String.to_existing_atom(field), {message, []}}
  end

  defp edit_errors(:unknown_assignee),
    do: [
      assignee: {"is no longer a member of this account; pick another member or Unassigned", []}
    ]

  defp edit_errors({:unknown_tag, names}),
    do: [
      tags:
        {"The project has no tag named #{Enum.join(names, ", ")}. Save again to use the tags " <>
           "picked here.", []}
    ]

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
    if connected?(socket),
      do: assign(socket, dialog: sync_tags(dialog, ChangeTags.list(socket.assigns.project))),
      else: socket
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

  attr :focus, :any, required: true, doc: "nil, or the `{id, selector}` `focus/2` stores"

  # LiveView gives focus back to the submit button once a submit returns, so
  # the hook waits a frame before it moves focus, which `JS.focus/1` does not.
  defp move_focus(assigns) do
    ~H"""
    <span
      :if={@focus}
      id={"dialog-focus-#{elem(@focus, 0)}"}
      hidden
      phx-hook=".MoveFocus"
      data-focus={elem(@focus, 1)}
    ></span>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".MoveFocus">
      export default {
        mounted() {
          requestAnimationFrame(() => document.querySelector(this.el.dataset.focus)?.focus());
        }
      }
    </script>
    """
  end

  attr :dialog, :map, required: true

  defp move_dialog(assigns) do
    ~H"""
    <.editor_dialog id="move-dialog" title={move_title(@dialog)} on_cancel="cancel_dialog">
      <.form for={@dialog.form} id="move-dialog-form" phx-submit="confirm_move" class="space-y-4">
        <p class="text-sm">
          <span class="font-mono">{@dialog.change_id}</span>
          moves from {state_label(@dialog.from)} to {state_label(@dialog.to)}{move_effect(@dialog)}
        </p>
        <div :if={@dialog.to == "ready_for_agent"} class="space-y-1 text-sm">
          <div class="flex flex-wrap items-center gap-2">
            <p>
              Version <span id="move-dialog-version" class="font-mono">{@dialog.version}</span>, the latest
            </p>
            <.change_type id="move-dialog-type" of={@dialog} />
            <span id="move-dialog-validity"><.validity_badge valid={@dialog.valid} /></span>
          </div>
          <p class="text-muted">The server validates it again before approving it.</p>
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
              true -> move_title(@dialog)
            end}
          </.button>
        </.dialog_actions>
      </.form>
    </.editor_dialog>
    """
  end

  defp move_title(%{to: "ready_for_agent"}), do: "Approve change"
  defp move_title(%{to: "abandoned"}), do: "Abandon change"
  defp move_title(%{from: "abandoned"}), do: "Restore change"
  defp move_title(%{to: to}), do: "Send back to #{state_label(to)}"

  # What the move means beyond its two states, ending the sentence.
  defp move_effect(%{to: "ready_for_agent"}), do: ", where an agent can start on it."

  defp move_effect(%{from: "abandoned"}), do: "."

  defp move_effect(%{from: from, to: to}) do
    withdraws =
      if from in ~w(ready_for_agent in_progress in_review), do: " and loses its approval"

    restore = if to == "abandoned", do: " You can restore it later."
    "#{withdraws}.#{restore}"
  end

  attr :dialog, :map, required: true

  defp edit_dialog(assigns) do
    ~H"""
    <.editor_dialog id="edit-dialog" title="Edit change" on_cancel="cancel_dialog">
      <.move_focus focus={@dialog.focus} />
      <%!-- The new tag's field is inside #edit-form but belongs to this form, since forms can't nest. --%>
      <.form
        :if={@dialog.new_tag}
        for={@dialog.new_tag}
        id="tag-picker-new-form"
        phx-change="draft_edit"
        phx-submit="create_tag"
      >
      </.form>
      <.form for={@dialog.form} id="edit-form" phx-change="draft_edit" phx-submit="save_edit">
        <p id="edit-dialog-change" class="mb-4 break-words font-mono text-xs text-muted">
          {@dialog.change_id}
        </p>
        <.input
          field={@dialog.form[:title]}
          id="edit-title"
          label="Title"
          autocomplete="off"
          phx-debounce="300"
        />
        <.input
          field={@dialog.form[:description]}
          id="edit-description"
          type="textarea"
          label="Description"
          phx-debounce="300"
        />
        <div class="mb-4 grid gap-4 sm:grid-cols-2">
          <.input
            field={@dialog.form[:assignee]}
            id="edit-assignee"
            type="select"
            label="Assignee"
            options={[{"Unassigned", ""} | Enum.map(@dialog.emails, &{&1, &1})]}
          />
          <.input
            field={@dialog.form[:priority]}
            id="edit-priority"
            type="select"
            label="Priority"
            options={Enum.map(Enum.reverse(Change.priorities()), &{priority_label(&1), &1})}
          />
        </div>
        <.tag_picker dialog={@dialog} />
        <div :if={@dialog.error} id="edit-dialog-error" class="mt-4">
          <.notice kind="warning">{@dialog.error}</.notice>
        </div>
        <.dialog_actions>
          <.button type="button" variant="ghost" phx-click="cancel_dialog">Cancel</.button>
          <.button id="edit-save" variant="primary" phx-disable-with="Saving…">
            Save changes
          </.button>
        </.dialog_actions>
      </.form>
    </.editor_dialog>
    """
  end

  attr :dialog, :map, required: true

  defp tag_picker(assigns) do
    ~H"""
    <div
      id="tag-picker"
      role="group"
      aria-labelledby="tag-picker-label"
      aria-describedby={@dialog.form.errors[:tags] && "tag-picker-error"}
    >
      <div class="mb-2 flex items-center justify-between gap-3">
        <span id="tag-picker-label" class="ui-field-label mb-0">Tags</span>
        <.button
          id="tag-picker-new"
          type="button"
          variant="ghost"
          size="sm"
          class="-mr-3"
          icon={if @dialog.new_tag, do: "hero-minus-micro", else: "hero-plus-micro"}
          aria-expanded={to_string(@dialog.new_tag != nil)}
          phx-click="toggle_new_tag"
        >
          New tag
        </.button>
      </div>
      <input type="hidden" name="edit[tags][]" value="" />
      <p :if={@dialog.tags == []} class="text-sm text-muted">
        This project has no tags yet.
      </p>
      <ul
        :if={@dialog.tags != []}
        class="-m-1 flex max-h-42 flex-wrap gap-2 overflow-y-auto p-1"
      >
        <li :for={tag <- @dialog.tags} class="min-w-0">
          <label class="change-tag tag-pick" data-color={tag.color}>
            <input
              id={"edit-tag-#{tag.id}"}
              type="checkbox"
              name="edit[tags][]"
              value={tag.id}
              checked={Enum.any?(@dialog.picked, &(&1.id == tag.id))}
            />
            <span class="min-w-0">{tag.name}</span>
          </label>
        </li>
      </ul>
      <p :if={error = @dialog.form.errors[:tags]} id="tag-picker-error" class="ui-field-error">
        <.icon name="hero-exclamation-circle-mini" class="size-4 shrink-0" />
        {elem(error, 0)}
      </p>
      <div :if={@dialog.gone != []} id="tag-picker-message" role="status" class="mt-4">
        <.notice kind="info">
          {deleted_tags(@dialog.gone)}, so this change no longer has {them(@dialog.gone)}.
        </.notice>
      </div>
      <.field_row :if={@dialog.new_tag} class="mt-3">
        <.input
          field={@dialog.new_tag[:name]}
          id="tag-picker-new-name"
          form="tag-picker-new-form"
          label="New tag name"
          autocomplete="off"
          phx-debounce="300"
        />
        <:actions>
          <.button
            id="tag-picker-create"
            type="button"
            variant="outline"
            phx-click={JS.dispatch("submit", to: "#tag-picker-new-form")}
          >
            Create tag
          </.button>
        </:actions>
      </.field_row>
    </div>
    """
  end

  attr :dialog, :map, required: true

  defp new_change_dialog(assigns) do
    ~H"""
    <.editor_dialog id="new-change-dialog" title="New change" on_cancel="cancel_dialog">
      <.move_focus focus={@dialog.focus} />
      <.form for={@dialog.form} id="new-change-form" phx-submit="create_change">
        <.input field={@dialog.form[:title]} label="Title" autocomplete="off" />
        <.input
          field={@dialog.form[:id]}
          label="Id"
          hint="1 to 64 lowercase letters, digits and hyphens, starting with a letter or digit. You can't change it later."
          class="ui-input font-mono"
          placeholder="add-login"
          autocomplete="off"
          autocapitalize="none"
          spellcheck="false"
        />
        <.input
          field={@dialog.form[:type]}
          type="select"
          label="Type"
          options={Enum.map(Change.types(), &{type_label(&1), &1})}
          hint="A fix needs a scenario that proves the bug is gone. A chore changes no behavior, so it has no specs or scenarios."
        />
        <.input
          field={@dialog.form[:description]}
          type="textarea"
          label="Description (optional)"
        />
        <p class="text-sm text-muted">The change starts in Backlog. You add its files next.</p>
        <.dialog_actions>
          <.button type="button" variant="ghost" phx-click="cancel_dialog">Cancel</.button>
          <.button id="new-change-create" variant="primary" phx-disable-with="Creating…">
            Create change
          </.button>
        </.dialog_actions>
      </.form>
    </.editor_dialog>
    """
  end
end
