defmodule GoodFlowsWeb.StoredChangeLive.Editor do
  @moduledoc """
  The editor of a change's files on its detail page
  (`GoodFlowsWeb.StoredChangeLive.Show`): Edit on the latest version of a
  change in Backlog, Ready for human or Ready for agent, or Write the change
  for a change in Backlog with no version, which starts from the template
  `change.md` of the change's type and, except for a chore, a template
  `qa-scenarios.md`. A draft without `qa-scenarios.md` offers to add that
  template.

  The editor holds one draft of every file and artifact. The page's
  `.ChangeEditor` hook keeps a copy of it in the browser and sends it back
  with `restore_draft` after a lost connection; the server stores none of
  it. A draft is validated through `GoodFlows.StoredChanges.validate/2`,
  one run at a time, after the member pauses for
  `config :good_flows, :draft_validation_delay_ms` (default 1,000, the
  textarea's 300 ms debounce included), and a
  result is shown only for the text it validated. The preview renders each
  file as the detail page does, with an image whose URL is exactly the
  citation of an image artifact of the draft shown inline.

  Save sends the whole draft as one push as the signed-in member
  (`GoodFlows.Review.dashboard_actor/1`), with source `{commit: null,
  branch: null, dirty: true}` and the draft's base version. Artifacts the
  project does not store are uploaded by the browser straight to the
  object store through the presigned uploads of the pending push, then the
  push is committed. A refused or failed save keeps the draft and says why;
  a `version_conflict` shows what the latest version changed since the
  draft's base, with Keep my draft and Discard my draft. Save, the draft's
  validity and a failed save's reason stay at the foot of the window while
  the editor is in view.

  While the editor is open, each project event about the change shows as a
  banner. A change deleted (or deleted and created again) while the draft
  has unsaved edits keeps the page and refuses to save. A draft restored
  while its project is archived is shown read-only, with no Save.
  """
  use GoodFlowsWeb, :html

  import Phoenix.LiveView,
    only: [start_async: 3, push_event: 3, put_flash: 3]

  import GoodFlowsWeb.StoredChangeComponents, only: [count_noun: 2, validity_badge: 1]

  alias GoodFlows.Caches.ObjectStore
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Projects
  alias GoodFlows.StoredChanges
  alias GoodFlows.StoredChanges.{Artifacts, Change, Files, Push}
  alias GoodFlowsWeb.ArchivedProject
  alias GoodFlowsWeb.ScenarioMarkdown
  alias GoodFlowsWeb.StoredChangeLive.Actions

  @editable ~w(backlog ready_for_human ready_for_agent)
  @locked ~w(in_progress in_review done abandoned)
  @source %{"commit" => nil, "branch" => nil, "dirty" => true}
  @inline_types ~w(image/png image/jpeg image/gif image/webp)
  @citation ~r/\A(artifacts(?:\/[A-Za-z0-9][A-Za-z0-9._-]*)+)#sha256=([0-9a-f]{64})\z/
  @sha256 ~r/\A[0-9a-f]{64}\z/
  @media_type ~r/\A[A-Za-z0-9!#$&^_.+-]+\/[A-Za-z0-9!#$&^_.+-]+\z/
  @default_delay_ms 1_000
  @debounce_ms 300
  @default_max_body_bytes 16_777_216
  @max_banners 10
  # Presigned previews are signed again once older than this, or half
  # their lifetime when that is shorter.
  @url_max_age_s 300

  @events ~w(edit_content write_change editor_cancel discard_confirm discard_cancel select_file
             draft_change add_spec add_scenarios remove_file add_artifact remove_artifact
             editor_save
             save_confirm_ok save_confirm_cancel upload_progress uploads_finished conflict_keep
             conflict_discard restore_draft)

  @doc "The events `handle_event/4` takes."
  @spec events() :: [String.t()]
  def events, do: @events

  @doc "Sets the assigns the editor reads: no editor open."
  @spec init(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def init(socket), do: assign(socket, editor: nil, validate_token: nil)

  @doc """
  What the page offers for editing the change: `:edit`, `:write`, or
  `{:no, reason}` with `reason` one of `:not_latest`, `:abandoned_empty`
  or `{:state, state}`.
  """
  @spec offer(map(), map() | nil, map() | nil) :: :edit | :write | {:no, term()}
  def offer(change, nil, _latest) do
    case change.state do
      "backlog" -> :write
      "abandoned" -> {:no, :abandoned_empty}
      state -> {:no, {:state, state}}
    end
  end

  def offer(change, version, latest) do
    cond do
      version.version != latest.version -> {:no, :not_latest}
      change.state in @editable -> :edit
      true -> {:no, {:state, change.state}}
    end
  end

  @doc "The base version the open editor's draft came from, or nil with no editor."
  @spec base_version(Phoenix.LiveView.Socket.t()) :: non_neg_integer() | nil
  def base_version(%{assigns: %{editor: %{base_version: n}}}), do: n
  def base_version(_socket), do: nil

  @doc """
  Whether the page keeps an open draft with unsaved edits instead of
  redirecting when it finds the change deleted; marks the draft deleted.
  """
  @spec keep_deleted(Phoenix.LiveView.Socket.t()) ::
          {:keep, Phoenix.LiveView.Socket.t()} | :redirect
  def keep_deleted(%{assigns: %{editor: %{} = editor}} = socket) do
    if dirty?(editor),
      do: {:keep, assign(socket, editor: %{editor | deleted: true, confirm: nil})},
      else: :redirect
  end

  def keep_deleted(_socket), do: :redirect

  @doc """
  After the page refused an editor event because the project is archived:
  a save waiting on its uploads ends, with the archived message, so the
  draft can be edited and closed again.
  """
  @spec archived_refusal(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def archived_refusal(%{assigns: %{editor: %{saving: :uploading} = editor}} = socket) do
    message = ArchivedProject.message(socket.assigns.project)
    put_editor(socket, %{editor | saving: nil, save_error: message})
  end

  def archived_refusal(socket), do: socket

  @doc """
  After a refresh, adds a banner for each event about the change since the
  last one, naming what happened and who did it.
  """
  @spec refresh(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def refresh(%{assigns: %{editor: %{} = editor}} = socket) do
    {events, cursor} =
      ProjectEvents.change_events(socket.assigns.project, socket.assigns.change_id, editor.cursor)

    banners = Enum.map(events, &banner/1)
    banners = Enum.take(editor.banners ++ banners, -@max_banners)
    editor = fresh_urls(socket, %{editor | banners: banners, cursor: cursor})
    assign(socket, editor: editor)
  end

  def refresh(socket), do: socket

  defp banner(event) do
    who = actor_name(event)
    data = event.data

    text =
      case event.type do
        "change_pushed" ->
          where = if event.actor_channel == "dashboard", do: " in the dashboard", else: ""

          "#{who} saved version #{data["version"]}#{where}. Your draft is unchanged; Save " <>
            "shows what that version changed before anything is replaced."

        "change_state_changed" ->
          from = if data["from"], do: Actions.state_label(data["from"]), else: "nothing"
          by_cr = if n = data["change_request_number"], do: " (change request ##{n})", else: ""

          "#{who}#{by_cr} moved the change from #{from} to #{Actions.state_label(data["to"])}."

        "change_updated" ->
          fields = data |> Map.keys() |> Enum.reject(&(&1 == "change_id")) |> Enum.sort()
          "#{who} edited the change's #{Enum.join(fields, ", ")}."

        "change_deleted" ->
          "#{who} deleted the change."
      end

    %{id: event.id, text: text}
  end

  defp actor_name(%{actor_membership: %{user: %{email: email}}}), do: email
  defp actor_name(%{actor_channel: nil}), do: "The server"
  defp actor_name(_event), do: "A former member"

  ## Opening and closing

  defp open(socket, :edit) do
    %{project: project, change_id: change_id} = socket.assigns

    case StoredChanges.get(project, change_id) do
      {:ok, %{change: change, version: %{} = version}} when change.state in @editable ->
        if change.id == socket.assigns.change_uuid do
          artifacts = version_artifacts(version)
          open_draft(socket, version.version, version.files, artifacts, version.files, artifacts)
        else
          socket
        end

      _other ->
        put_flash(
          socket,
          :error,
          "#{change_id} can no longer be edited: it changed meanwhile. Read the page again."
        )
    end
  end

  defp open(socket, :write) do
    %{change_id: id, change: change} = socket.assigns
    type = Change.type(change)
    files = %{"change.md" => change_template(id, change.description, type)}

    files =
      if type == "chore",
        do: files,
        else: Map.put(files, "qa-scenarios.md", scenarios_template(id))

    open_draft(socket, 0, files, %{}, %{}, %{})
  end

  defp open_draft(socket, base_version, files, artifacts, base_files, base_artifacts) do
    editor = %{
      base_version: base_version,
      base_files: base_files,
      base_artifacts: base_artifacts,
      initial: {files, artifacts},
      files: files,
      artifacts: artifacts,
      selected: "change.md",
      rev: 0,
      spec_form: to_form(%{"capability" => ""}, as: :spec),
      artifact_error: nil,
      validation: nil,
      validating: nil,
      saving: nil,
      queued_save: nil,
      push_id: nil,
      uploads: [],
      progress: %{},
      save_error: nil,
      notice: nil,
      confirm: nil,
      conflict: nil,
      banners: [],
      cursor: ProjectEvents.newest_id(socket.assigns.project),
      deleted: false,
      archived: false,
      store?: ObjectStore.configured?(),
      urls: %{},
      urls_at: nil,
      urls_timer: nil
    }

    socket
    |> assign(editor: sign_urls(socket, editor))
    |> push_draft()
    |> focus("#draft-text")
  end

  # Moves keyboard focus once the page is patched (see the hook).
  # `to` is a selector or a list of them, the first one found taking focus.
  defp focus(socket, to), do: push_event(socket, "editor:focus", %{to: List.wrap(to)})

  defp version_artifacts(version) do
    Map.new(version.artifacts, fn artifact ->
      {artifact.path,
       %{
         path: artifact.path,
         size: artifact.object.size,
         content_type: artifact.object.content_type,
         sha256: artifact.object.sha256,
         local_url: nil
       }}
    end)
  end

  @doc """
  The template `change.md` Write the change starts from for a change of
  `type`, with the change's description, when it has one, under Why. A
  feature's names no type, which means feature.
  """
  @spec change_template(String.t(), String.t() | nil, String.t()) :: String.t()
  def change_template(id, description, type) do
    why = if description, do: "\n#{description}\n", else: ""
    type_line = if type == "feature", do: "", else: "type: #{type}\n"
    headings = Enum.map_join(headings(type), "\n", &"## #{&1}\n")

    """
    ---
    format: goodflows-change/2
    id: #{id}
    #{type_line}size: small
    door: two_way
    capabilities: []
    depends_on: []
    goals: []
    non_goals: []
    anti_goals: []
    decisions: []
    left_to_builder: []
    ---

    ## Why
    #{why}
    #{headings}\
    """
  end

  # What the draft asks for after Why.
  defp headings("feature"), do: ["Context", "Approaches"]
  defp headings("fix"), do: ["Symptom", "Cause", "Expected behavior"]
  defp headings("chore"), do: ["What changes"]

  @doc """
  The template intent `qa-scenarios.md` Write the change starts from and
  Add qa-scenarios.md adds.
  """
  @spec scenarios_template(String.t()) :: String.t()
  def scenarios_template(id) do
    """
    ---
    format: qa-scenarios/2
    source: intent
    change: "#{id}"
    specs: uncommitted
    review: null
    scenarios:
      - id: 1
        name: "First scenario"
        priority: must
    ---

    # QA: #{id}

    ## Scenarios

    ### 1. First scenario (Must)

    1. Do something.
       - Expect: what happens.
    """
  end

  # A validation still running is left to finish, and its result is
  # dropped: killing a task in the middle of a query would break its
  # database connection.
  defp close(socket) do
    socket
    |> assign(editor: nil, validate_token: nil)
    |> push_event("editor:closed", %{})
    |> focus(~w(#edit-content #write-change #flash-info #flash-error #edit-unavailable))
  end

  # Sends the browser its copy of the draft.
  defp push_draft(%{assigns: %{editor: editor}} = socket) do
    push_event(socket, "editor:draft", %{
      change_uuid: socket.assigns.change_uuid,
      base_version: editor.base_version,
      files: editor.files,
      artifacts:
        Enum.map(
          sorted_artifacts(editor),
          &Map.take(&1, ~w(path size content_type sha256 local_url)a)
        ),
      selected: editor.selected,
      dirty: dirty?(editor)
    })
  end

  @doc "Whether the draft differs from what the editor opened."
  @spec dirty?(map()) :: boolean()
  def dirty?(%{initial: {files, artifacts}} = editor),
    do: editor.files != files or decls(editor.artifacts) != decls(artifacts)

  defp sorted_artifacts(editor), do: editor.artifacts |> Map.values() |> Enum.sort_by(& &1.path)

  defp decls(artifacts) do
    artifacts
    |> Map.values()
    |> Enum.sort_by(& &1.path)
    |> Enum.map(
      &%{
        "path" => &1.path,
        "size" => &1.size,
        "content_type" => &1.content_type,
        "sha256" => &1.sha256
      }
    )
  end

  # Presigns a short-lived download of each artifact of the draft the
  # project already stores, for the preview.
  defp sign_urls(socket, editor) do
    shas = editor.artifacts |> Map.values() |> Enum.map(& &1.sha256) |> Enum.uniq()

    urls =
      if editor.store? do
        socket.assigns.project
        |> StoredChanges.verified_objects(shas)
        |> Map.new(fn {sha, object} ->
          # Only an image type renders inline; anything else downloads as
          # bytes, so SVG or HTML never runs on the store's origin.
          {sha,
           StoredChanges.download_url(object,
             attachment: object.content_type not in @inline_types
           )}
        end)
      else
        %{}
      end

    %{editor | urls: urls, urls_at: System.monotonic_time(:second)}
    |> schedule_signing()
  end

  defp fresh_urls(socket, editor) do
    if System.monotonic_time(:second) - editor.urls_at >= url_max_age(),
      do: sign_urls(socket, editor),
      else: editor
  end

  defp url_max_age, do: min(@url_max_age_s, div(StoredChanges.download_ttl(), 2))

  # Signs the previews again once they reach their age limit while the
  # member is idle; each signing replaces the timer of the one before.
  defp schedule_signing(editor) do
    with {_token, timer} <- editor.urls_timer, do: Process.cancel_timer(timer)
    token = make_ref()
    delay = max(url_max_age(), 1) * 1_000
    %{editor | urls_timer: {token, Process.send_after(self(), {:editor_urls, token}, delay)}}
  end

  ## Events

  @doc """
  Handles the editor's events. `reload` is the page's reload, called after
  a save stores a version.
  """
  @spec handle_event(String.t(), map(), Phoenix.LiveView.Socket.t(), fun()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_event("edit_content", _params, %{assigns: %{editor: nil}} = socket, _reload) do
    %{change: change, version: version, latest: latest} = socket.assigns

    case offer(change, version, latest) do
      :edit -> {:noreply, open(socket, :edit)}
      _other -> {:noreply, socket}
    end
  end

  def handle_event("write_change", _params, %{assigns: %{editor: nil}} = socket, _reload) do
    %{change: change, version: version, latest: latest} = socket.assigns

    case offer(change, version, latest) do
      :write -> {:noreply, open(socket, :write)}
      _other -> {:noreply, socket}
    end
  end

  def handle_event(
        "restore_draft",
        params,
        %{assigns: %{editor: nil, gone: true}} = socket,
        _reload
      ),
      do: {:noreply, restore_gone(socket, params)}

  def handle_event("restore_draft", params, %{assigns: %{editor: nil}} = socket, _reload),
    do: {:noreply, restore(socket, params)}

  def handle_event(_event, _params, %{assigns: %{editor: nil}} = socket, _reload),
    do: {:noreply, socket}

  def handle_event("editor_cancel", _params, %{assigns: %{editor: editor}} = socket, _reload) do
    cond do
      editor.saving -> {:noreply, socket}
      dirty?(editor) -> {:noreply, put_editor(socket, %{editor | confirm: :discard})}
      true -> {:noreply, close(socket)}
    end
  end

  def handle_event("discard_confirm", _params, %{assigns: %{editor: editor}} = socket, _reload) do
    if editor.saving, do: {:noreply, socket}, else: {:noreply, close(socket)}
  end

  def handle_event(event, _params, %{assigns: %{editor: editor}} = socket, _reload)
      when event in ~w(discard_cancel save_confirm_cancel),
      do: {:noreply, put_editor(socket, %{editor | confirm: nil})}

  def handle_event(
        "select_file",
        %{"path" => path} = params,
        %{assigns: %{editor: editor}} = socket,
        _reload
      ) do
    if Map.has_key?(editor.files, path) do
      socket =
        socket |> put_editor(fresh_urls(socket, %{editor | selected: path})) |> push_selected()

      # A finding's path opens its file ready to type in.
      {:noreply, if(params["focus"], do: focus(socket, "#draft-text"), else: socket)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("draft_change", %{"path" => path, "text" => text}, socket, _reload)
      when is_binary(text) do
    editor = socket.assigns.editor

    if path == editor.selected and path != "verification.md" and Map.has_key?(editor.files, path) and
         not frozen?(editor) do
      text = String.replace(text, "\r\n", "\n")
      updated = %{editor | files: Map.put(editor.files, path, text), rev: editor.rev + 1}
      updated = fresh_urls(socket, updated)

      socket =
        socket
        |> put_editor(updated)
        |> schedule_validation()

      socket =
        if dirty?(editor) != dirty?(updated),
          do: push_event(socket, "editor:dirty", %{dirty: dirty?(updated)}),
          else: socket

      {:noreply, socket}
    else
      {:noreply, socket}
    end
  end

  # While a save runs its body is already sent, and a deleted change or an
  # archived project takes no save, so the draft takes no edits.
  def handle_event(event, _params, %{assigns: %{editor: editor}} = socket, _reload)
      when event in ~w(draft_change add_spec add_scenarios remove_file add_artifact remove_artifact) and
             (editor.saving != nil or editor.deleted or editor.archived),
      do: {:noreply, socket}

  def handle_event("add_spec", %{"spec" => %{"capability" => capability}}, socket, _reload) do
    editor = socket.assigns.editor
    capability = String.trim(to_string(capability))
    path = "specs/#{capability}/spec.md"

    error =
      cond do
        not Push.path?(path) ->
          "#{capability} is not a capability name: use one or more /-separated segments " <>
            "matching [a-z0-9][a-z0-9-]*, such as auth or billing/invoices"

        Map.has_key?(editor.files, path) ->
          "#{path} is already in the draft; pick it in the file list to edit it"

        true ->
          nil
      end

    if error do
      form = to_form(%{"capability" => capability}, as: :spec, errors: [capability: {error, []}])
      {:noreply, put_editor(socket, %{editor | spec_form: form})}
    else
      files = Map.put(editor.files, path, "## ADDED Requirements\n")

      editor = %{
        editor
        | files: files,
          selected: path,
          rev: editor.rev + 1,
          spec_form: to_form(%{"capability" => ""}, as: :spec)
      }

      {:noreply,
       socket
       |> put_editor(editor)
       |> schedule_validation()
       |> push_draft()
       |> push_event("gf:popover", %{id: "spec-delta", action: "hide"})
       |> focus("#draft-text")}
    end
  end

  def handle_event("add_scenarios", _params, %{assigns: %{editor: editor}} = socket, _reload) do
    path = "qa-scenarios.md"

    if Map.has_key?(editor.files, path) do
      {:noreply, socket}
    else
      files = Map.put(editor.files, path, scenarios_template(socket.assigns.change_id))
      editor = %{editor | files: files, selected: path, rev: editor.rev + 1}

      {:noreply,
       socket
       |> put_editor(editor)
       |> schedule_validation()
       |> push_draft()
       |> focus("#draft-text")}
    end
  end

  def handle_event("remove_file", %{"file" => path}, socket, _reload) do
    editor = socket.assigns.editor

    if path in ~w(change.md verification.md) or not Map.has_key?(editor.files, path) do
      {:noreply, socket}
    else
      selected = if editor.selected == path, do: "change.md", else: editor.selected
      files = Map.delete(editor.files, path)
      editor = %{editor | files: files, selected: selected, rev: editor.rev + 1}
      socket = socket |> put_editor(editor) |> schedule_validation() |> push_draft()

      {:noreply, if(path == "qa-scenarios.md", do: focus(socket, "#add-scenarios"), else: socket)}
    end
  end

  def handle_event("add_artifact", params, socket, _reload) do
    editor = socket.assigns.editor

    case new_artifact(editor, params) do
      {:ok, artifact} ->
        artifacts = Map.put(editor.artifacts, artifact.path, artifact)
        editor = %{editor | artifacts: artifacts, artifact_error: nil, rev: editor.rev + 1}
        editor = sign_urls(socket, editor)
        {:noreply, socket |> put_editor(editor) |> schedule_validation() |> push_draft()}

      {:error, message} ->
        {:noreply, put_editor(socket, %{editor | artifact_error: message})}
    end
  end

  def handle_event("remove_artifact", %{"path" => path}, socket, _reload) do
    editor = socket.assigns.editor
    artifacts = Map.delete(editor.artifacts, path)
    editor = %{editor | artifacts: artifacts, artifact_error: nil, rev: editor.rev + 1}
    {:noreply, socket |> put_editor(editor) |> schedule_validation() |> push_draft()}
  end

  def handle_event("editor_save", _params, %{assigns: %{editor: editor}} = socket, _reload) do
    cond do
      editor.saving ->
        {:noreply, socket}

      editor.deleted ->
        {:noreply, put_editor(socket, %{editor | save_error: deleted_error(socket)})}

      socket.assigns.change.state == "ready_for_agent" ->
        confirm = %{version: socket.assigns.change.approved_version}
        {:noreply, put_editor(socket, %{editor | confirm: confirm})}

      true ->
        {:noreply, start_save(socket)}
    end
  end

  def handle_event("save_confirm_ok", _params, %{assigns: %{editor: editor}} = socket, _reload) do
    if match?(%{version: _}, editor.confirm) and editor.saving == nil and not editor.deleted,
      do: {:noreply, socket |> put_editor(%{editor | confirm: nil}) |> start_save()},
      else: {:noreply, socket}
  end

  def handle_event("upload_progress", %{"sha256" => sha, "loaded" => loaded}, socket, _reload)
      when is_integer(loaded) do
    editor = socket.assigns.editor

    if editor.saving == :uploading,
      do:
        {:noreply,
         put_editor(socket, %{editor | progress: Map.put(editor.progress, sha, loaded)})},
      else: {:noreply, socket}
  end

  def handle_event("uploads_finished", %{"push_id" => push_id} = params, socket, _reload) do
    editor = socket.assigns.editor

    cond do
      editor.saving != :uploading or push_id != editor.push_id ->
        {:noreply, socket}

      (failed = List.wrap(params["failed"])) != [] ->
        {:noreply,
         put_editor(socket, %{editor | saving: nil, save_error: upload_error(editor, failed)})}

      true ->
        {:noreply, start_commit(socket)}
    end
  end

  # Keep and Discard move the draft's base, so the page reloads to show
  # that version in its version panel.
  def handle_event("conflict_keep", _params, %{assigns: %{editor: editor}} = socket, reload) do
    case editor.conflict do
      %{latest: latest} when not editor.deleted ->
        artifacts = if latest, do: version_artifacts(latest), else: %{}
        files = if latest, do: latest.files, else: %{}

        editor = %{
          editor
          | base_version: if(latest, do: latest.version, else: 0),
            base_files: files,
            base_artifacts: artifacts,
            initial: {files, artifacts},
            conflict: nil,
            push_id: nil,
            save_error: nil,
            notice:
              "Your draft now builds on version #{if latest, do: latest.version, else: 0}. " <>
                "Save again to replace that version's files and artifacts with your draft's."
        }

        {:noreply, socket |> put_editor(editor) |> push_draft() |> reload.()}

      _other ->
        {:noreply, socket}
    end
  end

  def handle_event("conflict_discard", _params, %{assigns: %{editor: editor}} = socket, reload) do
    case editor.conflict do
      %{latest: %{} = latest} ->
        artifacts = version_artifacts(latest)

        socket =
          open_draft(socket, latest.version, latest.files, artifacts, latest.files, artifacts)

        socket =
          put_editor(socket, %{
            socket.assigns.editor
            | banners: editor.banners,
              cursor: editor.cursor
          })

        {:noreply, reload.(socket)}

      %{latest: nil} ->
        {:noreply, socket |> close() |> open(:write) |> reload.()}

      _other ->
        {:noreply, socket}
    end
  end

  def handle_event(_event, _params, socket, _reload), do: {:noreply, socket}

  defp put_editor(socket, editor), do: assign(socket, editor: editor)

  defp frozen?(editor), do: editor.saving != nil or editor.deleted or editor.archived

  defp push_selected(socket),
    do: push_event(socket, "editor:selected", %{selected: socket.assigns.editor.selected})

  # The browser's copy of a draft, sent again after a lost connection.
  defp restore(socket, params) do
    with true <- params["change_uuid"] == socket.assigns.change_uuid,
         %{} = files <- params["files"],
         true <- Enum.all?(files, fn {path, text} -> Push.path?(path) and is_binary(text) end),
         true <- Map.has_key?(files, "change.md"),
         base when is_integer(base) and base >= 0 <- params["base_version"],
         {:ok, base_files, base_artifacts} <- base_of(socket, base) do
      artifacts = restored_artifacts(params["artifacts"])

      selected =
        if Map.has_key?(files, params["selected"]), do: params["selected"], else: "change.md"

      # Only a build writes verification.md: the draft keeps the base's.
      files =
        case base_files do
          %{"verification.md" => text} -> Map.put(files, "verification.md", text)
          _none -> Map.delete(files, "verification.md")
        end

      selected = if Map.has_key?(files, selected), do: selected, else: "change.md"
      socket = open_draft(socket, base, base_files, base_artifacts, base_files, base_artifacts)

      editor = %{
        socket.assigns.editor
        | files: files,
          artifacts: artifacts,
          selected: selected,
          archived: Projects.archived_id?(socket.assigns.project.id)
      }

      editor = sign_urls(socket, editor)
      socket |> put_editor(editor) |> schedule_validation() |> push_draft()
    else
      _other -> socket
    end
  end

  # The browser's copy of a draft whose change was deleted, or deleted and
  # created again, while the page was disconnected: shown read-only, with
  # save refused, until the member leaves.
  defp restore_gone(socket, params) do
    with true <- params["change_uuid"] == socket.assigns.change_uuid,
         %{} = files <- params["files"],
         true <- Enum.all?(files, fn {path, text} -> Push.path?(path) and is_binary(text) end),
         true <- Map.has_key?(files, "change.md"),
         base when is_integer(base) and base >= 0 <- params["base_version"] do
      selected =
        if Map.has_key?(files, params["selected"]), do: params["selected"], else: "change.md"

      socket = open_draft(socket, base, %{}, %{}, %{}, %{})

      editor = %{
        socket.assigns.editor
        | files: files,
          artifacts: restored_artifacts(params["artifacts"]),
          selected: selected,
          deleted: true,
          archived: Projects.archived_id?(socket.assigns.project.id)
      }

      socket |> put_editor(sign_urls(socket, editor)) |> push_draft()
    else
      _other -> socket
    end
  end

  defp restored_artifacts(entries) do
    entries
    |> List.wrap()
    |> Enum.reduce(%{}, fn entry, acc ->
      case new_artifact(%{artifacts: acc}, entry) do
        {:ok, artifact} -> Map.put(acc, artifact.path, artifact)
        {:error, _message} -> acc
      end
    end)
  end

  defp base_of(_socket, 0), do: {:ok, %{}, %{}}

  defp base_of(socket, n) do
    case StoredChanges.get_version(socket.assigns.project, socket.assigns.change_id, n) do
      {:ok, version} ->
        if version.stored_change.id == socket.assigns.change_uuid,
          do: {:ok, version.files, version_artifacts(version)},
          else: :error

      _error ->
        :error
    end
  end

  # An artifact the browser hashed, checked against the push rules with
  # the draft's other artifacts before anything is sent.
  defp new_artifact(editor, params) do
    path = to_string(params["path"])

    with :ok <- check_read(path, params["size"], params["sha256"]) do
      artifact = %{
        path: path,
        size: params["size"],
        content_type: declared_type(params["content_type"]),
        sha256: params["sha256"],
        local_url: local_url(params["local_url"])
      }

      others = editor.artifacts |> Map.values() |> Enum.sort_by(& &1.path)

      case Artifacts.errors(decls_of(others ++ [artifact])) do
        [] -> {:ok, artifact}
        errors -> {:error, artifact_message(path, errors)}
      end
    end
  end

  # The browser's type when it is a valid type/subtype, else octet-stream.
  defp declared_type(type) do
    type = to_string(type)

    if Regex.match?(@media_type, type) and byte_size(type) <= 255,
      do: type,
      else: "application/octet-stream"
  end

  defp check_read(path, size, sha256) do
    max = Artifacts.max_bytes()

    cond do
      is_integer(size) and size > max ->
        {:error,
         "#{path} is over #{format_size(max)}, the most an artifact may hold. " <>
           "Pick a smaller file, nothing was sent."}

      not (is_integer(size) and size > 0) ->
        {:error, "#{path} is empty; an artifact needs at least one byte. Pick another file."}

      not (is_binary(sha256) and Regex.match?(@sha256, sha256)) ->
        {:error, "#{path} could not be read to compute its SHA-256; add it again."}

      true ->
        :ok
    end
  end

  defp artifact_message(path, errors) do
    text = errors |> Enum.map(fn {_key, message} -> message end) |> Enum.uniq() |> Enum.join("; ")
    "#{path} was not added: #{text}. Nothing was sent."
  end

  # Only a blob: URL of this page's own origin, the browser's copy.
  defp local_url(url) when is_binary(url) do
    if Regex.match?(~r/\Ablob:https?:\/\/[A-Za-z0-9.:\[\]-]+\/[A-Za-z0-9-]+\z/, url), do: url
  end

  defp local_url(_url), do: nil

  defp decls_of(artifacts),
    do:
      Enum.map(
        artifacts,
        &%{
          "path" => &1.path,
          "size" => &1.size,
          "content_type" => &1.content_type,
          "sha256" => &1.sha256
        }
      )

  ## Validation

  # Validates the draft after the member pauses: each edit replaces the
  # pending timer's token, and the timer that fires with the current token
  # starts a run unless one is running; that run's result starts the next.
  defp schedule_validation(socket) do
    token = make_ref()
    pause = Application.get_env(:good_flows, :draft_validation_delay_ms, @default_delay_ms)
    delay = max(pause - @debounce_ms, 0)

    if delay == 0,
      do: send(self(), {:editor_validate, token}),
      else: Process.send_after(self(), {:editor_validate, token}, delay)

    assign(socket, validate_token: token)
  end

  @doc "Handles the editor's validation and preview-signing timers."
  @spec handle_info(term(), Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def handle_info({:editor_validate, token}, %{assigns: %{editor: %{} = editor}} = socket) do
    if token == socket.assigns.validate_token and editor.validating == nil and
         editor.saving == nil,
       do: start_validation(socket),
       else: socket
  end

  def handle_info(
        {:editor_urls, token},
        %{assigns: %{editor: %{urls_timer: {token, _timer}} = editor}} = socket
      ),
      do: put_editor(socket, sign_urls(socket, editor))

  def handle_info(_message, socket), do: socket

  defp start_validation(%{assigns: %{editor: editor}} = socket) do
    project = socket.assigns.project
    body = validation_body(editor)
    rev = editor.rev

    socket
    |> put_editor(%{editor | validating: rev})
    |> start_async(:editor_validate, fn -> {rev, dry_run(project, body)} end)
  end

  defp validation_body(editor) do
    body = %{"files" => editor.files}
    artifacts = decls_of(sorted_artifacts(editor))
    if artifacts == [], do: body, else: Map.put(body, "artifacts", artifacts)
  end

  defp dry_run(project, body) do
    if byte_size(Jason.encode!(body)) > max_body_bytes(),
      do: {:error, :too_large},
      else: StoredChanges.validate(project, body)
  end

  defp max_body_bytes,
    do: Application.get_env(:good_flows, :stored_change_max_body_bytes, @default_max_body_bytes)

  defp validation_state(rev, result) do
    case result do
      {:ok, result} -> %{rev: rev, kind: :result, result: result}
      {:error, {:invalid_body, errors}} -> %{rev: rev, kind: :refused, errors: errors}
      {:error, :too_large} -> %{rev: rev, kind: :refused, errors: too_large_errors()}
      _unfinished -> %{rev: rev, kind: :unavailable}
    end
  end

  defp too_large_errors,
    do: %{
      "body" => [
        "is over #{format_size(max_body_bytes())} (413), so the server will refuse the " <>
          "save; make the files smaller"
      ]
    }

  @doc "Handles the editor's validation and save results."
  @spec handle_async(atom(), term(), Phoenix.LiveView.Socket.t(), fun()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_async(:editor_validate, _result, %{assigns: %{editor: nil}} = socket, _reload),
    do: {:noreply, socket}

  # A run of an editor closed or replaced meanwhile has no `validating`.
  def handle_async(
        :editor_validate,
        _result,
        %{assigns: %{editor: %{validating: nil}}} = socket,
        _reload
      ),
      do: {:noreply, socket}

  def handle_async(:editor_validate, result, %{assigns: %{editor: editor}} = socket, _reload) do
    {rev, state} =
      case result do
        {:ok, {rev, answer}} -> {rev, validation_state(rev, answer)}
        {:exit, _reason} -> {editor.validating, %{rev: editor.validating, kind: :unavailable}}
      end

    editor = %{editor | validating: nil}
    editor = if rev == editor.rev, do: %{editor | validation: state}, else: editor
    socket = put_editor(socket, editor)

    # A save waiting for this run starts now; edits made while it ran are
    # validated next.
    socket =
      cond do
        editor.queued_save -> run_save(socket, editor.queued_save)
        rev != editor.rev and editor.saving == nil -> start_validation(socket)
        true -> socket
      end

    {:noreply, socket}
  end

  def handle_async(name, _result, %{assigns: %{editor: nil}} = socket, _reload)
      when name in [:editor_save],
      do: {:noreply, socket}

  def handle_async(:editor_save, result, socket, reload) do
    editor = socket.assigns.editor

    case result do
      {:ok, {:validated, rev, answer, pushed}} ->
        editor =
          if rev == editor.rev,
            do: %{editor | validation: validation_state(rev, answer)},
            else: editor

        socket |> put_editor(editor) |> saved(pushed, reload)

      {:ok, {:pushed, pushed}} ->
        saved(socket, pushed, reload)

      {:exit, _reason} ->
        {:noreply,
         put_editor(socket, %{
           editor
           | saving: nil,
             save_error:
               "The save did not finish: the server or the connection failed while it ran. " <>
                 "Your draft is kept; Save again, and a save that was already stored is not stored twice."
         })}
    end
  end

  ## Saving

  defp start_save(socket), do: Actions.as_member(socket, &send_save(socket, &1))

  # The save validates the draft again first; with a validation still
  # running it waits for that run, so at most one runs at a time.
  defp send_save(%{assigns: %{editor: editor}} = socket, actor) do
    if byte_size(Jason.encode!(push_body(editor))) > max_body_bytes() do
      put_editor(socket, %{editor | save_error: save_message(socket, {:too_large, nil})})
    else
      editor = %{
        editor
        | saving: :pushing,
          save_error: nil,
          notice: nil,
          conflict: nil,
          confirm: nil,
          progress: %{}
      }

      if editor.validating,
        do: put_editor(socket, %{editor | queued_save: actor}),
        else: socket |> put_editor(editor) |> run_save(actor)
    end
  end

  defp run_save(%{assigns: %{editor: editor}} = socket, actor) do
    %{project: project, change_id: change_id, change_uuid: uuid} = socket.assigns
    body = push_body(editor)
    rev = editor.rev

    socket
    |> put_editor(%{editor | queued_save: nil})
    |> start_async(:editor_save, fn ->
      answer = StoredChanges.validate(project, validation_body(editor))
      {:validated, rev, answer, push(project, actor, change_id, uuid, body)}
    end)
  end

  defp start_commit(%{assigns: %{editor: editor}} = socket) do
    Actions.as_member(socket, fn actor ->
      %{project: project} = socket.assigns
      push_id = editor.push_id

      socket
      |> put_editor(%{editor | saving: :committing})
      |> start_async(:editor_save, fn ->
        {:pushed, StoredChanges.commit(project, actor, push_id)}
      end)
    end)
  end

  # The draft's push: the same body each time it is saved unchanged, so
  # a pending push is reused.
  defp push_body(editor) do
    body = %{"files" => editor.files, "source" => @source, "base_version" => editor.base_version}
    artifacts = decls_of(sorted_artifacts(editor))
    if artifacts == [], do: body, else: Map.put(body, "artifacts", artifacts)
  end

  # The server knows a change only by its id; a change deleted and created
  # again under it is not the one the draft came from.
  defp push(project, actor, change_id, uuid, body) do
    case StoredChanges.get(project, change_id) do
      {:ok, %{change: %{id: ^uuid}}} -> StoredChanges.push(project, actor, change_id, body)
      _gone -> {:error, :deleted}
    end
  end

  defp saved(socket, {:ok, status, version, _replaced}, reload)
       when status in [:created, :duplicate] do
    message =
      if status == :created,
        do: "Saved version #{version.version} of #{socket.assigns.change_id}.",
        else: "Version #{version.version} already holds this draft, so nothing new was stored."

    {:noreply, socket |> close() |> put_flash(:info, message) |> reload.()}
  end

  defp saved(socket, {:ok, :pending, pending}, _reload) do
    editor = %{
      socket.assigns.editor
      | saving: :uploading,
        push_id: pending.push_id,
        uploads: pending.uploads,
        progress: %{}
    }

    {:noreply,
     socket
     |> put_editor(editor)
     |> push_event("editor:upload", %{push_id: pending.push_id, uploads: pending.uploads})}
  end

  defp saved(socket, {:error, {:version_conflict, latest}}, _reload) do
    editor = socket.assigns.editor
    conflict = %{latest: latest, entries: conflict_entries(editor, latest)}

    {:noreply,
     socket
     |> put_editor(%{editor | saving: nil, conflict: conflict})
     |> focus("#conflict-title")}
  end

  defp saved(socket, {:error, reason}, _reload) when reason in [:not_found, :deleted] do
    if Actions.membership(socket) == nil do
      {:noreply, Actions.as_member(socket, & &1)}
    else
      editor = %{socket.assigns.editor | saving: nil, deleted: true}
      {:noreply, put_editor(socket, %{editor | save_error: deleted_error(socket)})}
    end
  end

  defp saved(socket, {:error, reason}, _reload) do
    editor = %{socket.assigns.editor | saving: nil, save_error: save_message(socket, reason)}
    {:noreply, put_editor(socket, editor)}
  end

  defp deleted_error(socket),
    do:
      "#{socket.assigns.change_id} was deleted, so the server will refuse this save and nothing " <>
        "was sent. Copy the files you need from the draft; it stays open until you leave the page."

  defp upload_error(editor, failed) do
    paths_of = Map.new(editor.uploads, &{&1.sha256, &1.paths})

    files =
      Enum.map_join(failed, "; ", fn entry ->
        paths = Map.get(paths_of, entry["sha256"], [to_string(entry["sha256"])])
        "#{Enum.join(paths, ", ")} (#{entry["reason"] || "upload failed"})"
      end)

    "The upload of #{files} to the object store failed, so no version was stored. Your draft " <>
      "is kept; check the connection, then Save again to upload only the artifacts still missing."
  end

  defp save_message(_socket, {:too_large, _}),
    do:
      "The draft is over #{format_size(max_body_bytes())}, the most a push may send (413), " <>
        "so nothing was sent. Make the files smaller, then Save again."

  defp save_message(_socket, {:invalid_body, errors}) do
    rules =
      Enum.map_join(errors, " ", fn {key, messages} -> "#{key}: #{Enum.join(messages, "; ")}." end)

    "The server refused the save (422), so no version was stored. #{rules} Fix it in the draft, " <>
      "then Save again."
  end

  defp save_message(_socket, {:change_locked, state}),
    do:
      "change_locked: the change is in #{Actions.state_label(state)}, which takes no saves, so " <>
        "no version was stored. Copy what you need from the draft; a build edits the change now."

  defp save_message(_socket, {:stored_change_archived, _id}),
    do:
      "change_archived: the change is done and archived, so it takes no saves and no version " <>
        "was stored. Copy what you need from the draft into a new change."

  defp save_message(_socket, {:archive_not_allowed, state}),
    do:
      "archive_not_allowed: the server took this save for an archive push, which the change " <>
        "in #{Actions.state_label(state)} does not allow, so nothing was stored. Your draft is " <>
        "kept; read the page again and Save, or copy the draft into a new change."

  defp save_message(_socket, :object_store_unconfigured),
    do:
      "No object store is configured on this server, so artifacts cannot be saved. Remove the " <>
        "artifacts from the draft, or ask an administrator to configure the store."

  defp save_message(_socket, :object_store_unavailable),
    do:
      "The object store did not answer (503), so no version was stored. This is a temporary " <>
        "failure; your draft is kept. Save again in a moment."

  defp save_message(_socket, {:artifact_size_mismatch, %{path: path}}),
    do:
      "#{path} was stored before with another size under the same SHA-256, so the server " <>
        "refused the save. Remove it and add the file again."

  defp save_message(_socket, {:artifact_quota_exceeded, cap}),
    do:
      "The project's artifact storage is full (507: at most #{format_size(cap)}), so no " <>
        "version was stored. Remove large artifacts from the draft, or delete changes that " <>
        "hold artifacts the project no longer needs, then Save again."

  defp save_message(_socket, {:uploads_missing, paths}),
    do:
      "#{Enum.join(paths, ", ")} #{if length(paths) == 1, do: "is", else: "are"} not in the " <>
        "object store yet, so no version was stored. Your draft is kept; Save again to upload " <>
        "#{if length(paths) == 1, do: "it", else: "them"}."

  defp save_message(_socket, other),
    do:
      "The server refused the save (#{refusal_name(other)}), so no version was stored. Your " <>
        "draft is kept; read the page again to see the change's current state, then Save again."

  defp refusal_name({reason, _detail}) when is_atom(reason), do: Atom.to_string(reason)
  defp refusal_name(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp refusal_name(_reason), do: "an unexpected answer"

  # What the latest version added, removed or changed since the draft's
  # base: its files with line diffs from the base, then its artifacts.
  defp conflict_entries(editor, latest) do
    files = if latest, do: latest.files, else: %{}
    artifacts = if latest, do: version_artifacts(latest), else: %{}

    file_entries = Files.compare(editor.base_files, files)

    artifact_entries =
      (Map.keys(editor.base_artifacts) ++ Map.keys(artifacts))
      |> Enum.uniq()
      |> Enum.sort()
      |> Enum.flat_map(fn path ->
        case {editor.base_artifacts[path], artifacts[path]} do
          {nil, %{}} -> [%{path: path, change: :added, diff: nil}]
          {%{}, nil} -> [%{path: path, change: :removed, diff: nil}]
          {%{sha256: same}, %{sha256: same}} -> []
          {_old, _new} -> [%{path: path, change: :changed, diff: nil}]
        end
      end)

    file_entries ++ artifact_entries
  end

  defp format_size(n) when n >= 1_048_576, do: "#{in_unit(n, 1_048_576)} MB"
  defp format_size(n) when n >= 1_024, do: "#{in_unit(n, 1_024)} KB"
  defp format_size(n), do: "#{n} bytes"

  defp in_unit(n, unit) when rem(n, unit) == 0, do: div(n, unit)
  defp in_unit(n, unit), do: Float.round(n / unit, 1)

  ## Components

  @doc """
  The detail page's root, which carries the `.ChangeEditor` hook: it keeps
  the browser's copy of an open draft, sends it back after a lost
  connection, asks before the page is left with unsaved edits, hashes an
  added artifact and uploads artifacts to the object store at save.
  """
  slot :inner_block, required: true

  def root(assigns) do
    ~H"""
    <div id="change-page" phx-hook=".ChangeEditor">
      {render_slot(@inner_block)}
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".ChangeEditor">
      // The draft lives in this page: the server holds it while connected,
      // and this hook keeps a copy that survives a lost connection.
      export default {
        mounted() {
          this.draft = null
          this.dirty = false
          this.files = new Map()
          this.handleEvent("editor:draft", draft => { this.draft = draft; this.setDirty(draft.dirty) })
          this.handleEvent("editor:dirty", ({dirty}) => this.setDirty(dirty))
          this.handleEvent("editor:selected", ({selected}) => {
            if (this.draft) this.draft.selected = selected
            for (const id of ["draft-text", "editor-preview"]) document.getElementById(id)?.scrollTo(0, 0)
          })
          this.handleEvent("editor:closed", () => { this.draft = null; this.setDirty(false) })
          this.handleEvent("editor:upload", payload => this.upload(payload))
          this.handleEvent("editor:focus", ({to}) => requestAnimationFrame(() => {
            for (const selector of to) {
              const el = document.querySelector(selector)
              if (el) {
                if (el.tabIndex < 0 && !el.hasAttribute("tabindex")) el.setAttribute("tabindex", "-1")
                // The text comes with its file row above and Save below in view.
                const row = el.id === "draft-text" && document.getElementById("editor-files-row")
                el.focus({preventScroll: !!row})
                if (row) row.scrollIntoView()
                return
              }
            }
          }))
          this.onInput = e => {
            const t = e.target
            if (t.id === "draft-text" && this.draft && !t.readOnly) {
              this.draft.files[t.dataset.path] = t.value
              this.setDirty(true)
            }
          }
          this.onChange = e => {
            const t = e.target
            if (t.id === "artifact-file" && t.files[0]) {
              const path = this.el.querySelector("#artifact-path")
              if (path) path.value = "artifacts/" + t.files[0].name
            }
          }
          this.onClick = e => {
            if (e.target.closest("#artifact-add")) { e.preventDefault(); this.addArtifact() }
          }
          this.onScroll = e => { if (e.target.id === "draft-text") this.followText(e.target) }
          this.el.addEventListener("scroll", this.onScroll, true)
          this.el.addEventListener("input", this.onInput)
          this.el.addEventListener("change", this.onChange)
          this.el.addEventListener("click", this.onClick)
          this.beforeUnload = e => { if (this.dirty) { e.preventDefault(); e.returnValue = "" } }
          window.addEventListener("beforeunload", this.beforeUnload)
          // A live link to another page does not unload this one.
          this.onLink = e => {
            const link = e.target.closest && e.target.closest("a[data-phx-link='redirect']")
            if (link && this.dirty && !window.confirm("Leave this page? Your unsaved draft will be lost.")) {
              e.preventDefault()
              e.stopImmediatePropagation()
            }
          }
          window.addEventListener("click", this.onLink, true)
          // Back and Forward are live navigation too: LiveView asks
          // phx:before-navigate first and stays on the page when it is
          // cancelled.
          this.onPop = e => {
            if (e.detail.pop && this.dirty && !window.confirm("Leave this page? Your unsaved draft will be lost.")) {
              e.preventDefault()
            }
          }
          window.addEventListener("phx:before-navigate", this.onPop)
        },
        // The preview of text being typed grows with it.
        updated() {
          if (document.activeElement?.id === "draft-text") this.followText(document.activeElement)
        },
        // Scrolls the preview to the same share of its height as the text.
        followText(text) {
          const preview = document.getElementById("editor-preview")
          const range = text.scrollHeight - text.clientHeight
          if (preview && range > 0) {
            preview.scrollTop = text.scrollTop / range * (preview.scrollHeight - preview.clientHeight)
          }
        },
        // A page with unsaved edits tells the server so when it joins
        // again (see app.js), so a change deleted meanwhile keeps the page.
        setDirty(dirty) {
          this.dirty = dirty
          window.goodflowsDraft = dirty && this.draft
            ? {change_uuid: this.draft.change_uuid, path: location.pathname}
            : null
        },
        reconnected() {
          if (this.draft) this.pushEvent("restore_draft", this.draft)
        },
        destroyed() {
          window.goodflowsDraft = null
          window.removeEventListener("beforeunload", this.beforeUnload)
          window.removeEventListener("click", this.onLink, true)
          window.removeEventListener("phx:before-navigate", this.onPop)
        },
        async addArtifact() {
          const input = this.el.querySelector("#artifact-file")
          const pathInput = this.el.querySelector("#artifact-path")
          const file = input && input.files[0]
          if (!file) return
          const path = (pathInput && pathInput.value.trim()) || "artifacts/" + file.name
          const max = Number(input.dataset.maxBytes)
          const base = {path, size: file.size, content_type: file.type}
          if (file.size > max || file.size === 0) {
            this.pushEvent("add_artifact", {...base, sha256: null})
            return
          }
          const digest = await crypto.subtle.digest("SHA-256", await file.arrayBuffer())
          const sha256 = Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, "0")).join("")
          this.files.set(sha256, file)
          const local_url = URL.createObjectURL(file)
          this.pushEvent("add_artifact", {...base, sha256, local_url})
          input.value = ""
          if (pathInput) pathInput.value = ""
        },
        async upload({push_id, uploads}) {
          const queue = [...uploads]
          const failed = []
          const worker = async () => {
            while (queue.length) {
              const upload = queue.shift()
              try { await this.put(upload) }
              catch (err) { failed.push({sha256: upload.sha256, reason: err.message}) }
            }
          }
          await Promise.all([worker(), worker(), worker()])
          this.pushEvent("uploads_finished", {push_id, failed})
        },
        put(upload) {
          return new Promise((resolve, reject) => {
            const file = this.files.get(upload.sha256)
            if (!file) return reject(new Error("the file is no longer in this page; remove the artifact and add it again"))
            const xhr = new XMLHttpRequest()
            xhr.open("PUT", upload.url)
            for (const [name, value] of Object.entries(upload.headers)) {
              if (name.toLowerCase() !== "content-length") xhr.setRequestHeader(name, value)
            }
            // An upload that sends nothing for a minute has stalled: it is
            // aborted and fails like any other upload.
            const stallMs = window.goodflowsUploadStallMs || 60000
            let stall
            const arm = () => { clearTimeout(stall); stall = setTimeout(() => xhr.abort(), stallMs) }
            const fail = message => { clearTimeout(stall); reject(new Error(message)) }
            let last = 0
            xhr.upload.onprogress = e => {
              arm()
              const now = Date.now()
              if (now - last > 250 || e.loaded === e.total) {
                last = now
                this.pushEvent("upload_progress", {sha256: upload.sha256, loaded: e.loaded})
              }
            }
            xhr.onload = () => {
              clearTimeout(stall)
              if (xhr.status >= 200 && xhr.status < 300) resolve()
              else if (xhr.status === 403) fail("the upload link expired or the store refused it (403)")
              else fail(`the object store answered ${xhr.status}`)
            }
            // A browser reports a CORS refusal as status 0, like a network error.
            xhr.onerror = () => fail(
              `the object store at ${new URL(upload.url).origin} could not be reached, or its CORS rule ` +
              `does not allow PUT from ${location.origin} with the signed headers; ask an administrator ` +
              "to check the bucket's CORS rule"
            )
            xhr.onabort = () => fail(`the upload stalled: no bytes reached the object store for ${stallMs / 1000} seconds`)
            arm()
            xhr.send(file)
          })
        }
      }
    </script>
    """
  end

  @doc "The open editor."
  attr :editor, :map, required: true
  attr :change, :any, required: true
  attr :change_id, :string, required: true
  attr :board_path, :string, required: true

  def editor(assigns) do
    editor = assigns.editor
    text = editor.files[editor.selected] || ""

    assigns =
      assign(assigns,
        text: text,
        dirty?: dirty?(editor),
        locked?: locked?(assigns.change),
        notices?:
          editor.banners != [] or editor.deleted or editor.notice != nil or
            locked?(assigns.change),
        artifacts: sorted_artifacts(editor),
        validation: current_validation(editor),
        images: image_fun(editor),
        max_bytes: Artifacts.max_bytes(),
        debounce_ms: @debounce_ms,
        frozen?: frozen?(editor)
      )

    ~H"""
    <.panel
      id="change-editor"
      class="change-editor"
      title={if @editor.base_version == 0, do: "Write the change", else: "Edit the files"}
      icon="hero-pencil-square"
      data-dirty={to_string(@dirty?)}
    >
      <:actions>
        <span class="font-normal normal-case tracking-normal text-muted">
          {if @editor.base_version == 0,
            do: "New change, nothing stored yet",
            else: "Draft of version #{@editor.base_version}"}
        </span>
      </:actions>
      <div class={["change-editor-notices", @notices? && "change-editor-notices-shown"]}>
        <div :if={@editor.deleted} id="editor-deleted">
          <.notice kind="warning">
            {@change_id} was deleted, so save will be refused. Your draft stays here, readable and copyable, until you leave the page.
            <.text_link navigate={@board_path}>Back to the board</.text_link>
          </.notice>
        </div>
        <div :if={@locked? and not @editor.deleted} id="editor-locked">
          <.notice kind="warning">
            The change moved to {Actions.state_label(@change.state)}, which takes no saves, so save will be refused. Your draft stays here; copy what you need.
          </.notice>
        </div>
        <div :if={@editor.notice} id="editor-notice">
          <.notice kind="info">{@editor.notice}</.notice>
        </div>
        <ul id="editor-banners" aria-live="polite">
          <li :for={banner <- Enum.reverse(@editor.banners)} id={"editor-banner-#{banner.id}"}>
            <.notice kind="info">{banner.text}</.notice>
          </li>
        </ul>
      </div>

      <.conflict :if={@editor.conflict} editor={@editor} />

      <div id="editor-files-row" class="change-editor-files">
        <ul id="editor-files" aria-label="Files in the draft">
          <li
            :for={path <- file_order(@editor.files)}
            class="change-editor-file"
            data-selected={path == @editor.selected}
          >
            <button
              type="button"
              class="change-editor-file-name"
              phx-click="select_file"
              phx-value-path={path}
              aria-current={path == @editor.selected && "true"}
              title={path}
            >
              {path}
            </button>
            <button
              :if={path not in ~w(change.md verification.md)}
              type="button"
              class="change-editor-remove"
              disabled={@frozen?}
              phx-click="remove_file"
              phx-value-file={path}
              data-remove={path}
              aria-label={"Remove #{path}"}
              title={"Remove #{path}"}
            >
              <.icon name="hero-x-mark-micro" class="size-4" />
            </button>
          </li>
        </ul>
        <.button
          :if={!@editor.files["qa-scenarios.md"]}
          id="add-scenarios"
          type="button"
          variant="outline"
          size="sm"
          icon="hero-plus-micro"
          class="ui-button-muted"
          phx-click={show_view("write") |> JS.push("add_scenarios")}
          disabled={@frozen?}
        >
          Add qa-scenarios.md
        </.button>
        <.popover id="spec-delta" align="start" class="w-[28rem]" restore_focus>
          <:trigger size="sm" icon="hero-plus-micro" class="ui-button-muted" disabled={@frozen?}>
            Add spec delta
          </:trigger>
          <:description>
            Adds <code>specs/&lt;capability&gt;/spec.md</code> to the draft.
          </:description>
          <.form for={@editor.spec_form} id="spec-delta-form" phx-submit="add_spec">
            <.field_row>
              <.input
                field={@editor.spec_form[:capability]}
                label="Capability"
                placeholder="auth"
                autocomplete="off"
                autofocus
              />
              <:actions>
                <.button id="spec-delta-add" disabled={@frozen?}>
                  Add spec delta
                </.button>
              </:actions>
            </.field_row>
          </.form>
        </.popover>
      </div>

      <div id="editor-workspace" class="change-editor-workspace" data-view="write">
        <div class="change-editor-toolbar">
          <label for="draft-text">
            {@editor.selected}<span :if={@editor.selected == "verification.md"}> (read-only: only a build writes it)</span>
          </label>
          <h3>Preview</h3>
          <div class="change-editor-switch" role="group" aria-label="Show the text or its preview">
            <button
              id="editor-view-write"
              type="button"
              aria-pressed="true"
              phx-click={show_view("write")}
            >
              Write
            </button>
            <button
              id="editor-view-preview"
              type="button"
              aria-pressed="false"
              phx-click={show_view("preview")}
            >
              Preview
            </button>
          </div>
        </div>
        <div class="change-editor-panes">
          <.form for={%{}} id="draft-form" phx-change="draft_change">
            <input type="hidden" name="path" value={@editor.selected} />
            <.input
              id="draft-text"
              type="textarea"
              name="text"
              value={@text}
              class="ui-input change-editor-text"
              data-path={@editor.selected}
              readonly={@editor.selected == "verification.md" or @frozen?}
              phx-debounce={@debounce_ms}
              spellcheck="false"
            />
          </.form>
          <div
            id="editor-preview"
            class="change-editor-preview"
            role="region"
            aria-label={"Preview of #{@editor.selected}"}
            tabindex="0"
          >
            <.preview text={@text} images={@images} />
          </div>
        </div>
      </div>

      <.draft_validation
        validation={@validation}
        validating?={@editor.validating != nil}
        files={@editor.files}
      />

      <section aria-labelledby="draft-artifacts-title" class="change-editor-section">
        <h3 id="draft-artifacts-title">Artifacts</h3>
        <div :if={not @editor.store?} id="artifacts-disabled">
          <.notice kind="info">
            No object store is configured on this server, so artifacts cannot be added. Ask an administrator to configure the object store (CACHE_S3_BUCKET).
          </.notice>
        </div>
        <p :if={@artifacts == [] and @editor.store?} class="max-w-[75ch] text-sm text-muted">
          No artifacts in the draft. Add a screenshot or another file, then copy its citation into the text.
        </p>
        <ul :if={@artifacts != []} id="draft-artifacts" class="list-table">
          <li :for={artifact <- @artifacts} class="change-editor-artifact">
            <div class="min-w-0 flex-1 space-y-1">
              <p class="flex flex-wrap items-baseline gap-x-3">
                <span class="break-all font-mono text-sm">{artifact.path}</span>
                <span class="text-xs text-muted">
                  {artifact.content_type}, {format_size(artifact.size)}
                </span>
              </p>
              <div class="flex items-center gap-1 text-muted">
                <code data-role="citation" class="min-w-0 break-all text-xs">{citation(artifact)}</code>
                <.copy_button
                  id={"copy-#{dom_id(artifact.path)}"}
                  value={citation(artifact)}
                  label={"Copy the citation of #{artifact.path}"}
                />
              </div>
              <div
                :if={progress = upload_progress(@editor, artifact)}
                data-role="progress"
                class="change-editor-progress"
              >
                <progress value={progress} max="100" aria-label={"Upload of #{artifact.path}"}></progress>
                <span class="shrink-0">Uploading {progress}%</span>
              </div>
            </div>
            <button
              type="button"
              class="change-editor-remove"
              phx-click="remove_artifact"
              phx-value-path={artifact.path}
              data-remove={artifact.path}
              aria-label={"Remove #{artifact.path}"}
              title={"Remove #{artifact.path}"}
              disabled={@frozen?}
            >
              <.icon name="hero-x-mark-micro" class="size-4" />
            </button>
          </li>
        </ul>
        <.field_row class="sm:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_auto]">
          <.input
            id="artifact-file"
            type="file"
            name={nil}
            value={nil}
            label={"File, at most #{format_size(@max_bytes)}"}
            data-max-bytes={@max_bytes}
            disabled={not @editor.store? or @frozen?}
          />
          <.input
            id="artifact-path"
            name={nil}
            value={nil}
            label="Path in the change"
            placeholder="artifacts/login.png"
            autocomplete="off"
            disabled={not @editor.store? or @frozen?}
          />
          <:actions>
            <.button
              id="artifact-add"
              type="button"
              variant="outline"
              disabled={not @editor.store? or @frozen?}
            >
              Add artifact
            </.button>
          </:actions>
        </.field_row>
        <div :if={@editor.artifact_error} id="artifact-error" role="alert">
          <.notice kind="warning">{@editor.artifact_error}</.notice>
        </div>
      </section>

      <div class="change-editor-foot">
        <div :if={@editor.save_error} id="save-error" role="alert">
          <.notice kind="warning">{@editor.save_error}</.notice>
        </div>
        <div class="change-editor-foot-row">
          <.draft_status
            validation={@validation}
            validating?={@editor.validating != nil}
            refused?={@locked? or @editor.deleted or @editor.archived}
          />
          <div class="change-editor-foot-actions">
            <p class="text-xs text-muted">
              <span :if={@dirty? and @editor.saving == nil} id="editor-unsaved">Unsaved edits</span>
              <span id="editor-saving" aria-live="polite">{saving_label(@editor.saving)}</span>
            </p>
            <.button
              id="editor-cancel"
              type="button"
              variant="ghost"
              phx-click="editor_cancel"
              disabled={@editor.saving != nil}
            >
              Cancel
            </.button>
            <.button
              :if={not @editor.archived}
              id="editor-save"
              type="button"
              variant="primary"
              icon="hero-check"
              phx-click="editor_save"
              disabled={@editor.saving != nil}
            >
              Save
            </.button>
          </div>
        </div>
      </div>

      <.editor_dialog
        :if={match?(%{version: _}, @editor.confirm)}
        id="save-confirm"
        title="Withdraw the approval?"
        on_cancel="save_confirm_cancel"
      >
        <p class="text-sm">
          {@change_id} is in Ready for agent with version {@editor.confirm.version} approved. Saving withdraws the approval of version {@editor.confirm.version} and moves the change back to Ready for human, where it must be approved again.
        </p>
        <.dialog_actions>
          <.button type="button" variant="ghost" phx-click="save_confirm_cancel">Cancel</.button>
          <.button id="save-confirm-ok" type="button" variant="primary" phx-click="save_confirm_ok">
            Save and withdraw the approval
          </.button>
        </.dialog_actions>
      </.editor_dialog>
      <.editor_dialog
        :if={@editor.confirm == :discard}
        id="discard-confirm"
        title="Discard the draft?"
        on_cancel="discard_cancel"
        size="sm"
      >
        <p class="text-sm">Your unsaved edits will be lost. They are not stored anywhere else.</p>
        <.dialog_actions>
          <.button type="button" variant="ghost" phx-click="discard_cancel">Keep editing</.button>
          <.button id="discard-confirm-ok" type="button" variant="danger" phx-click="discard_confirm">
            Discard draft
          </.button>
        </.dialog_actions>
      </.editor_dialog>
    </.panel>
    """
  end

  defp locked?(change), do: change != nil and change.state in @locked

  # On a narrow editor one pane shows at a time. The choice stays on the
  # client: attributes set by `JS` survive patches.
  defp show_view(view) do
    JS.set_attribute({"data-view", view}, to: "#editor-workspace")
    |> JS.set_attribute({"aria-pressed", to_string(view == "write")}, to: "#editor-view-write")
    |> JS.set_attribute({"aria-pressed", to_string(view == "preview")},
      to: "#editor-view-preview"
    )
  end

  defp saving_label(:pushing), do: "Saving…"
  defp saving_label(:uploading), do: "Uploading artifacts…"
  defp saving_label(:committing), do: "Storing the version…"
  defp saving_label(nil), do: ""

  defp upload_progress(%{saving: :uploading} = editor, artifact) do
    if Enum.any?(editor.uploads, &(&1.sha256 == artifact.sha256)) do
      loaded = Map.get(editor.progress, artifact.sha256, 0)
      div(loaded * 100, max(artifact.size, 1))
    end
  end

  defp upload_progress(_editor, _artifact), do: nil

  defp citation(artifact), do: "#{artifact.path}#sha256=#{artifact.sha256}"

  defp current_validation(%{validation: %{rev: rev} = validation, rev: rev}), do: validation
  defp current_validation(_editor), do: nil

  attr :editor, :map, required: true

  defp conflict(assigns) do
    ~H"""
    <section id="conflict" class="change-editor-conflict" aria-labelledby="conflict-title">
      <h3 id="conflict-title" tabindex="-1">
        {cond do
          !@editor.conflict.latest ->
            "The change has no version any more"

          @editor.base_version == 0 ->
            "Version #{@editor.conflict.latest.version} was saved after you started this draft, which builds on no stored version"

          true ->
            "Version #{@editor.conflict.latest.version} was saved after you opened version #{@editor.base_version}"
        end}
      </h3>
      <p>
        Nothing was saved and your draft is kept. {if @editor.base_version == 0,
          do: "Below is what that save stored, next to your draft of each file.",
          else: "Below is what that save changed since your version, next to your draft of each file."}
      </p>
      <p>
        Nothing merges on its own. Keep my draft keeps your files, and your next save replaces theirs. Discard my draft loads theirs and drops your edits.
      </p>
      <div class="flex flex-wrap gap-2">
        <.button
          :if={not @editor.deleted}
          id="conflict-keep"
          type="button"
          variant="outline"
          size="sm"
          phx-click="conflict_keep"
        >
          Keep my draft
        </.button>
        <.button
          id="conflict-discard"
          type="button"
          variant="danger"
          size="sm"
          phx-click="conflict_discard"
        >
          Discard my draft
        </.button>
      </div>
      <ul class="space-y-4">
        <li :for={entry <- @editor.conflict.entries} data-path={entry.path} class="space-y-2">
          <div class="flex flex-wrap items-center gap-2">
            <.status_badge kind={if entry.change == :added, do: "primary", else: "neutral"}>
              {entry.change |> Atom.to_string() |> String.capitalize()}
            </.status_badge>
            <span class="break-all font-mono text-sm">{entry.path}</span>
          </div>
          <div class="grid gap-2 lg:grid-cols-2">
            <div class="min-w-0">
              <p class="mb-1 text-xs text-muted">
                {if @editor.base_version == 0,
                  do: "Their file",
                  else: "Their changes since version #{@editor.base_version}"}
              </p>
              <%= case entry.diff do %>
                <% {:lines, rows} -> %>
                  <div
                    class="stored-change-diff"
                    tabindex="0"
                    role="region"
                    aria-label={"Their changes to #{entry.path}"}
                  >
                    <div
                      :for={row <- rows}
                      class={["stored-change-diff-line", "stored-change-diff-#{row.op}"]}
                    >
                      <%= if row.op == :skip do %>
                        <span class="stored-change-diff-text">{count_noun(row.count, "unchanged line")}</span>
                      <% else %>
                        <span class="stored-change-diff-number">{row.old}</span>
                        <span class="stored-change-diff-number">{row.new}</span>
                        <span class="stored-change-diff-mark" aria-hidden="true">{diff_mark(row.op)}</span>
                        <span class="stored-change-diff-text">{row.text}</span>
                      <% end %>
                    </div>
                  </div>
                <% {:skipped, _reason} -> %>
                  <.code_block class="stored-change-plain-text">
                    <:source>{their_text(@editor, entry.path)}</:source>
                  </.code_block>
                <% nil -> %>
                  <.code_block :if={their_text(@editor, entry.path)} class="stored-change-plain-text">
                    <:source>{their_text(@editor, entry.path)}</:source>
                  </.code_block>
                  <p :if={!their_text(@editor, entry.path)} class="text-sm text-muted">
                    {artifact_change(@editor, entry)}
                  </p>
              <% end %>
            </div>
            <div class="min-w-0">
              <p class="mb-1 text-xs text-muted">Your draft</p>
              <.code_block :if={@editor.files[entry.path]} class="stored-change-plain-text">
                <:source>{@editor.files[entry.path]}</:source>
              </.code_block>
              <p :if={!@editor.files[entry.path]} class="text-sm text-muted">
                {draft_side(@editor, entry.path)}
              </p>
            </div>
          </div>
        </li>
      </ul>
    </section>
    """
  end

  defp their_text(%{conflict: %{latest: %{files: files}}}, path), do: files[path]
  defp their_text(_editor, _path), do: nil

  defp artifact_change(editor, %{path: path, change: change}) do
    theirs =
      case editor.conflict.latest do
        %{} = latest -> version_artifacts(latest)[path]
        nil -> nil
      end

    case {change, theirs} do
      {:removed, _} -> "They removed this."
      {_change, %{} = artifact} -> "Theirs: #{citation(artifact)}"
      _other -> "Removed."
    end
  end

  defp draft_side(editor, path) do
    case editor.artifacts[path] do
      %{} = artifact -> "Yours: #{citation(artifact)}"
      nil -> "Not in your draft."
    end
  end

  defp diff_mark(:ins), do: "+"
  defp diff_mark(:del), do: "-"
  defp diff_mark(:eq), do: " "

  # The draft's validity beside Save, with a way down to what to fix.
  attr :validation, :map, default: nil
  attr :validating?, :boolean, default: false
  attr :refused?, :boolean, default: false

  defp draft_status(assigns) do
    assigns = assign(assigns, :problems, problems(assigns.validation))

    ~H"""
    <div id="draft-status" class="change-editor-status">
      <%= cond do %>
        <% @refused? -> %>
          <.status_badge kind="error">Save will be refused</.status_badge>
        <% @validation == nil -> %>
          <span class="text-muted">{if @validating?, do: "Checking…", else: "Not checked yet"}</span>
        <% @validation.kind == :unavailable -> %>
          <span class="text-muted">Validation unavailable</span>
        <% true -> %>
          <.validity_badge valid={@validation.kind == :result and @validation.result["valid"]} />
      <% end %>
      <button
        :if={@problems && !@refused?}
        id="show-problems"
        type="button"
        phx-click={JS.focus(to: "#draft-validation-title")}
      >
        {@problems}
      </button>
    </div>
    """
  end

  defp problems(%{kind: :refused, errors: errors}),
    do: count_noun(length(refusals(errors)), "error")

  defp problems(%{kind: :result, result: result}) do
    errors = result["errors_total"] || length(result["errors"] || [])
    warnings = result["warnings_total"] || length(result["warnings"] || [])

    case Enum.reject([{errors, "error"}, {warnings, "warning"}], &(elem(&1, 0) == 0)) do
      [] -> nil
      counts -> Enum.map_join(counts, ", ", fn {n, noun} -> count_noun(n, noun) end)
    end
  end

  defp problems(_validation), do: nil

  attr :validation, :map, default: nil
  attr :validating?, :boolean, default: false
  attr :files, :map, required: true

  defp draft_validation(assigns) do
    ~H"""
    <section
      id="draft-validation"
      aria-labelledby="draft-validation-title"
      aria-live="polite"
      class="change-editor-section"
    >
      <h3 id="draft-validation-title" tabindex="-1">Validation</h3>
      <%= case @validation do %>
        <% nil -> %>
          <p class="text-sm text-muted">
            {if @validating?,
              do: "Validating the draft…",
              else: "The draft is validated a second after you stop typing."}
          </p>
        <% %{kind: :unavailable} -> %>
          <p id="validation-unavailable" class="max-w-[75ch] text-sm text-muted">
            Validation is unavailable right now (503), so the draft was not checked. You can still save; the server validates every version it stores.
          </p>
        <% %{kind: :refused, errors: errors} -> %>
          <div id="draft-refusals">
            <.draft_findings
              title="Errors"
              items={
                for {key, message} <- refusals(errors), do: %{"path" => key, "message" => message}
              }
              files={@files}
              refuses?
            />
          </div>
        <% %{kind: :result, result: result} -> %>
          <p
            :if={(result["errors"] || []) == [] and (result["warnings"] || []) == []}
            class="text-sm text-muted"
          >
            Valid, with no errors or warnings.
          </p>
          <.draft_findings
            title="Errors"
            items={result["errors"] || []}
            total={result["errors_total"]}
            files={@files}
          />
          <.draft_findings
            title="Warnings"
            items={result["warnings"] || []}
            total={result["warnings_total"]}
            files={@files}
          />
      <% end %>
    </section>
    """
  end

  defp refusals(errors),
    do: for({key, messages} <- Enum.sort(errors), message <- messages, do: {key, message})

  attr :title, :string, required: true
  attr :items, :list, required: true
  attr :total, :any, default: nil
  attr :files, :map, required: true
  attr :refuses?, :boolean, default: false

  defp draft_findings(assigns) do
    ~H"""
    <div :if={@items != []} class="space-y-2">
      <p class="text-xs font-semibold">{@title}</p>
      <ul class="list-table">
        <li :for={item <- @items} class="change-editor-finding">
          <span data-role="path">
            <button
              :if={file = finding_file(item["path"], @files)}
              type="button"
              phx-click={
                show_view("write") |> JS.push("select_file", value: %{path: file, focus: true})
              }
              title={"Edit #{file}"}
            >
              {item["path"]}
            </button>
            <span :if={item["path"] && !finding_file(item["path"], @files)}>{item["path"]}</span>
            <span :if={!item["path"]} class="font-sans text-muted">No single file</span>
          </span>
          <span class="min-w-0 max-w-[75ch] space-y-1">
            <span data-role="message" class="block break-words">{item["message"]}</span>
            <span :if={@refuses?} class="block text-xs text-error">Will refuse the save</span>
          </span>
        </li>
      </ul>
      <p :if={is_integer(@total) and @total > length(@items)} class="text-xs text-muted">
        Showing the first {length(@items)} of {@total}.
      </p>
    </div>
    """
  end

  # The draft's file a finding is about: its path, or a refused field's key
  # such as `files.change.md.id`.
  defp finding_file(nil, _files), do: nil

  defp finding_file(path, files) do
    Enum.find(Map.keys(files), fn file ->
      path in [file, "files.#{file}"] or String.starts_with?(path, "files.#{file}.")
    end)
  end

  attr :text, :string, required: true
  attr :images, :any, required: true

  defp preview(assigns) do
    if Files.too_large?(assigns.text) do
      ~H"""
      <p data-role="too-large" class="text-sm text-muted">
        This file is over {format_size(Files.max_render_bytes())}, so the preview shows it as plain text instead of rendered Markdown.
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
      <p :if={String.trim(@text) == ""} class="text-sm text-muted">Nothing to preview yet.</p>
      <div class="scenario-markdown">
        {ScenarioMarkdown.to_html(@body, only_scheme_links: true, images: @images)}
      </div>
      """
    end
  end

  # A Markdown image whose URL is exactly the citation of an artifact of
  # the draft shows that artifact: inline for an image type, otherwise as
  # a download link. Any other image follows the detail page's rule.
  defp image_fun(editor) do
    fn url, alt ->
      with [_all, path, sha] <- Regex.run(@citation, to_string(url)),
           %{sha256: ^sha} = artifact <- editor.artifacts[path] do
        artifact_html(artifact, editor.urls[sha] || artifact.local_url, alt)
      else
        _other -> nil
      end
    end
  end

  # sobelow_skip ["XSS.Raw"]
  defp artifact_html(artifact, src, alt) do
    sha = artifact.sha256
    label = if alt in [nil, ""], do: artifact.path, else: alt

    html =
      if artifact.content_type in @inline_types do
        src_attr = if src, do: ~s( src="#{esc(src)}"), else: ""
        ~s(<img#{src_attr} alt="#{esc(label)}" data-draft-artifact="#{sha}" loading="lazy">)
      else
        href = if src, do: ~s( href="#{esc(src)}"), else: ""

        # A new tab, so a link that fails never replaces the editor.
        ~s(<a#{href} download data-draft-artifact="#{sha}" target="_blank" rel="noopener">) <>
          esc("#{label} (#{artifact.content_type}, download)") <> "</a>"
      end

    Phoenix.HTML.raw(html)
  end

  defp esc(text), do: text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

  defp file_order(files), do: files |> Map.keys() |> Enum.sort_by(&{&1 != "change.md", &1})

  defp dom_id(path), do: Base.url_encode64(path, padding: false)
end
