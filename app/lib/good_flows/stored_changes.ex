defmodule GoodFlows.StoredChanges do
  @moduledoc """
  Goodflows changes stored per project (the `stored-changes` capability).
  The server owns each change's `state`, from `backlog` to `done`, its
  `title` and the `approved_version` an approving move set; pushes store
  every version of the change's files until the change is deleted.

  `create/3` starts a change in `backlog` with no version. `push/5` stores
  the change's next version when the push names the latest version as its
  `base_version`, or answers `:duplicate` when the paths, every file's
  bytes, the artifacts and the `archive` flag equal the latest version's.
  A push is decided in this order: the id exists, the body
  (`GoodFlows.StoredChanges.Push`), a duplicate, a change with an archived
  version (`change_archived`), the lock of `in_progress`, `in_review`,
  `done` and `abandoned` (`change_locked`) or, for an archive push, a
  state other than `in_progress` or `in_review` (`archive_not_allowed`),
  a stale base (`version_conflict`), and an archive push's type, which
  must be the approved version's, and `qa-scenarios.md`, which must only
  add scenarios to the approved version's
  (`GoodFlows.ScenarioSets.OnlyAdds`). A push to a change in
  `ready_for_agent` moves it to `ready_for_human` and clears the approval.

  `move/5` moves a change among the states before `in_progress`; moving it
  into `ready_for_agent` approves the latest version under the project's
  `scenarios.approver` and, for its orchestrator,
  `orchestrator.approve_changes`. Every move other than a retry is recorded
  (`list_transitions/3`) with a `change_state_changed` project event;
  creations, pushes and deletes record `change_created`, `change_pushed`
  and `change_deleted`.

  `update/4` edits a change's work fields (title, description, assignee, priority,
  tags and its place in the project's one board order) in any state,
  without a version, a move or a change to the approval. Pushes, moves
  and field edits that change a field set `updated_at`, which orders
  `list/3` by default. Creates and placements of one project take its
  rank lock, so no two changes share a place; a removed member's changes
  are unassigned by `unassign_member/1`.

  Creates, pushes, commits, moves and deletes of an id take the change
  request lock of that (project, change id)
  (`GoodFlows.ChangeRequests.lock_change_id/2`), so they take effect one
  at a time with change request opens. A delete is refused while any
  change request of the project links the id, and ends the change's
  pending pushes.

  Artifacts (the `change-artifacts` capability): a push may declare
  `artifacts`, each stored once per project and SHA-256 as an
  `GoodFlows.StoredChanges.Object` in the object store. A push whose
  digests are all stored answers as above; otherwise it is kept as a
  `GoodFlows.StoredChanges.PendingPush` with one presigned upload per
  missing digest, and `commit/3` stores its version once every object is
  in the store with its size and SHA-256, deciding the push's checks and
  the version number again at that moment; a commit refused with a `409`
  ends the pending push. Pushes, commits
  and `GoodFlows.StoredChanges.Sweep` of one project's objects take the
  project's object lock (`lock_objects/1`), so the sweep never deletes an
  object a version or an unexpired pending push uses and the storage cap
  (`:stored_change_artifact_quota_bytes`) is checked against committed
  rows. Presigned URLs are credentials and are never logged.
  """
  import Ecto.Query

  alias GoodFlows.Accounts.{AccountUser, ApiKey}
  alias GoodFlows.Caches
  alias GoodFlows.Caches.ObjectStore
  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.ChangeTags
  alias GoodFlows.ChangeTags.Tag
  alias GoodFlows.DocumentErrors
  alias GoodFlows.JsonDocument
  alias GoodFlows.KeysetCursor
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.ReviewPolicies
  alias GoodFlows.ReviewPolicies.Orchestrator
  alias GoodFlows.ScenarioSets.OnlyAdds

  alias GoodFlows.StoredChanges.{
    Change,
    Object,
    PendingPush,
    Push,
    Transition,
    Validation,
    Version
  }

  alias GoodFlows.StoredChanges.VersionArtifact
  alias GoodFlows.TestReports.Shape
  alias GoodFlows.WorkflowRuns.Validator, as: RunValidator

  @default_page_size 50
  @max_page_size 200
  @sorts ~w(updated rank priority)
  @default_artifact_quota_bytes 53_687_091_200
  @store_timeout_ms 30_000
  @store_concurrency 16
  @max_title_chars 200
  @max_description_chars 4_000
  @max_note_chars 4_000
  @push_check_runs 3
  @control ~r/[\x{0000}-\x{001F}\x{007F}-\x{009F}]/u
  @max_change_tags 20
  # Board ranks: new places are `@rank_gap` apart; a placement takes the
  # middle of the gap between its neighbours, and a run of ranks around
  # the spot is renumbered when no gap is left. Ranks stay within
  # `@rank_bound`; `@min_rank` and `@max_rank` stand for no change below
  # or above a renumbered run.
  @rank_gap 4_294_967_296
  @rank_bound 4_611_686_018_427_387_904
  @min_rank -9_223_372_036_854_775_808
  @max_rank 9_223_372_036_854_775_807
  # A renumbering widens its run, from `@renumber_run` changes on each side
  # of the spot, until the run's ranks can be `@renumber_spacing` apart.
  @renumber_run 16
  @renumber_spacing 1_048_576

  # The moves a person makes, other than staying put. `ready_for_agent` to
  # `in_progress` is the start move.
  @moves %{
    "backlog" => ~w(ready_for_human ready_for_agent abandoned),
    "ready_for_human" => ~w(backlog ready_for_agent abandoned),
    "ready_for_agent" => ~w(backlog ready_for_human in_progress abandoned),
    "in_progress" => ~w(abandoned),
    "in_review" => ~w(abandoned),
    "abandoned" => ~w(backlog)
  }
  @locked ~w(in_progress in_review done abandoned)
  @building ~w(in_progress in_review)
  @approved ~w(ready_for_agent in_progress in_review)

  @typedoc "A change request linking a stored change."
  @type link :: %{number: pos_integer(), state: String.t()}

  @typedoc "A presigned upload of one missing artifact digest."
  @type upload :: %{
          sha256: String.t(),
          paths: [String.t()],
          url: String.t(),
          headers: ObjectStore.upload_headers()
        }

  @typedoc "A pending push: its id, expiry and the uploads still missing."
  @type pending :: %{push_id: Ecto.UUID.t(), expires_at: DateTime.t(), uploads: [upload()]}

  @typedoc "Errors of a push or commit with artifacts."
  @type artifact_error ::
          :object_store_unconfigured
          | :object_store_unavailable
          | {:artifact_size_mismatch,
             %{sha256: String.t(), size: pos_integer(), path: String.t()}}
          | {:artifact_quota_exceeded, pos_integer()}
          | {:uploads_missing, [String.t()]}

  @typedoc "The `409`s a push or commit is refused with, storing nothing."
  @type push_conflict ::
          {:stored_change_archived, String.t()}
          | {:change_locked, String.t()}
          | {:archive_not_allowed, String.t()}
          | {:version_conflict, Version.t() | nil}

  @doc "Every change state, in board order."
  @spec states() :: [String.t()]
  def states, do: Change.states()

  @doc """
  Creates the change `id` with `title` in `backlog`, with no version, from
  a body of `id` (the change id rule), `title` (1 to
  #{@max_title_chars} characters after trimming, no control characters,
  stored trimmed), an optional `description` (at most
  #{@max_description_chars} characters after trimming, no U+0000, stored
  trimmed with CRLF line breaks as LF; nil or blank stores nil), an
  optional `type` (one of `GoodFlows.StoredChanges.Change.types/0`, default
  `feature`) and no other key. Records the creation as a move from nil to `backlog`
  and a `change_created` event. Errors: `{:invalid_body, errors}`,
  `{:change_exists, change}` for an id the project has, and `:not_found`
  (the project was deleted).
  """
  @spec create(Project.t(), ApiKey.t() | Review.actor(), term()) ::
          {:ok, Change.t()}
          | {:error,
             :not_found | {:invalid_body, DocumentErrors.errors()} | {:change_exists, Change.t()}}
  def create(%Project{} = project, by, body) do
    with {:ok, params} <- create_params(body) do
      Repo.transaction(fn -> create_locked(project, Review.actor(by), params) end)
    end
  end

  defp create_locked(project, actor, %{id: id, title: title} = params) do
    ChangeRequests.lock_change_id(project.id, id)
    lock_project(project)

    if existing = Repo.get_by(Change, project_id: project.id, change_id: id),
      do: Repo.rollback({:change_exists, existing})

    lock_ranks(project.id)
    now = DateTime.utc_now()

    change =
      Repo.insert!(%Change{
        project_id: project.id,
        change_id: id,
        title: title,
        description: params.description,
        type: params.type,
        state: "backlog",
        rank: last_rank(project.id),
        listed_at: now,
        updated_at: now,
        inserted_at: now
      })

    record_move(change, actor, nil, "person", nil, nil)

    ProjectEvents.record(
      project.id,
      nil,
      "change_created",
      %{"change_id" => id, "title" => title},
      actor
    )

    change
  end

  defp create_params(body) do
    spec =
      {:object,
       %{
         "id" => {:fun, &id_shape/2, :change_id},
         "title" => {:fun, &title_shape/2, :title},
         "description" => {:optional, {:nullable, {:fun, &description_shape/2, :description}}},
         "type" => {:omit, {:fun, &type_shape/2, :type}}
       }}

    case Shape.check(body, spec, []) do
      [] ->
        {:ok,
         %{
           id: body["id"],
           title: String.trim(body["title"]),
           description: normalize_description(body["description"]),
           type: Map.get(body, "type", "feature")
         }}

      errors ->
        {:error, {:invalid_body, DocumentErrors.render(errors)}}
    end
  end

  defp id_shape(id, path) do
    if Push.change_id?(id),
      do: [],
      else: [{path, "must be 1 to 64 bytes matching [a-z0-9][a-z0-9-]*"}]
  end

  defp type_shape(type, path) do
    if type in Change.types(),
      do: [],
      else: [{path, "must be #{Enum.join(Change.types(), ", ")}; leave it out for a feature"}]
  end

  defp title_shape(title, path) when is_binary(title) do
    trimmed = String.trim(title)

    cond do
      trimmed == "" ->
        [{path, "can't be blank; give the change a title"}]

      String.length(trimmed) > @max_title_chars ->
        [{path, "must be at most #{@max_title_chars} characters; shorten the title"}]

      Regex.match?(@control, trimmed) ->
        [{path, "must not contain control characters such as tabs or line breaks"}]

      true ->
        []
    end
  end

  defp title_shape(_title, path), do: [{path, "must be a string"}]

  defp description_shape(description, path) when is_binary(description) do
    cond do
      String.length(normalize_description(description) || "") > @max_description_chars ->
        [{path, "must be at most #{@max_description_chars} characters; shorten the description"}]

      String.contains?(description, <<0>>) ->
        [{path, "must not contain U+0000"}]

      true ->
        []
    end
  end

  defp description_shape(_description, path), do: [{path, "must be a string or null"}]

  defp normalize_description(nil), do: nil

  defp normalize_description(description) do
    case description |> String.replace("\r\n", "\n") |> String.trim() do
      "" -> nil
      text -> text
    end
  end

  @doc """
  Stores a push to the change `change_id` from a normalized body. Returns
  `{:ok, :created, version, replaced}` with `replaced` the previous latest
  version number (nil for a change with none), `{:ok, :duplicate, latest,
  latest_number}`, or an error: `:not_found` for an id never created,
  `{:invalid_body, errors}`, or a `t:push_conflict/0`. The returned
  version's `stored_change` is the change after the push.

  A push declaring an artifact digest the project does not store returns
  `{:ok, :pending, pending}` instead (commit it with `commit/3`), or one
  of the `t:artifact_error/0` errors. Option `:body_sha256`, the SHA-256
  of the raw body, identifies the same push sent again (default: the
  canonical JSON digest of `body`).

  `by` is the pushing `sk_` key, or for a dashboard save the signed-in
  member's `GoodFlows.Review.dashboard_actor/1`, which stores the version
  with that membership and no key and records `change_pushed` with
  channel `dashboard`. A pending push belongs to its key, or to the
  membership of a dashboard save: only the same owner's push of the same
  body reuses it, and only that owner commits it (`commit/3`). A
  dashboard push or commit whose membership is gone is `:not_found`.
  """
  @spec push(Project.t(), ApiKey.t() | Review.actor(), String.t(), term(), keyword()) ::
          {:ok, :created | :duplicate, Version.t(), pos_integer() | nil}
          | {:ok, :pending, pending()}
          | {:error,
             :not_found
             | {:invalid_body, DocumentErrors.errors()}
             | push_conflict()
             | artifact_error()}
  def push(%Project{} = project, by, change_id, body, opts \\ []) do
    pusher = pusher(by)

    with {:ok, change} <- fetch(project, change_id),
         {:ok, push} <- Push.validate(body, change_id) do
      if push.artifacts == [] do
        with_push_check(project, change, push, &push_files(project, pusher, push, &1))
      else
        body_sha256 = opts[:body_sha256] || JsonDocument.digest(body)

        with_push_check(
          project,
          change,
          push,
          &push_with_artifacts(project, pusher, push, body, body_sha256, &1),
          artifacts_stored?(project.id, push)
        )
      end
    end
  end

  # The actor of a push or commit: an `sk_` key (its own membership), or a
  # signed-in member saving in the dashboard with no key.
  defp pusher(%ApiKey{} = api_key), do: Review.cli_actor(api_key)
  defp pusher(%{api_key: %ApiKey{}, account_user: %AccountUser{}} = actor), do: actor

  defp pusher(%{api_key: nil, channel: "dashboard", account_user: %AccountUser{}} = actor),
    do: actor

  # A dashboard push or commit holds its membership `FOR KEY SHARE` until
  # the transaction ends, so the member is checked again under the locks
  # and cannot be removed before the version names them; a key's push was
  # checked when its key authenticated.
  defp lock_pusher(%{api_key: %ApiKey{}}), do: :ok

  defp lock_pusher(%{api_key: nil, account_user: %AccountUser{id: id}}) do
    query = from au in AccountUser, where: au.id == ^id, lock: "FOR KEY SHARE", select: au.id
    if Repo.one(query) == nil, do: Repo.rollback(:not_found), else: :ok
  end

  # The pending pushes `pusher` owns: its key's, or a dashboard save's
  # membership's.
  defp owned_by(query, %{api_key: %ApiKey{id: id}}),
    do: where(query, [p], p.api_key_id == ^id)

  defp owned_by(query, %{api_key: nil, account_user: %AccountUser{id: id}}),
    do: where(query, [p], p.account_user_id == ^id and is_nil(p.api_key_id))

  defp owner(%{api_key: %ApiKey{id: id}}), do: %{api_key_id: id, account_user_id: nil}

  defp owner(%{api_key: nil, account_user: %AccountUser{id: id}}),
    do: %{api_key_id: nil, account_user_id: id}

  # Validates the push only when the change, read now without its locks,
  # would store it (and, with `stores?` false, never: a push that opens
  # as pending is validated at commit), so a duplicate, a refused or a
  # pending push takes no validation slot. `run` gets the check, or
  # `:skipped`. When the change has changed under the locks so that a
  # skipped push would store, or an archive push checked against an
  # approval snapshot the change no longer has, `run` answers `{:error,
  # :push_unchecked}`: the change is read again and the push validated
  # and run again, up to @push_check_runs runs in all, then answered as
  # a validation that could not finish.
  defp with_push_check(project, change, push, run, stores? \\ true) do
    checked =
      if stores? and peek_push(change, push) == :store,
        do: check_push(project, change, push),
        else: :skipped

    rerun_unchecked(project, push, run, run.(checked), @push_check_runs - 1)
  end

  defp rerun_unchecked(_project, _push, _run, {:error, :push_unchecked}, 0),
    do: {:error, :validation_unfinished}

  defp rerun_unchecked(project, push, run, {:error, :push_unchecked}, runs_left) do
    with {:ok, change} <- fetch(project, push.change_id) do
      result = run.(check_push(project, change, push))
      rerun_unchecked(project, push, run, result, runs_left - 1)
    end
  end

  defp rerun_unchecked(_project, _push, _run, result, _runs_left), do: result

  # Whether every artifact the push declares is a verified object a stored
  # version or an unexpired pending push uses, as `push_artifacts_locked/7`
  # requires to store the push instead of opening it as pending.
  defp artifacts_stored?(project_id, push) do
    shas = push.artifacts |> Enum.map(& &1.sha256) |> Enum.uniq()
    objects = objects(project_id, shas)
    Enum.all?(shas, &match?({%Object{verified: true}, true}, objects[&1]))
  end

  defp peek_push(change, push) do
    latest =
      change.latest_version &&
        Repo.get_by(Version, stored_change_id: change.id, version: change.latest_version)

    decide_push(change, latest, push)
  end

  # Validates a push outside every lock, against the snapshot current now.
  # An archive push that fails it is checked again against the snapshot
  # the change's approving move validated against. Returns `{:valid |
  # :invalid | :unfinished, result}`, or for that second check `{status,
  # result, approval_snapshot_id}` with the id it read, which the archive
  # gate compares with the change's under the locks.
  defp check_push(project, change, push) do
    subject = %{
      change_id: push.change_id,
      files: push.files,
      artifact_paths: Enum.map(push.artifacts, & &1.path),
      depends_on: push.depends_on
    }

    case Validation.run(project, subject) do
      {:unfinished, snapshot} ->
        {:unfinished, Validation.unfinished(snapshot)}

      {:ok, %{"valid" => true} = result, _snapshot} ->
        {:valid, result}

      {:ok, result, snapshot} ->
        if push.archive do
          {status, result} = check_approval_snapshot(project, change, subject, snapshot, result)
          {status, result, change.approval_snapshot_id}
        else
          {:invalid, result}
        end
    end
  end

  defp check_approval_snapshot(project, change, subject, snapshot, result) do
    approval =
      change.approval_snapshot_id &&
        Repo.get(GoodFlows.SpecsSnapshots.Snapshot, change.approval_snapshot_id)

    if approval == nil or (snapshot != nil and approval.id == snapshot.id) do
      {:invalid, result}
    else
      case Validation.run(project, subject, snapshot: approval) do
        {:ok, %{"valid" => true} = approved, _snapshot} -> {:valid, approved}
        {:ok, _invalid, _snapshot} -> {:invalid, result}
        {:unfinished, _snapshot} -> {:unfinished, result}
      end
    end
  end

  # The archive gate, after every other check of the push, with `change`
  # read under the locks: the result an archive push stores, or why it is
  # refused. A check made against an approval snapshot the change no
  # longer has is `:push_unchecked`, so the push is checked again.
  defp gate_archive(_push, _change, :skipped), do: {:error, :push_unchecked}

  defp gate_archive(push, %Change{approval_snapshot_id: id} = change, {status, result, id}),
    do: gate_archive(push, change, {status, result})

  defp gate_archive(_push, _change, {_status, _result, _stale_id}),
    do: {:error, :push_unchecked}

  defp gate_archive(%{archive: false}, _change, {_status, result}), do: {:ok, result}
  defp gate_archive(_push, _change, {:valid, result}), do: {:ok, result}
  defp gate_archive(_push, _change, {:invalid, result}), do: {:error, {:change_invalid, result}}

  defp gate_archive(_push, _change, {:unfinished, _result}),
    do: {:error, :validation_unfinished}

  defp push_files(project, pusher, push, checked) do
    Repo.transaction(fn ->
      ChangeRequests.lock_change_id(project.id, push.change_id)
      lock_project(project)
      lock_pusher(pusher)
      {change, latest} = locked_change(project, push.change_id)

      with :store <- decide_push(change, latest, push),
           {:ok, result} <- gate_archive(push, change, checked) do
        store(change, latest, pusher, push, result)
      else
        :duplicate -> {:duplicate, preload(latest), latest.version}
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
    |> case do
      {:ok, {status, version, replaced}} -> {:ok, status, version, replaced}
      {:error, reason} -> {:error, reason}
    end
  end

  defp lock_project(project) do
    query = from p in Project, where: p.id == ^project.id, lock: "FOR KEY SHARE", select: p.id
    if Repo.one(query) == nil, do: Repo.rollback(:not_found)
  end

  # The change `change_id`, locked `FOR UPDATE` after the id's lock (the
  # order change request transactions take too, see
  # `GoodFlows.StoredChanges.Follow`), and its latest version (nil when it
  # has none), with `stored_change` set; rolls back `:not_found` when the
  # change is gone.
  defp locked_change(project, change_id) do
    query =
      from c in Change,
        where: c.project_id == ^project.id and c.change_id == ^change_id,
        lock: "FOR UPDATE"

    case Repo.one(query) do
      nil ->
        Repo.rollback(:not_found)

      %Change{latest_version: nil} = change ->
        {change, nil}

      change ->
        latest =
          Repo.get_by!(Version, stored_change_id: change.id, version: change.latest_version)

        {change, %{latest | stored_change: change}}
    end
  end

  # What a push does to the change, in the order the stored-changes spec
  # sets: `:duplicate`, `:store` or `{:error, reason}`. The change's
  # archived version is its latest version when an archive push stored it;
  # it freezes the change only once the change is `done`.
  defp decide_push(change, latest, push) do
    cond do
      duplicate?(latest, push) ->
        :duplicate

      change.state == "done" and archived?(latest) ->
        {:error, {:stored_change_archived, change.change_id}}

      true ->
        check_lock(change, push) || check_base(change, latest, push) || :store
    end
  end

  defp archived?(latest), do: latest != nil and latest.archived

  defp duplicate?(nil, _push), do: false

  defp duplicate?(latest, push),
    do: latest.digest == push.digest and latest.archived == push.archive

  # `decide_push/3` has already refused a `done` change whose latest
  # version is archived, so an archive push to a `done` change stores.
  defp check_lock(%Change{state: "done"}, %{archive: true}), do: nil

  defp check_lock(change, %{archive: true}) do
    if change.state not in @building, do: {:error, {:archive_not_allowed, change.state}}
  end

  defp check_lock(change, _push) do
    if change.state in @locked, do: {:error, {:change_locked, change.state}}
  end

  defp check_base(change, latest, push) do
    cond do
      push.base_version != (change.latest_version || 0) ->
        {:error, {:version_conflict, latest && preload(latest)}}

      push.archive ->
        approved = approved_version(change)
        errors = Map.merge(type_errors(approved, push), scenarios_errors(approved, push))
        if errors != %{}, do: {:error, {:invalid_body, errors}}

      true ->
        nil
    end
  end

  defp approved_version(%Change{approved_version: nil}), do: nil

  defp approved_version(change),
    do: Repo.get_by!(Version, stored_change_id: change.id, version: change.approved_version)

  # An archive push keeps the type the approval was given for.
  defp type_errors(nil, _push), do: %{}

  defp type_errors(approved, push) do
    type = Change.type(approved)

    if push.type == type,
      do: %{},
      else: %{
        "files.change.md" => [
          "is a #{push.type}, but approved version #{approved.version} is a #{type}; " <>
            "#{keep_type(type)} and push again. A change takes another type only " <>
            "through a new approval"
        ]
      }
  end

  defp keep_type("feature"), do: "delete the type line or set `type: feature`"
  defp keep_type(type), do: "set `type: #{type}`"

  defp scenarios_errors(approved, push) do
    case only_adds(approved, push.files["qa-scenarios.md"]) do
      :ok ->
        %{}

      {:error, :approved_without_scenarios} ->
        %{
          "files.qa-scenarios.md" => [
            "must not be given; approved version #{approved.version} is a chore, and a chore " <>
              "has no scenarios; remove the file and push again"
          ]
        }

      {:error, reason} ->
        %{
          "files.qa-scenarios.md" => [
            "must only add scenarios to the approved version's qa-scenarios.md: " <>
              only_adds_refusal(reason)
          ]
        }
    end
  end

  # An archive push's `qa-scenarios.md` is measured against the
  # `approved_version`'s, never an earlier archived version's, with the
  # same check as the change approval credit, whatever the project's
  # `scenarios.approver`. An approved chore has none, so its archive takes
  # none. Another type approved without one, before states existed, has
  # nothing to measure against.
  defp only_adds(nil, _text), do: {:error, :no_approved_version}

  defp only_adds(%Version{files: files} = approved, text) do
    case {Map.has_key?(files, "qa-scenarios.md"), text} do
      {false, nil} ->
        :ok

      {false, _text} ->
        if Change.type(approved) == "chore",
          do: {:error, :approved_without_scenarios},
          else: {:error, :reference_not_an_intent_set}

      {true, nil} ->
        {:error, :missing}

      {true, text} ->
        with {:ok, _added} <- OnlyAdds.check(text, files), do: :ok
    end
  end

  # The way to a version that can be approved again from the states an
  # archive push is refused in: in_progress and in_review only move to
  # abandoned, once no change request is draft or open, and done never moves.
  @reapprove "close the change's draft and open change requests, abandon the change " <>
               "and restore it, push a version with a valid qa-scenarios.md, approve it by " <>
               "moving the change to Ready for agent, start it and archive again; " <>
               "a change in Done cannot be moved, so carry the work in a new change"

  # Names the input or state at fault, the condition, at most a scenario
  # id, and what to do next; never other text of the files.
  defp only_adds_refusal(:no_approved_version),
    do: "the change has no approved version to measure it against; " <> @reapprove

  defp only_adds_refusal(:missing),
    do:
      "the archive push carries no qa-scenarios.md; " <>
        "send the approved version's qa-scenarios.md, with any added scenarios"

  defp only_adds_refusal(:not_an_intent_set),
    do:
      "the pushed qa-scenarios.md is not a qa-scenarios/2 intent set whose front matter parses; " <>
        "fix its front matter and push again"

  defp only_adds_refusal(:reference_not_an_intent_set),
    do:
      "the approved version's qa-scenarios.md is not an intent set whose front matter parses, " <>
        "so nothing can be measured against it; " <> @reapprove

  defp only_adds_refusal(:front_matter_changed),
    do:
      "a front matter value other than scenarios changed; " <>
        "restore the approved version's values"

  defp only_adds_refusal({:approved_scenario_changed, id}),
    do:
      "the front matter entry of approved scenario #{id} changed; " <>
        "restore its id, name, priority and covers as approved"

  defp only_adds_refusal({:approved_scenario_missing, id}),
    do:
      "approved scenario #{id} is missing; " <>
        "restore its front matter entry and its section as approved"

  defp only_adds_refusal(:approved_scenarios_reordered),
    do:
      "the approved scenarios' front matter entries are in another order; " <>
        "put them back in the approved order"

  defp only_adds_refusal({:added_scenario_uncovered, id}),
    do:
      "added scenario #{id} does not cover requirements of the approved version's deltas; " <>
        "give it covers that name each requirement by its capability and exact name " <>
        "under ADDED or MODIFIED, or remove the scenario"

  defp only_adds_refusal(:reference_unsplittable),
    do:
      "the approved version's qa-scenarios.md does not give each scenario exactly one section, " <>
        "so only its exact bytes are accepted; push that file unchanged"

  defp only_adds_refusal({:sections_unsplittable, id}),
    do:
      "scenario #{id} does not have exactly one section in the pushed qa-scenarios.md; " <>
        "give it exactly one heading `#{id}. <name>` at level 3 or 4 under ## Scenarios"

  defp only_adds_refusal({:added_scenario_nested, id}),
    do:
      "added scenario #{id} is nested inside another scenario's section; " <>
        "move it to a section of its own under ## Scenarios"

  defp only_adds_refusal(:approved_sections_moved),
    do:
      "the approved scenarios' top-level sections no longer match the approved file: " <>
        "one moved, changed heading level or sits inside another scenario's section; " <>
        "restore each approved section's heading, level and position as approved"

  defp only_adds_refusal({:approved_section_changed, id}),
    do:
      "the section of approved scenario #{id} changed; " <>
        "restore its section as approved"

  defp only_adds_refusal(:text_changed),
    do:
      "text outside the added scenarios changed; " <>
        "restore the approved version's text outside the scenario sections"

  # Stores the push as the change's next version. A push to a change in
  # `ready_for_agent` (never an archive push, which `decide_push/3` only
  # lets through in `in_progress`, `in_review` or `done`) moves it to
  # `ready_for_human` and clears the approval.
  defp store(change, latest, actor, push, result, objects \\ %{}) do
    now = DateTime.utc_now()
    number = (change.latest_version || 0) + 1
    sent_back? = change.state == "ready_for_agent"

    listed = %{
      latest_version: number,
      type: push.type,
      size: push.size,
      door: push.door,
      capabilities: push.capabilities,
      depends_on: push.depends_on,
      last_pushed_at: now,
      listed_at: now,
      valid: result["valid"],
      updated_at: now
    }

    listed =
      if sent_back?,
        do:
          Map.merge(listed, %{
            state: "ready_for_human",
            approved_version: nil,
            approval_snapshot_id: nil
          }),
        else: listed

    from_state = change.state
    change = change |> Ecto.Changeset.change(listed) |> Repo.update!()

    version =
      Repo.insert!(
        %Version{
          stored_change_id: change.id,
          version: number,
          archived: push.archive,
          type: push.type,
          size: push.size,
          door: push.door,
          capabilities: push.capabilities,
          depends_on: push.depends_on,
          links: push.links,
          files: push.files,
          digest: push.digest,
          validation: result,
          commit: push.source.commit,
          branch: push.source.branch,
          dirty: push.source.dirty,
          account_user_id: actor.account_user.id,
          api_key_id: actor.api_key && actor.api_key.id,
          inserted_at: now
        },
        log: false
      )

    if push.artifacts != [] do
      Repo.insert_all(
        VersionArtifact,
        Enum.map(push.artifacts, fn artifact ->
          %{version_id: version.id, path: artifact.path, object_id: objects[artifact.sha256].id}
        end)
      )
    end

    ProjectEvents.record(
      change.project_id,
      nil,
      "change_pushed",
      %{
        "change_id" => change.change_id,
        "version" => number,
        "archived" => push.archive,
        "valid" => result["valid"]
      },
      actor
    )

    if sent_back?, do: moved(change, actor, from_state, "push", number, nil)

    {:created, preload(%{version | stored_change: change}), latest && latest.version}
  end

  defp preload(version), do: Repo.preload(version, [:account_user, artifacts: :object])

  @doc """
  Moves the change `change_id` from a body of `to` (a state), an optional
  `version` (a positive integer, required for `ready_for_agent`) and an
  optional `note` (1 to #{@max_note_chars} characters). Returns the change
  after the move, or unchanged for a move to the state it is in (with the
  same `version` as `approved_version` for `ready_for_agent`), which
  records nothing. Errors, in this order: `:not_found`, `{:invalid_body,
  errors}`, `{:transition_not_allowed, from, to}`, `:approver_forbidden`
  for an approving move the project's `scenarios.approver` refuses,
  `{:orchestrator_forbidden, reason}` for one by the project's
  orchestrator that `orchestrator.approve_changes` refuses, judged on the
  size and door of the latest version,
  `{:version_conflict, latest_number}` (0 for a change with no version),
  and `{:invalid_body, errors}` for an approving move of a version
  without `qa-scenarios.md`, unless its type is `chore`.

  The option `stored_change_id:`, which the API never sets, is the row id
  of the change the caller means (the dashboard passes the one its member
  saw). When the change was deleted and its id created again, the move is
  `:change_replaced`, decided directly after `:not_found` under the locks.
  """
  @spec move(Project.t(), ApiKey.t() | Review.actor(), String.t(), term(), keyword()) ::
          {:ok, Change.t()}
          | {:error,
             :not_found
             | :change_replaced
             | :approver_forbidden
             | {:orchestrator_forbidden, Orchestrator.reason()}
             | {:invalid_body, DocumentErrors.errors()}
             | {:transition_not_allowed, String.t(), String.t()}
             | {:version_conflict, non_neg_integer()}}
  def move(%Project{} = project, by, change_id, body, opts \\ []) do
    actor = Review.actor(by)

    with {:ok, _change} <- fetch(project, change_id),
         {:ok, move} <- move_params(body) do
      move = Map.put(move, :stored_change_id, opts[:stored_change_id])

      case peek_move(project, actor, change_id, move) do
        {:gate, latest} ->
          gate_move(project, actor, change_id, move, latest)

        :locked ->
          move_unchecked(project, actor, change_id, move)
      end
    end
  end

  # The move decided under the locks; a move found gated there (the change
  # changed since it was peeked at) is validated and decided again.
  defp move_unchecked(project, actor, change_id, move) do
    case Repo.transaction(fn -> move_locked(project, actor, change_id, move, nil) end) do
      {:ok, {:gate, latest}} -> gate_move(project, actor, change_id, move, latest)
      other -> other
    end
  end

  # Whether the move, decided on the change as read now without its locks,
  # is gated: then its latest version is validated before any lock is
  # taken, and the move is decided again under the locks.
  defp peek_move(project, actor, change_id, move) do
    with {:ok, %Change{latest_version: number} = change} when number != nil <-
           fetch(project, change_id),
         false <- replaced?(change, move),
         latest = Repo.get_by!(Version, stored_change_id: change.id, version: number),
         :move <- decide_move(project, actor, change, latest, move),
         true <- gated?(change, move) do
      {:gate, latest}
    else
      _other -> :locked
    end
  end

  # A gated move is decided first; then its latest version is validated
  # outside the locks, and the move is decided again under them.
  defp gate_move(project, actor, change_id, move, latest) do
    latest = Repo.preload(latest, :artifacts)

    subject = %{
      change_id: change_id,
      files: latest.files,
      artifact_paths: Enum.map(latest.artifacts, & &1.path),
      depends_on: latest.depends_on,
      untyped: latest.type == nil
    }

    case Validation.run(project, subject) do
      {:unfinished, _snapshot} ->
        {:error, :validation_unfinished}

      {:ok, result, snapshot} ->
        checked = %{version_id: latest.id, result: result, snapshot: snapshot}
        move_checked(project, actor, change_id, move, checked)
    end
  end

  defp move_checked(project, actor, change_id, move, checked) do
    case Repo.transaction(fn -> move_locked(project, actor, change_id, move, checked) end) do
      {:ok, {:invalid, result}} -> {:error, {:change_invalid, result}}
      other -> other
    end
  end

  defp move_locked(project, actor, change_id, move, checked) do
    ChangeRequests.lock_change_id(project.id, change_id)
    {change, latest} = locked_change(project, change_id)
    if replaced?(change, move), do: Repo.rollback(:change_replaced)

    case decide_move(project, actor, change, latest, move) do
      :stay -> change
      :move -> gated_move(change, latest, actor, move, checked)
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  defp replaced?(_change, %{stored_change_id: nil}), do: false
  defp replaced?(change, %{stored_change_id: id}), do: change.id != id

  # Moving from backlog to ready_for_human and the approving move are
  # gated; withdrawing an approval is not.
  defp gated?(%Change{state: from}, %{to: to}),
    do: to == "ready_for_agent" or (from == "backlog" and to == "ready_for_human")

  defp gated_move(change, latest, actor, move, checked) do
    cond do
      not gated?(change, move) ->
        apply_move(change, actor, move, nil)

      checked == nil ->
        {:gate, latest}

      # Not the number: a change created again under its id starts at 1 too.
      latest.id != checked.version_id ->
        Repo.rollback({:version_conflict, latest.version})

      true ->
        %{result: result, snapshot: snapshot} = checked

        Repo.update_all(from(v in Version, where: v.id == ^latest.id), set: [validation: result])
        change = change |> Ecto.Changeset.change(valid: result["valid"]) |> Repo.update!()

        if result["valid"],
          do: apply_move(change, actor, move, snapshot && snapshot.id),
          else: {:invalid, result}
    end
  end

  defp move_params(body) do
    spec =
      {:object,
       %{
         "to" => {:enum, Change.states()},
         "version" => {:optional, {:int, 1}},
         "note" => {:optional, {:fun, &note_shape/2, :note}}
       }}

    case Shape.check(body, spec, []) do
      [] ->
        move = %{to: body["to"], version: body["version"], note: body["note"]}

        if move.to == "ready_for_agent" and move.version == nil,
          do:
            {:error,
             {:invalid_body,
              %{
                "version" => [
                  "is required to move a change to ready_for_agent; name the latest version you approve"
                ]
              }}},
          else: {:ok, move}

      errors ->
        {:error, {:invalid_body, DocumentErrors.render(errors)}}
    end
  end

  defp note_shape(note, path) when is_binary(note) do
    cond do
      note == "" ->
        [{path, "can't be empty; leave note out or write one"}]

      String.length(note) > @max_note_chars ->
        [{path, "must be at most #{@max_note_chars} characters"}]

      String.contains?(note, <<0>>) ->
        [{path, "must not contain U+0000"}]

      true ->
        []
    end
  end

  defp note_shape(_note, path), do: [{path, "must be a string"}]

  defp decide_move(project, actor, change, latest, move) do
    %{state: from} = change
    %{to: to, version: version} = move

    cond do
      from == "done" ->
        {:error, {:transition_not_allowed, from, to}}

      not allowed?(change, from, to, version) ->
        refused(from, to)

      from == to ->
        :stay

      true ->
        check_active(project, change, to) ||
          check_approval(project, actor, latest, move, change.latest_version || 0)
    end
  end

  defp refused(from, to) do
    if derived?(from, to),
      do: {:error, {:state_derived, from, to}},
      else: {:error, {:transition_not_allowed, from, to}}
  end

  # Moves only change requests make: into in_review or done, and back from
  # in_review to in_progress.
  defp derived?(from, to),
    do: to in ~w(in_review done) or {from, to} == {"in_review", "in_progress"}

  defp check_active(_project, _change, to) when to != "abandoned", do: nil

  defp check_active(project, change, "abandoned") do
    case Enum.filter(links(project.id, change.change_id), &(&1.state in ~w(draft open))) do
      [] -> nil
      active -> {:error, {:change_request_active, active}}
    end
  end

  defp check_approval(project, actor, latest, %{to: to} = move, latest_number) do
    approving? = to == "ready_for_agent"

    with :ok <- if(approving?, do: check_approver(project, actor, latest), else: :ok),
         do: check_version(latest, move, latest_number, approving?)
  end

  defp check_approver(project, actor, latest) do
    cond do
      not approver?(project, actor, latest) ->
        {:error, :approver_forbidden}

      # A change with no version has nothing to judge; naming one is a conflict.
      latest == nil ->
        :ok

      true ->
        project.id
        |> Orchestrator.for_member(actor.account_user)
        |> Orchestrator.allow({:approve_changes, latest})
    end
  end

  defp check_version(latest, %{version: version}, latest_number, approving?) do
    cond do
      version != nil and version != latest_number ->
        {:error, {:version_conflict, latest_number}}

      approving? and Change.type(latest) != "chore" and
          not Map.has_key?(latest.files, "qa-scenarios.md") ->
        {:error,
         {:invalid_body,
          %{
            "files.qa-scenarios.md" => [
              "is missing from version #{version}; push the change with its " <>
                "qa-scenarios.md, then approve that version"
            ]
          }}}

      true ->
        :move
    end
  end

  defp allowed?(change, "ready_for_agent", "ready_for_agent", version),
    do: version == change.approved_version

  defp allowed?(_change, "in_review", "in_review", _version), do: false
  defp allowed?(_change, from, from, _version), do: Map.has_key?(@moves, from)

  defp allowed?(change, "backlog", "ready_for_human", _version), do: change.latest_version != nil

  defp allowed?(_change, from, to, _version), do: to in Map.get(@moves, from, [])

  # The project's current `scenarios.approver` applied to the key's
  # membership; under `other_member` the pusher of the version being
  # approved may not approve it (a deleted pusher is someone else).
  defp approver?(project, actor, latest) do
    %{account_user: account_user} = actor

    case ReviewPolicies.compiled(project.id).effective["scenarios"]["approver"] do
      "any" -> true
      "admin" -> AccountUser.admin?(account_user)
      "other_member" -> latest == nil or latest.account_user_id != account_user.id
    end
  end

  defp apply_move(change, actor, move, snapshot_id) do
    from = change.state

    {approved, approval_snapshot_id} =
      cond do
        move.to == "ready_for_agent" ->
          {move.version, snapshot_id}

        from in @approved and move.to in ~w(backlog ready_for_human abandoned) ->
          {nil, nil}

        true ->
          {change.approved_version, change.approval_snapshot_id}
      end

    change =
      change
      |> Ecto.Changeset.change(
        state: move.to,
        approved_version: approved,
        approval_snapshot_id: approval_snapshot_id,
        updated_at: DateTime.utc_now()
      )
      |> Repo.update!()

    moved(change, actor, from, "person", move.version, move.note)
    change
  end

  @doc """
  Moves `change`, locked by the caller, to `to` as the change request
  `number` implies (`GoodFlows.StoredChanges.Follow`), keeping
  `approved_version`, and records the move with cause `change_request`,
  that number and `verdict_state`, and no actor.
  """
  @spec follow_move(Change.t(), String.t(), pos_integer(), String.t() | nil) :: Change.t()
  def follow_move(%Change{state: from} = change, to, number, verdict_state) do
    change =
      change
      |> Ecto.Changeset.change(state: to, updated_at: DateTime.utc_now())
      |> Repo.update!()

    moved(change, nil, from, "change_request", nil, nil, {number, verdict_state})
    change
  end

  # Records a move of `change` (already in its new state) from `from`,
  # with its `change_state_changed` event. `by_change_request` is the
  # `{number, verdict_state}` of a move a change request made.
  defp moved(change, actor, from, cause, version, note, by_change_request \\ {nil, nil}) do
    {number, verdict_state} = by_change_request
    record_move(change, actor, from, cause, version, note, by_change_request)

    ProjectEvents.record(
      change.project_id,
      nil,
      "change_state_changed",
      %{
        "change_id" => change.change_id,
        "from" => from,
        "to" => change.state,
        "cause" => cause,
        "version" => version,
        "change_request_number" => number,
        "verdict_state" => verdict_state
      },
      actor
    )
  end

  defp record_move(
         change,
         actor,
         from,
         cause,
         version,
         note,
         {number, verdict_state} \\ {nil, nil}
       ) do
    Repo.insert!(%Transition{
      stored_change_id: change.id,
      from_state: from,
      to_state: change.state,
      cause: cause,
      version: version,
      note: note,
      change_request_number: number,
      verdict_state: verdict_state,
      account_user_id: actor && actor.account_user.id,
      api_key_id: actor && actor.api_key && actor.api_key.id,
      inserted_at: DateTime.utc_now()
    })
  end

  ## Work fields

  @typedoc "The `422`s a field edit is refused with once its body is well formed."
  @type edit_error :: :unknown_assignee | {:unknown_tag, [String.t()]} | :unknown_neighbor

  @doc """
  Edits the work fields of the change `change_id` from a body of one or
  more of `title`, `description` (as in `create/3`; nil or blank clears
  it), `assignee` (a member's email, or nil to unassign),
  `priority`, `tags` (the full list of tag names, at most
  #{@max_change_tags}) and `rank` (exactly one of `before` and `after`,
  naming another change of the project), and no other key. It sets only
  the fields sent, in any state, and never stores a version, records a
  move or touches the approval. A field edit that changes a field sets
  `updated_at`; one that changes nothing writes nothing.

  Decided in this order: `:not_found`, `{:invalid_body, errors}`,
  `:unknown_assignee`, `{:unknown_tag, names}` naming every unknown name,
  then `:unknown_neighbor`. The edit runs in one transaction under the
  id's change request lock, so it takes effect one at a time with pushes
  and moves of the change; setting tags also takes the project's tag lock
  (`GoodFlows.ChangeTags.lock_tags/1`), and placing takes its rank lock.
  Returns the change with its assignee (and user) and tags loaded.
  """
  @spec update(Project.t(), ApiKey.t() | Review.actor(), String.t(), term()) ::
          {:ok, Change.t()}
          | {:error, :not_found | {:invalid_body, DocumentErrors.errors()} | edit_error()}
  def update(%Project{} = project, by, change_id, body) do
    with {:ok, _change} <- fetch(project, change_id),
         {:ok, edit} <- edit_params(body) do
      Repo.transaction(fn ->
        update_locked(project, change_id, edit, Review.actor(by))
      end)
    end
  end

  defp update_locked(project, change_id, edit, actor) do
    ChangeRequests.lock_change_id(project.id, change_id)
    lock_project(project)
    if Map.has_key?(edit, :tags), do: ChangeTags.lock_tags(project)
    if Map.has_key?(edit, :rank), do: lock_ranks(project.id)

    change =
      Repo.get_by(Change, project_id: project.id, change_id: change_id) ||
        Repo.rollback(:not_found)

    change = Repo.preload(change, :tags)

    # Each changed field with its new value; checked in the order the
    # errors are decided.
    changed =
      %{}
      |> put_changed(:title, edit, change.title)
      |> put_changed(:description, edit, change.description)
      |> put_assignee(project, change, edit)
      |> put_changed(:priority, edit, change.priority)
      |> put_tags(project, change, edit)
      |> put_rank(change, edit)

    if changed != %{} do
      apply_edit(change, changed)

      ProjectEvents.record(
        project.id,
        nil,
        "change_updated",
        updated_data(change, changed),
        actor
      )
    end

    Change |> Repo.get!(change.id) |> load_fields()
  end

  defp put_changed(changed, field, edit, current) do
    case Map.fetch(edit, field) do
      {:ok, value} when value != current -> Map.put(changed, field, value)
      _same_or_absent -> changed
    end
  end

  defp put_assignee(changed, project, change, %{assignee: email}) do
    member =
      if email, do: locked_member(project, email) || Repo.rollback(:unknown_assignee)

    if (member && member.id) == change.assignee_id,
      do: changed,
      else: Map.put(changed, :assignee, member)
  end

  defp put_assignee(changed, _project, _change, _edit), do: changed

  defp put_tags(changed, project, change, %{tags: names}) do
    case resolve_tags(project.id, names) do
      {tags, []} ->
        if MapSet.new(tags, & &1.id) == MapSet.new(change.tags, & &1.id),
          do: changed,
          else: Map.put(changed, :tags, tags)

      {_tags, unknown} ->
        Repo.rollback({:unknown_tag, unknown})
    end
  end

  defp put_tags(changed, _project, _change, _edit), do: changed

  defp put_rank(changed, change, %{rank: {side, neighbor_id} = rank}) do
    case placement(change, side, neighbor_id) do
      :stay -> changed
      new_rank -> Map.put(changed, :rank, {new_rank, rank})
    end
  end

  defp put_rank(changed, _change, _edit), do: changed

  defp apply_edit(change, changed) do
    columns =
      Enum.flat_map(changed, fn
        {:title, title} -> [title: title]
        {:description, description} -> [description: description]
        {:assignee, member} -> [assignee_id: member && member.id]
        {:priority, priority} -> [priority: priority]
        {:rank, {rank, _neighbor}} -> [rank: rank]
        {:tags, _tags} -> []
      end)

    # A renumbering during the placement may have moved this change's
    # stored rank, so the new rank is written even when it equals the
    # rank the change was read with.
    changeset = Ecto.Changeset.change(change, [{:updated_at, DateTime.utc_now()} | columns])

    changeset =
      case changed do
        %{rank: {rank, _neighbor}} -> Ecto.Changeset.force_change(changeset, :rank, rank)
        _no_placement -> changeset
      end

    Repo.update!(changeset)

    if tags = changed[:tags] do
      Repo.delete_all(
        from l in "stored_change_tags", where: l.stored_change_id == type(^change.id, :binary_id)
      )

      Repo.insert_all(
        "stored_change_tags",
        Enum.map(
          tags,
          &%{stored_change_id: Ecto.UUID.dump!(change.id), tag_id: Ecto.UUID.dump!(&1.id)}
        )
      )
    end
  end

  # The `change_updated` data of an edit: each changed field with its new
  # value, the assignee by user_id, tags by name and rank as the neighbour sent.
  defp updated_data(change, changed) do
    Map.new(changed, fn
      {:title, title} ->
        {"title", title}

      {:description, description} ->
        {"description", description}

      {:assignee, member} ->
        {"assignee", member && member.user_id}

      {:priority, priority} ->
        {"priority", Atom.to_string(priority)}

      {:tags, tags} ->
        {"tags", tags |> Enum.map(& &1.name) |> Enum.sort_by(&{String.downcase(&1), &1})}

      {:rank, {_rank, {side, neighbor_id}}} ->
        {"rank", %{Atom.to_string(side) => neighbor_id}}
    end)
    |> Map.put("change_id", change.change_id)
  end

  defp edit_params(body) do
    spec =
      {:object,
       %{
         "title" => {:omit, {:fun, &title_shape/2, :title}},
         "description" => {:optional, {:nullable, {:fun, &description_shape/2, :description}}},
         "assignee" => {:optional, {:nullable, {:string, []}}},
         "priority" => {:omit, {:enum, Change.priorities()}},
         "tags" => {:omit, {:fun, &tags_shape/2, :tag_names}},
         "rank" => {:omit, {:fun, &rank_shape/2, :rank}}
       }}

    case Shape.check(body, spec, []) do
      [] when body == %{} ->
        {:error,
         {:invalid_body,
          %{
            "body" => [
              "must hold one or more of title, description, assignee, priority, tags and rank; send the fields to change"
            ]
          }}}

      [] ->
        {:ok, Map.new(body, &edit_param/1)}

      errors ->
        {:error, {:invalid_body, DocumentErrors.render(errors)}}
    end
  end

  defp edit_param({"title", title}), do: {:title, String.trim(title)}
  defp edit_param({"description", text}), do: {:description, normalize_description(text)}
  defp edit_param({"assignee", email}), do: {:assignee, email}
  defp edit_param({"priority", priority}), do: {:priority, String.to_existing_atom(priority)}
  defp edit_param({"tags", names}), do: {:tags, Enum.uniq_by(names, &String.downcase/1)}
  defp edit_param({"rank", %{"before" => id}}), do: {:rank, {:before, id}}
  defp edit_param({"rank", %{"after" => id}}), do: {:rank, {:after, id}}

  defp tags_shape(names, path) when is_list(names) do
    cond do
      not Enum.all?(names, &is_binary/1) ->
        [{path, "must be an array of tag names"}]

      names |> Enum.uniq_by(&String.downcase/1) |> length() > @max_change_tags ->
        [{path, "must name at most #{@max_change_tags} tags; remove some"}]

      true ->
        []
    end
  end

  defp tags_shape(_names, path), do: [{path, "must be an array of tag names"}]

  defp rank_shape(%{} = rank, path) when map_size(rank) == 1 do
    case Map.to_list(rank) do
      [{side, id}] when side in ["before", "after"] and is_binary(id) -> []
      _other -> rank_error(path)
    end
  end

  defp rank_shape(_rank, path), do: rank_error(path)

  defp rank_error(path),
    do: [
      {path,
       "must hold exactly one of before and after, the id of the change to place this one next to"}
    ]

  # The membership of the project's account with `email` (ignoring case),
  # with its user; nil when there is none.
  defp member(%Project{account_id: account_id}, email) do
    Repo.one(
      from au in AccountUser,
        join: u in assoc(au, :user),
        where: au.account_id == ^account_id and u.email == ^email,
        preload: [user: u]
    )
  end

  # `member/2`, holding the membership row until the transaction ends, so
  # a removal of the member waits for the edit or the edit sees it gone.
  defp locked_member(project, email) do
    with %AccountUser{id: id} <- member(project, email) do
      Repo.one(from au in AccountUser, where: au.id == ^id, lock: "FOR KEY SHARE", preload: :user)
    end
  end

  # The project's tags for `names`, matched ignoring case, and the names
  # it has no tag for, in the order given.
  defp resolve_tags(_project_id, []), do: {[], []}

  defp resolve_tags(project_id, names) do
    %{rows: rows} =
      Repo.query!(
        """
        SELECT n.name, t.id FROM unnest($2::text[]) WITH ORDINALITY AS n(name, i)
        LEFT JOIN project_tags t ON t.project_id = $1 AND lower(t.name) = lower(n.name)
        ORDER BY n.i
        """,
        [Ecto.UUID.dump!(project_id), names]
      )

    ids = for [_name, id] <- rows, id != nil, uniq: true, do: Ecto.UUID.load!(id)
    unknown = for [name, nil] <- rows, do: name
    {Repo.all(from t in Tag, where: t.id in ^ids), unknown}
  end

  @doc """
  Unassigns every change assigned to the membership, setting each one's
  `updated_at` and recording one `change_updated` event per change with
  `assignee` null and a null actor, and returns those changes. Call it in
  the transaction that removes the membership, after locking its row.
  """
  @spec unassign_member(AccountUser.t()) :: [Change.t()]
  def unassign_member(%AccountUser{id: id}) do
    # Locked first in project and change id order, the order
    # `GoodFlows.StoredChanges.Follow.lock/2` takes within a project.
    ids =
      Repo.all(
        from c in Change,
          where: c.assignee_id == ^id,
          order_by: [c.project_id, c.change_id],
          lock: "FOR UPDATE",
          select: c.id
      )

    {_count, changes} =
      Repo.update_all(
        from(c in Change, where: c.id in ^ids and c.assignee_id == ^id, select: c),
        set: [assignee_id: nil, updated_at: DateTime.utc_now()]
      )

    # Project by project in one order, so two removals take the feed
    # locks of the projects they share in the same order.
    for change <- Enum.sort_by(changes, &{&1.project_id, &1.change_id}) do
      ProjectEvents.record(
        change.project_id,
        nil,
        "change_updated",
        %{"change_id" => change.change_id, "assignee" => nil},
        nil
      )
    end

    changes
  end

  ## Board order

  # Serializes creates and placements of one project's changes.
  defp lock_ranks(project_id) do
    Repo.query!(
      "SELECT pg_advisory_xact_lock(hashtextextended('stored_change_ranks:' || $1, 0))",
      [project_id],
      log: false
    )
  end

  # The rank after the project's last change; call under the rank lock.
  defp last_rank(project_id) do
    last = Repo.one(from c in Change, where: c.project_id == ^project_id, select: max(c.rank))

    cond do
      last == nil ->
        @rank_gap

      last + @rank_gap <= @rank_bound ->
        last + @rank_gap

      true ->
        renumber(project_id, last)
        last_rank(project_id)
    end
  end

  # The rank that puts `change` directly `side` (`:before` or `:after`) the
  # change `neighbor_id`, or `:stay` when it is there already. Call under
  # the rank lock, so the neighbour is read where it stands now.
  defp placement(change, side, neighbor_id) do
    neighbor = neighbor!(change, neighbor_id)
    adjacent = adjacent(change.project_id, side, neighbor.rank)

    cond do
      adjacent && adjacent.id == change.id ->
        :stay

      rank = between(side, neighbor.rank, adjacent && adjacent.rank) ->
        rank

      true ->
        renumber(change.project_id, renumber_spot(side, neighbor, adjacent), change.id)
        placement(change, side, neighbor_id)
    end
  end

  # The change `neighbor_id` of the project, rolling the transaction back
  # with `:unknown_neighbor` when there is none or it is `change` itself.
  defp neighbor!(change, neighbor_id) do
    neighbor = Repo.get_by(Change, project_id: change.project_id, change_id: neighbor_id)
    if neighbor == nil or neighbor.id == change.id, do: Repo.rollback(:unknown_neighbor)
    neighbor
  end

  # The change directly `side` the rank `rank`, or nil.
  defp adjacent(project_id, side, rank) do
    {next, order} =
      if side == :before,
        do: {dynamic([c], c.rank < ^rank), [desc: :rank]},
        else: {dynamic([c], c.rank > ^rank), [asc: :rank]}

    Repo.one(
      from c in Change,
        where: c.project_id == ^project_id,
        where: ^next,
        order_by: ^order,
        limit: 1,
        select: %{id: c.id, rank: c.rank}
    )
  end

  defp renumber_spot(:after, neighbor, _adjacent), do: neighbor.rank
  defp renumber_spot(:before, neighbor, nil), do: neighbor.rank - 1
  defp renumber_spot(:before, _neighbor, adjacent), do: adjacent.rank

  defp between(:before, rank, nil), do: in_bounds(rank - @rank_gap)
  defp between(:before, rank, lower), do: middle(lower, rank)
  defp between(:after, rank, nil), do: in_bounds(rank + @rank_gap)
  defp between(:after, rank, upper), do: middle(rank, upper)

  defp middle(lower, upper) when upper - lower >= 2, do: lower + div(upper - lower, 2)
  defp middle(_lower, _upper), do: nil

  defp in_bounds(rank) when abs(rank) <= @rank_bound, do: rank
  defp in_bounds(_rank), do: nil

  # Spaces out the run of ranks around `spot` (the `run` changes at or
  # below it and the `run` above it) evenly between the changes just
  # outside the run, keeping their order, and records the renumbering for
  # `sort=rank` cursors. The run doubles until its ranks can be
  # `@renumber_spacing` apart. At an end of the order, the run stays a gap
  # inside `@rank_bound`, so a change can still be placed past it. The
  # unique (project, rank) constraint is deferrable, so it is checked once
  # at the end of the statement. The run's rows and `moving` (the change
  # being placed, or nil) are locked first in change id order, the order
  # `GoodFlows.StoredChanges.Follow.lock/2` takes, so a renumbering and a
  # change request transaction never wait on each other's rows in a cycle.
  # Call under the rank lock, holding no change row.
  defp renumber(project_id, spot, moving \\ nil, run \\ @renumber_run) do
    run_query = fn where, order ->
      Repo.all(
        from c in Change,
          where: c.project_id == ^project_id,
          where: ^where,
          order_by: ^order,
          limit: ^(run + 1),
          select: %{id: c.id, rank: c.rank}
      )
    end

    {below, lo} = run_edge(run_query.(dynamic([c], c.rank <= ^spot), desc: :rank), run)
    {above, hi} = run_edge(run_query.(dynamic([c], c.rank > ^spot), asc: :rank), run)
    rows = Enum.reverse(below) ++ above
    lower = lo || -@rank_bound + @rank_gap
    upper = hi || @rank_bound - @rank_gap
    step = div(upper - lower, length(rows) + 1)

    if step >= @renumber_spacing do
      new_ranks = Enum.map(1..length(rows)//1, &(lower + &1 * step))
      locked = Enum.uniq(Enum.map(rows, & &1.id) ++ List.wrap(moving))

      Repo.all(
        from c in Change,
          where: c.project_id == ^project_id and c.id in ^locked,
          order_by: c.change_id,
          lock: "FOR UPDATE",
          select: c.id
      )

      Repo.query!(
        """
        UPDATE stored_changes c SET rank = v.rank
        FROM unnest($1::uuid[], $2::bigint[]) AS v(id, rank)
        WHERE c.id = v.id
        """,
        [Enum.map(rows, &Ecto.UUID.dump!(&1.id)), new_ranks]
      )

      Repo.insert_all("stored_change_rank_renumbers", [
        %{
          project_id: Ecto.UUID.dump!(project_id),
          lo: lo || @min_rank,
          hi: hi || @max_rank,
          old_ranks: Enum.map(rows, & &1.rank),
          new_ranks: new_ranks,
          inserted_at: DateTime.utc_now()
        }
      ])
    else
      renumber(project_id, spot, moving, run * 2)
    end
  end

  # The first `run` rows, and the rank of the row past them (nil when none).
  defp run_edge(rows, run) when length(rows) > run,
    do: {Enum.take(rows, run), Enum.at(rows, run).rank}

  defp run_edge(rows, _run), do: {rows, nil}

  # Loads the assignee (with its user) and the tags of one change or a page.
  defp load_fields(changes), do: Repo.preload(changes, [:tags, assignee: :user], force: true)

  @doc """
  Validates a change's files as a push of the change named by `change.md`'s
  `id` would be validated, whether or not that change exists, storing
  nothing. The body is exactly `files` and optional `artifacts`, checked
  as a push's body is. Returns `{:ok, result}`, `{:error, {:invalid_body,
  errors}}`, or `{:error, :validation_unfinished}`.
  """
  @spec validate(Project.t(), term()) ::
          {:ok, Validation.result()}
          | {:error, {:invalid_body, DocumentErrors.errors()} | :validation_unfinished}
  def validate(%Project{} = project, body) do
    with :ok <- validate_keys(body),
         {:ok, push} <-
           Push.validate(
             Map.merge(body, %{
               "source" => %{"commit" => nil, "branch" => nil, "dirty" => false},
               "base_version" => 0
             }),
             draft_id(body)
           ) do
      subject = %{
        change_id: push.change_id,
        files: push.files,
        artifact_paths: Enum.map(push.artifacts, & &1.path)
      }

      case Validation.run(project, subject) do
        {:ok, result, _snapshot} -> {:ok, result}
        {:unfinished, _snapshot} -> {:error, :validation_unfinished}
      end
    end
  end

  defp validate_keys(body) when is_map(body) do
    case body |> Map.keys() |> Enum.reject(&(&1 in ["files", "artifacts"])) |> Enum.sort() do
      [] ->
        :ok

      keys ->
        {:error,
         {:invalid_body,
          Map.new(keys, &{&1, ["is not a field of a validation; send only files and artifacts"]})}}
    end
  end

  defp validate_keys(_body), do: {:error, {:invalid_body, %{"body" => ["must be an object"]}}}

  # The id in the files' change.md, which Push.validate then checks.
  defp draft_id(%{"files" => %{"change.md" => text}}) when is_binary(text) do
    case GoodFlows.FrontMatter.parse(text) do
      {:ok, %{"id" => id}} when is_binary(id) -> id
      _other -> ""
    end
  end

  defp draft_id(_body), do: ""

  @doc """
  One page of the change's recorded moves, newest first, each with its
  `account_user`. Params: `"limit"` (1 to #{@max_page_size}, default
  #{@default_page_size}) and `"cursor"`.
  """
  @spec list_transitions(Project.t(), String.t(), map()) ::
          {:ok, %{transitions: [Transition.t()], next_cursor: String.t() | nil}}
          | {:error, :not_found | Ecto.Changeset.t()}
  def list_transitions(%Project{} = project, change_id, params) do
    with {:ok, change} <- fetch(project, change_id),
         {:ok, %{limit: limit, cursor: cursor}} <-
           KeysetCursor.integer_page_params(params, @default_page_size, @max_page_size) do
      transitions =
        Transition
        |> where(stored_change_id: ^change.id)
        |> then(&if cursor, do: where(&1, [t], t.id < ^cursor), else: &1)
        |> order_by(desc: :id)
        |> limit(^(limit + 1))
        |> preload(:account_user)
        |> Repo.all()

      {page, rest} = Enum.split(transitions, limit)
      next = if rest != [], do: KeysetCursor.encode_integer(List.last(page).id)
      {:ok, %{transitions: page, next_cursor: next}}
    end
  end

  @doc """
  The recorded move that made the change's standing approval: the newest
  move into `ready_for_agent` naming `approved_version`. Nil when no
  approval stands, or when none was recorded for it.
  """
  @spec approval(Change.t()) :: Transition.t() | nil
  def approval(%Change{approved_version: nil}), do: nil

  def approval(%Change{id: id, approved_version: version}) do
    Transition
    |> where(stored_change_id: ^id, to_state: "ready_for_agent", version: ^version)
    |> order_by(desc: :id)
    |> limit(1)
    |> Repo.one()
  end

  @doc """
  The `door` of the approved version of the project's change `change_id`,
  or nil when the project has no such change or no approval of it stands.
  """
  @spec approved_door(Ecto.UUID.t(), String.t() | nil) :: String.t() | nil
  def approved_door(_project_id, nil), do: nil

  def approved_door(project_id, change_id) do
    Repo.one(
      from c in Change,
        join: v in Version,
        on: v.stored_change_id == c.id and v.version == c.approved_version,
        where: c.project_id == ^project_id and c.change_id == ^change_id,
        select: v.door
    )
  end

  @doc """
  The type of the approved version of each of the project's changes in
  `change_ids`, by change id, read in one query. A change the project does
  not have, or with no approval standing, has no entry.
  """
  @spec approved_types(Ecto.UUID.t(), [String.t()]) :: %{String.t() => String.t()}
  def approved_types(_project_id, []), do: %{}

  def approved_types(project_id, change_ids) do
    Repo.all(
      from c in Change,
        join: v in Version,
        on: v.stored_change_id == c.id and v.version == c.approved_version,
        where: c.project_id == ^project_id and c.change_id in ^change_ids,
        select: {c.change_id, struct(v, [:id, :type])}
    )
    |> Map.new(fn {change_id, version} -> {change_id, Change.type(version)} end)
  end

  @doc """
  One page of the project's stored changes, each with its assignee (and
  user) and tags loaded. Params: `"limit"` (1 to #{@max_page_size},
  default #{@default_page_size}), `"cursor"`, `"state"` (one or more
  comma-separated states), `"assignee"` (a member's email, or `none` for
  unassigned changes), `"tag"` (one or more comma-separated tag names; a
  change must have every one), `"priority"` (one or more comma-separated
  priorities) and `"sort"`: `updated` (the default, `updated_at` newest
  first, then id), `rank` (the board order) or `priority` (`urgent` first,
  ties by `updated_at` newest first, then id). `"status"` is refused, and
  so are an email that is no member of the account and a tag name the
  project does not have.

  Cursors are encrypted, so none shows a position, and each is accepted
  only with the sort it was made for. The next page continues after the
  place the cursor's change held when its page was read.
  `change_requests` maps each listed id to its linked change requests,
  by number; an id with none is absent.

  The option `states:`, which the API never sets, keeps only changes in
  one of the given states (the dashboard's filters pass it). The option
  `sort: "done"`, which the API never sets either, lists the `done`
  changes only, by the time each entered `done` (`done_at`) newest first,
  then id: the board's Done column.
  """
  @spec list(Project.t(), map(), keyword()) ::
          {:ok,
           %{
             changes: [Change.t()],
             change_requests: %{String.t() => [%{number: pos_integer(), state: String.t()}]},
             next_cursor: String.t() | nil
           }}
          | {:error, Ecto.Changeset.t()}
  def list(%Project{id: project_id} = project, params, opts \\ []) do
    {params, sorts} =
      case Keyword.get(opts, :sort) do
        "done" -> {Map.put(params, "sort", "done"), ["done" | @sorts]}
        nil -> {params, @sorts}
      end

    with {:ok, params} <- list_params(project, params, sorts) do
      {changes, generation} = page_rows(project, params, opts)
      {page, rest} = Enum.split(changes, params.limit)
      next = if rest != [], do: encode_cursor(params.sort, List.last(page), generation)

      {:ok,
       %{
         changes: load_fields(page),
         change_requests: page_links(project_id, page),
         next_cursor: next
       }}
    end
  end

  @doc """
  The SQL and parameters of the list query `list/3` runs for `params`,
  so a test can check its plan uses an index.
  """
  @spec list_query(Project.t(), map()) :: {String.t(), list()}
  def list_query(%Project{} = project, params) do
    {:ok, params} = list_params(project, params, ["done" | @sorts])
    Repo.to_sql(:all, page_query(project, params, []))
  end

  # The page's rows and, for sort=rank, the id of the project's newest
  # renumbering, read in the same statement so the ranks and the
  # generation match.
  defp page_rows(project, %{sort: "rank"} = params, opts) do
    rows =
      project
      |> page_query(params, opts)
      |> select(
        [c],
        {c,
         fragment(
           "(SELECT coalesce(max(r.id), 0) FROM stored_change_rank_renumbers r WHERE r.project_id = ?)",
           type(^project.id, :binary_id)
         )}
      )
      |> Repo.all()

    {Enum.map(rows, &elem(&1, 0)), rows |> Enum.map(&elem(&1, 1)) |> Enum.max(fn -> 0 end)}
  end

  defp page_rows(project, params, opts), do: {Repo.all(page_query(project, params, opts)), nil}

  defp page_query(%Project{id: project_id}, params, opts) do
    states = Keyword.get(opts, :states)

    Change
    |> where(project_id: ^project_id)
    |> then(&if params.state, do: where(&1, [c], c.state in ^params.state), else: &1)
    |> then(&if states, do: where(&1, [c], c.state in ^states), else: &1)
    |> then(&if params.priority, do: where(&1, [c], c.priority in ^params.priority), else: &1)
    |> filter_assignee(params.assignee)
    |> filter_tags(params.tag)
    |> sorted(params.sort, page_cursor(project_id, params.cursor))
    |> limit(^(params.limit + 1))
  end

  defp page_cursor(project_id, {:rank, rank, generation}), do: {project_id, rank, generation}

  defp page_cursor(_project_id, cursor), do: cursor

  defp filter_assignee(query, nil), do: query
  defp filter_assignee(query, :none), do: where(query, [c], is_nil(c.assignee_id))
  defp filter_assignee(query, id), do: where(query, [c], c.assignee_id == ^id)

  defp filter_tags(query, nil), do: query

  # Each tag's changes are read from the link index into an array, and the
  # changes themselves by primary key.
  defp filter_tags(query, tag_ids) do
    Enum.reduce(tag_ids, query, fn tag_id, query ->
      where(
        query,
        [c],
        fragment(
          "? = ANY(ARRAY(SELECT l.stored_change_id FROM stored_change_tags l WHERE l.tag_id = ?))",
          c.id,
          type(^tag_id, :binary_id)
        )
      )
    end)
  end

  defp sorted(query, "updated", cursor) do
    query
    |> order_by([c], desc: c.updated_at, asc: c.change_id)
    |> then(fn query ->
      case cursor do
        nil ->
          query

        {at, id} ->
          where(query, [c], c.updated_at < ^at or (c.updated_at == ^at and c.change_id > ^id))
      end
    end)
  end

  defp sorted(query, "rank", cursor) do
    query
    |> order_by([c], asc: c.rank)
    |> then(fn query ->
      case cursor do
        nil ->
          query

        # Where a cursor read when the project's newest renumbering was
        # `generation` continues now: each later renumbering, in order,
        # moves a rank inside its window (lo, hi) to the new rank of the
        # last change of its run at or before it, or to lo when none is.
        # The mapping is a subquery of the page's statement, so it reads
        # the renumberings in the page's snapshot. The aggregate folds the
        # later renumberings of one scan, so it reads each of them once
        # whatever plan the planner picks.
        {project_id, rank, generation} ->
          where(
            query,
            [c],
            c.rank >
              fragment(
                """
                (SELECT coalesce(
                   stored_change_rank_through_renumbers(
                     ?::bigint, lo, hi, old_ranks, new_ranks ORDER BY id),
                   ?::bigint)
                 FROM stored_change_rank_renumbers
                 WHERE project_id = ? AND id > ?::bigint)
                """,
                ^rank,
                ^rank,
                type(^project_id, :binary_id),
                ^generation
              )
          )
      end
    end)
  end

  defp sorted(query, "done", cursor) do
    query
    |> where([c], c.state == "done")
    |> order_by([c], desc: c.done_at, asc: c.change_id)
    |> then(fn query ->
      case cursor do
        nil ->
          query

        {at, id} ->
          where(query, [c], c.done_at < ^at or (c.done_at == ^at and c.change_id > ^id))
      end
    end)
  end

  defp sorted(query, "priority", cursor) do
    query
    |> order_by([c], desc: c.priority, desc: c.updated_at, asc: c.change_id)
    |> then(fn query ->
      case cursor do
        nil ->
          query

        {priority, at, id} ->
          where(
            query,
            [c],
            c.priority < ^priority or
              (c.priority == ^priority and
                 (c.updated_at < ^at or (c.updated_at == ^at and c.change_id > ^id)))
          )
      end
    end)
  end

  @doc """
  How many of the project's stored changes are in each state: every state
  of `states/0` is a key, zero when none.
  """
  @spec state_counts(Project.t()) :: %{String.t() => non_neg_integer()}
  def state_counts(%Project{id: project_id}) do
    counts =
      Repo.all(
        from c in Change,
          where: c.project_id == ^project_id,
          group_by: c.state,
          select: {c.state, count(c.id)}
      )

    Map.merge(Map.new(Change.states(), &{&1, 0}), Map.new(counts))
  end

  @doc """
  The ids of the changes directly above and below `change` among the
  project's changes in its state, in board order, each nil when there is
  none.
  """
  @spec board_neighbors(Change.t()) :: {String.t() | nil, String.t() | nil}
  def board_neighbors(%Change{} = change) do
    neighbor = fn where, order ->
      Repo.one(
        from c in Change,
          where: c.project_id == ^change.project_id and c.state == ^change.state,
          where: ^where,
          order_by: ^order,
          limit: 1,
          select: c.change_id
      )
    end

    {neighbor.(dynamic([c], c.rank < ^change.rank), desc: :rank),
     neighbor.(dynamic([c], c.rank > ^change.rank), asc: :rank)}
  end

  @doc "The ids among `change_ids` that name a stored change of the project."
  @spec stored_ids(Project.t(), [String.t()]) :: [String.t()]
  def stored_ids(_project, []), do: []

  def stored_ids(%Project{id: project_id}, change_ids) when is_list(change_ids) do
    Repo.all(
      from c in Change,
        where: c.project_id == ^project_id and c.change_id in ^change_ids,
        select: c.change_id
    )
  end

  defp list_params(project, params, sorts) do
    types = %{
      limit: :integer,
      cursor: :string,
      state: :string,
      status: :string,
      assignee: :string,
      tag: :string,
      priority: :string,
      sort: :string
    }

    defaults = Map.new(Map.keys(types), &{&1, nil})

    {%{defaults | limit: @default_page_size, sort: "updated"}, types}
    |> Ecto.Changeset.cast(params, Map.keys(types), empty_values: [])
    |> Ecto.Changeset.validate_number(:limit,
      greater_than_or_equal_to: 1,
      less_than_or_equal_to: @max_page_size
    )
    |> Ecto.Changeset.validate_inclusion(:sort, sorts,
      message: "must be one of #{Enum.join(@sorts, ", ")}"
    )
    |> refuse_status()
    |> cast_states()
    |> cast_priorities()
    |> cast_assignee(project)
    |> cast_tags(project)
    |> cast_cursor()
    |> Ecto.Changeset.apply_action(:list)
  end

  defp refuse_status(changeset) do
    if Ecto.Changeset.get_change(changeset, :status) != nil,
      do:
        Ecto.Changeset.add_error(
          changeset,
          :status,
          "is no longer a filter; filter by state (#{Enum.join(Change.states(), ", ")})"
        ),
      else: changeset
  end

  defp cast_states(changeset), do: cast_list(changeset, :state, Change.states(), "states")

  defp cast_priorities(changeset) do
    changeset = cast_list(changeset, :priority, Change.priorities(), "priorities")

    case Ecto.Changeset.get_change(changeset, :priority) do
      priorities when is_list(priorities) ->
        Ecto.Changeset.put_change(
          changeset,
          :priority,
          Enum.map(priorities, &String.to_existing_atom/1)
        )

      _none ->
        changeset
    end
  end

  defp cast_list(changeset, field, allowed, noun) do
    case Ecto.Changeset.get_change(changeset, field) do
      nil ->
        changeset

      text ->
        values = String.split(text, ",")

        if Enum.all?(values, &(&1 in allowed)),
          do: Ecto.Changeset.put_change(changeset, field, Enum.uniq(values)),
          else:
            Ecto.Changeset.add_error(
              changeset,
              field,
              "must be one or more comma-separated #{noun} of #{Enum.join(allowed, ", ")}"
            )
    end
  end

  defp cast_assignee(changeset, project) do
    case Ecto.Changeset.get_change(changeset, :assignee) do
      nil ->
        changeset

      "none" ->
        Ecto.Changeset.put_change(changeset, :assignee, :none)

      email ->
        case member(project, email) do
          %AccountUser{id: id} ->
            Ecto.Changeset.put_change(changeset, :assignee, id)

          nil ->
            Ecto.Changeset.add_error(
              changeset,
              :assignee,
              "is not the email of a member of this account; give a member's email, or none " <>
                "for unassigned changes"
            )
        end
    end
  end

  defp cast_tags(changeset, project) do
    case Ecto.Changeset.get_change(changeset, :tag) do
      nil ->
        changeset

      text ->
        case resolve_tags(project.id, String.split(text, ",")) do
          {tags, []} ->
            Ecto.Changeset.put_change(changeset, :tag, Enum.map(tags, & &1.id))

          {_tags, unknown} ->
            Ecto.Changeset.add_error(
              changeset,
              :tag,
              "names no tag of this project: #{Enum.join(unknown, ", ")}; list the project's " <>
                "tags to find their names"
            )
        end
    end
  end

  defp cast_cursor(changeset) do
    sort = Ecto.Changeset.get_field(changeset, :sort)

    KeysetCursor.put_cursor(
      changeset,
      &decode_cursor(sort, &1),
      "is not a cursor of this list with sort=#{sort}; pass the next_cursor of a page read " <>
        "with the same sort"
    )
  end

  @cursor_salt "stored change list cursor"

  defp encode_cursor("updated", %Change{} = change, _generation),
    do: seal({"updated", change.updated_at, change.change_id})

  # A rank cursor carries the project's newest renumbering when its page
  # was read, so a later renumbering maps its rank to the same place.
  defp encode_cursor("rank", %Change{} = change, generation),
    do: seal({"rank", change.rank, generation})

  defp encode_cursor("done", %Change{} = change, _generation),
    do: seal({"done", change.done_at, change.change_id})

  defp encode_cursor("priority", %Change{} = change, _generation),
    do: seal({"priority", change.priority, change.updated_at, change.change_id})

  defp seal(position), do: Plug.Crypto.encrypt(cursor_secret(), @cursor_salt, position)

  defp decode_cursor(sort, cursor) do
    case Plug.Crypto.decrypt(cursor_secret(), @cursor_salt, cursor, max_age: :infinity) do
      {:ok, position} -> decode_position(sort, position)
      _other -> :error
    end
  end

  defp decode_position("updated", {"updated", %DateTime{} = at, id}) when is_binary(id),
    do: {:ok, {at, id}}

  defp decode_position("rank", {"rank", rank, generation})
       when is_integer(rank) and is_integer(generation),
       do: {:ok, {:rank, rank, generation}}

  defp decode_position("done", {"done", %DateTime{} = at, id}) when is_binary(id),
    do: {:ok, {at, id}}

  defp decode_position("priority", {"priority", priority, %DateTime{} = at, id})
       when is_atom(priority) and is_binary(id),
       do: {:ok, {priority, at, id}}

  defp decode_position(_sort, _position), do: :error

  defp cursor_secret,
    do: Application.fetch_env!(:good_flows, GoodFlowsWeb.Endpoint)[:secret_key_base]

  @doc """
  The stored change `change_id` with its assignee (and user) and tags, its
  latest version (nil for a change with no version) and the change
  requests of the project linking it, or `:not_found`.
  """
  @spec get(Project.t(), String.t()) ::
          {:ok, %{change: Change.t(), version: Version.t() | nil, change_requests: [link()]}}
          | {:error, :not_found}
  def get(%Project{} = project, change_id) do
    with {:ok, change} <- fetch(project, change_id) do
      change = load_fields(change)

      version =
        if change.latest_version do
          Version
          |> Repo.get_by!(stored_change_id: change.id, version: change.latest_version)
          |> Map.put(:stored_change, change)
          |> preload()
        end

      {:ok, %{change: change, version: version, change_requests: links(project.id, change_id)}}
    end
  end

  @doc """
  Version `number` of the stored change `change_id`: `:not_found` when
  there is no such change, `:version_not_found` when it has no such version.
  """
  @spec get_version(Project.t(), String.t(), pos_integer()) ::
          {:ok, Version.t()} | {:error, :not_found | :version_not_found}
  def get_version(%Project{} = project, change_id, number) do
    with {:ok, change} <- fetch(project, change_id) do
      case Repo.get_by(Version, stored_change_id: change.id, version: number) do
        nil -> {:error, :version_not_found}
        version -> {:ok, preload(%{version | stored_change: change})}
      end
    end
  end

  @doc """
  One page of the stored change's versions, newest first, each with its
  `stored_change`. Params: `"limit"` (1 to #{@max_page_size}, default
  #{@default_page_size}) and `"cursor"`.
  """
  @spec list_versions(Project.t(), String.t(), map()) ::
          {:ok, %{versions: [Version.t()], next_cursor: String.t() | nil}}
          | {:error, :not_found | Ecto.Changeset.t()}
  def list_versions(%Project{} = project, change_id, params) do
    with {:ok, change} <- fetch(project, change_id),
         {:ok, %{limit: limit, cursor: cursor}} <-
           KeysetCursor.integer_page_params(params, @default_page_size, @max_page_size) do
      versions =
        Version
        |> where(stored_change_id: ^change.id)
        |> then(&if cursor, do: where(&1, [v], v.version < ^cursor), else: &1)
        |> order_by(desc: :version)
        |> limit(^(limit + 1))
        |> preload(:account_user)
        |> Repo.all()
        |> Enum.map(&%{&1 | stored_change: change})

      {page, rest} = Enum.split(versions, limit)
      next = if rest != [], do: KeysetCursor.encode_integer(List.last(page).version)
      {:ok, %{versions: page, next_cursor: next}}
    end
  end

  @doc """
  Deletes the stored change `change_id`, every version and every recorded
  move. Returns `:ok`, `{:error, :not_found}`, `{:error,
  {:stored_change_linked, links}}` while any change request of the
  project, in any state, links the id, or otherwise `{:error,
  {:stored_change_archived_delete, change_id, version}}` while the change
  has a version marked archived, `version` being the latest such one.
  """
  @spec delete(Project.t(), ApiKey.t(), String.t()) ::
          :ok
          | {:error,
             :not_found
             | {:stored_change_linked, [link()]}
             | {:stored_change_archived_delete, String.t(), pos_integer()}}
  def delete(%Project{} = project, %ApiKey{} = api_key, change_id) do
    Repo.transaction(fn ->
      ChangeRequests.lock_change_id(project.id, change_id)

      with {:ok, change} <- fetch(project, change_id),
           {:links, []} <- {:links, links(project.id, change_id)},
           {:archived, nil} <- {:archived, latest_archived_version(change)} do
        Repo.delete!(change)

        Repo.delete_all(
          from p in PendingPush, where: p.project_id == ^project.id and p.change_id == ^change_id
        )

        ProjectEvents.record(
          project.id,
          nil,
          "change_deleted",
          %{"change_id" => change_id},
          Review.cli_actor(api_key)
        )
      else
        {:error, :not_found} -> Repo.rollback(:not_found)
        {:links, links} -> Repo.rollback({:stored_change_linked, links})
        {:archived, n} -> Repo.rollback({:stored_change_archived_delete, change_id, n})
      end
    end)
    |> case do
      {:ok, _event} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp fetch(%Project{id: project_id}, change_id) when is_binary(change_id) do
    case Repo.get_by(Change, project_id: project_id, change_id: change_id) do
      nil -> {:error, :not_found}
      change -> {:ok, change}
    end
  end

  # One query for the whole page: change id => [%{number, state}] by number.
  defp page_links(_project_id, []), do: %{}

  defp page_links(project_id, changes) do
    ids = Enum.map(changes, & &1.change_id)

    Repo.all(
      from c in ChangeRequest,
        where: c.project_id == ^project_id and c.change_id in ^ids,
        order_by: [c.change_id, c.number],
        select: {c.change_id, %{number: c.number, state: c.state}}
    )
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end

  defp latest_archived_version(%Change{id: id}) do
    Repo.one(
      from v in Version, where: v.stored_change_id == ^id and v.archived, select: max(v.version)
    )
  end

  defp links(project_id, change_id) do
    Repo.all(
      from c in ChangeRequest,
        where: c.project_id == ^project_id and c.change_id == ^change_id,
        order_by: c.number,
        select: %{number: c.number, state: c.state}
    )
  end

  ## Artifacts

  @doc "Serializes pushes, commits and the sweep over one project's artifact objects."
  @spec lock_objects(Ecto.UUID.t()) :: :ok
  def lock_objects(project_id) do
    Repo.query!(
      "SELECT pg_advisory_xact_lock(hashtextextended('stored_change_objects:' || $1, 0))",
      [project_id],
      log: false
    )

    :ok
  end

  @doc "The project's storage cap on distinct artifact bytes."
  @spec artifact_quota_bytes() :: pos_integer()
  def artifact_quota_bytes,
    do:
      Application.get_env(
        :good_flows,
        :stored_change_artifact_quota_bytes,
        @default_artifact_quota_bytes
      )

  defp push_with_artifacts(project, pusher, push, body, body_sha256, checked) do
    shas = push.artifacts |> Enum.map(& &1.sha256) |> Enum.uniq()

    with :ok <- check_sizes(push.artifacts, objects(project.id, shas)),
         :ok <- check_store(),
         {:ok, verified} <- verify_declared(project.id, push.artifacts) do
      Repo.transaction(fn ->
        push_artifacts_locked(project, pusher, push, body, body_sha256, verified, checked)
      end)
      |> case do
        {:ok, {:pending, pending}} -> {:ok, :pending, pending}
        {:ok, {status, version, replaced}} -> {:ok, status, version, replaced}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  defp check_store,
    do: if(ObjectStore.configured?(), do: :ok, else: {:error, :object_store_unconfigured})

  # sha256 => {object, used?}: used while a stored version or an unexpired
  # pending push declares it.
  defp objects(project_id, shas) do
    now = DateTime.utc_now()

    Repo.all(
      from o in Object,
        where: o.project_id == ^project_id and o.sha256 in ^shas,
        select:
          {o,
           fragment(
             "EXISTS (SELECT 1 FROM stored_change_version_artifacts va WHERE va.object_id = ?) OR EXISTS (SELECT 1 FROM stored_change_push_artifacts pa JOIN stored_change_pushes p ON p.id = pa.push_id WHERE pa.object_id = ? AND p.expires_at > ?)",
             o.id,
             o.id,
             ^now
           )}
    )
    |> Map.new(fn {object, used?} -> {object.sha256, {object, used?}} end)
  end

  # A stored or reserved digest keeps the size its first declaration fixed;
  # one nothing uses is neither, whether or not its object is in the store.
  defp check_sizes(artifacts, objects) do
    Enum.find_value(artifacts, :ok, fn artifact ->
      case objects[artifact.sha256] do
        {%Object{size: size}, true} when size != artifact.size ->
          {:error,
           {:artifact_size_mismatch, %{sha256: artifact.sha256, size: size, path: artifact.path}}}

        _other ->
          nil
      end
    end)
  end

  # Checks the store for the declared objects not yet found there, so an
  # object uploaded since an earlier push or commit is not asked for again.
  defp verify_declared(project_id, artifacts) do
    declared =
      Enum.reduce(artifacts, dynamic(false), fn artifact, declared ->
        dynamic([o], ^declared or (o.sha256 == ^artifact.sha256 and o.size == ^artifact.size))
      end)

    Object
    |> where([o], o.project_id == ^project_id and not o.verified)
    |> where(^declared)
    |> Repo.all()
    |> check_objects()
  end

  # Heads `objects` with bounded concurrency within the store time limit.
  # Returns the `{id, object_key}` of each found with its size and SHA-256.
  defp check_objects([]), do: {:ok, []}

  defp check_objects(objects) do
    task =
      Task.async(fn ->
        objects
        |> Task.async_stream(&{&1, check_object(&1)},
          max_concurrency: @store_concurrency,
          timeout: :infinity
        )
        |> Enum.map(fn {:ok, result} -> result end)
      end)

    case Task.yield(task, @store_timeout_ms) || Task.shutdown(task, :brutal_kill) do
      {:ok, results} ->
        if Enum.any?(results, &match?({_object, :unavailable}, &1)),
          do: {:error, :object_store_unavailable},
          else: {:ok, for({object, :ok} <- results, do: {object.id, object.object_key})}

      _timeout ->
        {:error, :object_store_unavailable}
    end
  end

  defp check_object(%Object{} = object),
    do: ObjectStore.check(object.object_key, object.size, object.sha256)

  defp mark_verified([]), do: :ok

  defp mark_verified(found) do
    for {id, object_key} <- found do
      Repo.update_all(from(o in Object, where: o.id == ^id and o.object_key == ^object_key),
        set: [verified: true]
      )
    end

    :ok
  end

  defp push_artifacts_locked(project, pusher, push, body, body_sha256, verified, checked) do
    ChangeRequests.lock_change_id(project.id, push.change_id)
    lock_project(project)
    lock_pusher(pusher)
    lock_objects(project.id)
    mark_verified(verified)

    shas = push.artifacts |> Enum.map(& &1.sha256) |> Enum.uniq()
    objects = objects(project.id, shas)

    with :ok <- check_sizes(push.artifacts, objects),
         :ok <- check_quota(project.id, push.artifacts, objects) do
      :ok
    else
      {:error, reason} -> Repo.rollback(reason)
    end

    missing = Enum.reject(shas, &match?({%Object{verified: true}, true}, objects[&1]))
    {change, latest} = locked_change(project, push.change_id)

    case decide_push(change, latest, push) do
      :duplicate ->
        finish_resent(project, pusher, body_sha256, preload(latest), :duplicate, latest.version)

      {:error, reason} ->
        Repo.rollback(reason)

      :store when missing == [] ->
        result =
          case gate_archive(push, change, checked) do
            {:ok, result} -> result
            {:error, reason} -> Repo.rollback(reason)
          end

        objects = Map.new(objects, fn {sha, {o, _}} -> {sha, o} end)
        {:created, version, replaced} = store(change, latest, pusher, push, result, objects)
        finish_resent(project, pusher, body_sha256, version, :created, replaced)

      :store ->
        {:pending, open_push(project, pusher, push, body, body_sha256, objects, missing)}
    end
  end

  # A resend of a pending push's body that stores or matches a version
  # commits that push with this answer, so a later commit answers with its
  # status, version and replaced version and the change's current state.
  defp finish_resent(project, pusher, body_sha256, version, status, replaced) do
    case resendable_push(project, pusher, body_sha256) do
      nil -> :ok
      pending -> finish(pending, version, Atom.to_string(status), replaced)
    end

    {status, version, replaced}
  end

  defp resendable_push(project, pusher, body_sha256) do
    now = DateTime.utc_now()

    PendingPush
    |> where(
      [p],
      p.project_id == ^project.id and p.body_sha256 == ^body_sha256 and
        p.status == "pending" and p.expires_at > ^now
    )
    |> owned_by(pusher)
    |> limit(1)
    |> lock("FOR UPDATE")
    |> Repo.one()
  end

  # New digests (not used by a stored version or unexpired pending push)
  # may not bring the project's distinct artifact bytes over the cap.
  defp check_quota(project_id, artifacts, objects) do
    new_bytes =
      artifacts
      |> Enum.uniq_by(& &1.sha256)
      |> Enum.reject(&match?({_object, true}, objects[&1.sha256]))
      |> Enum.map(& &1.size)
      |> Enum.sum()

    cap = artifact_quota_bytes()

    if new_bytes > 0 and used_bytes(project_id) + new_bytes > cap,
      do: {:error, {:artifact_quota_exceeded, cap}},
      else: :ok
  end

  defp used_bytes(project_id) do
    %{rows: [[bytes]]} =
      Repo.query!(
        """
        SELECT COALESCE(sum(o.size), 0)::bigint FROM stored_change_objects o
        WHERE o.project_id = $1 AND (
          EXISTS (SELECT 1 FROM stored_change_version_artifacts va WHERE va.object_id = o.id)
          OR EXISTS (SELECT 1 FROM stored_change_push_artifacts pa
                     JOIN stored_change_pushes p ON p.id = pa.push_id
                     WHERE pa.object_id = o.id AND p.expires_at > $2))
        """,
        [Ecto.UUID.dump!(project_id), DateTime.utc_now()],
        log: false
      )

    bytes
  end

  defp open_push(project, pusher, push, body, body_sha256, objects, missing) do
    objects = reserve_objects(project.id, push.artifacts, objects)

    expires_at =
      DateTime.add(DateTime.utc_now(), Caches.setting(:cache_reservation_ttl_seconds), :second)

    pending =
      case resendable_push(project, pusher, body_sha256) do
        %PendingPush{} = reused ->
          reused |> Ecto.Changeset.change(expires_at: expires_at) |> Repo.update!()

        nil ->
          pending =
            Repo.insert!(
              struct!(
                %PendingPush{
                  project_id: project.id,
                  change_id: push.change_id,
                  body_sha256: body_sha256,
                  body: body,
                  status: "pending",
                  expires_at: expires_at
                },
                owner(pusher)
              ),
              log: false
            )

          Repo.insert_all(
            "stored_change_push_artifacts",
            Enum.map(push.artifacts, fn artifact ->
              %{
                push_id: Ecto.UUID.dump!(pending.id),
                path: artifact.path,
                object_id: Ecto.UUID.dump!(objects[artifact.sha256].id)
              }
            end)
          )

          pending
      end

    paths = Enum.group_by(push.artifacts, & &1.sha256, & &1.path)
    uploads = presign(Enum.map(missing, &objects[&1]), paths)
    %{push_id: pending.id, expires_at: pending.expires_at, uploads: uploads}
  end

  # Creates the object row of each new digest; an existing row nothing uses
  # takes this push's size and content type. One whose object is in the
  # store, or whose last upload URL is still valid, moves to a new object
  # key when its size or type differs and queues the old object's deletion,
  # so neither a stale object nor a late upload is served with the new type.
  defp reserve_objects(project_id, artifacts, objects) do
    artifacts
    |> Enum.uniq_by(& &1.sha256)
    |> Map.new(fn artifact ->
      object =
        case objects[artifact.sha256] do
          nil ->
            id = Ecto.UUID.generate()

            Repo.insert!(%Object{
              id: id,
              project_id: project_id,
              sha256: artifact.sha256,
              size: artifact.size,
              content_type: artifact.content_type,
              object_key: Object.object_key(project_id, id)
            })

          {%Object{} = object, false}
          when object.size != artifact.size or object.content_type != artifact.content_type ->
            retake(object, artifact)

          {object, _used?} ->
            object
        end

      {artifact.sha256, object}
    end)
  end

  defp retake(%Object{} = object, artifact) do
    if object.verified or upload_live?(object) do
      rekey(object, artifact)
    else
      object
      |> Ecto.Changeset.change(size: artifact.size, content_type: artifact.content_type)
      |> Repo.update!()
    end
  end

  defp upload_live?(%Object{upload_expires_at: nil}), do: false

  defp upload_live?(%Object{upload_expires_at: expires_at}),
    do: DateTime.after?(expires_at, DateTime.utc_now())

  defp rekey(%Object{} = object, artifact) do
    Repo.query!(
      """
      INSERT INTO cache_object_deletions (object_key, inserted_at, delete_after)
      VALUES ($1, timezone('UTC', now()),
              GREATEST(timezone('UTC', now()), COALESCE($2, timezone('UTC', now()))))
      ON CONFLICT DO NOTHING
      """,
      [object.object_key, object.upload_expires_at]
    )

    object
    |> Ecto.Changeset.change(
      size: artifact.size,
      content_type: artifact.content_type,
      verified: false,
      object_key: Object.object_key(object.project_id, Ecto.UUID.generate())
    )
    |> Repo.update!()
  end

  # Signs each upload, then records an `upload_expires_at` no earlier than
  # the URL's expiry (the deletion queue waits for it).
  defp presign(objects, paths) do
    ttl = Caches.setting(:cache_upload_url_ttl_seconds)

    uploads =
      Enum.map(objects, fn object ->
        {url, headers} =
          ObjectStore.presign_put(object.object_key, %{
            size: object.size,
            sha256: object.sha256,
            content_type: object.content_type,
            expires_in: ttl
          })

        %{
          sha256: object.sha256,
          paths: Enum.sort(paths[object.sha256]),
          url: url,
          headers: headers
        }
      end)

    ids = Enum.map(objects, & &1.id)
    expires_at = DateTime.add(DateTime.utc_now(), ttl, :second)
    Repo.update_all(from(o in Object, where: o.id in ^ids), set: [upload_expires_at: expires_at])
    Enum.sort_by(uploads, & &1.sha256)
  end

  @doc """
  Commits pending push `push_id` of the owner that made it (`by`, the
  `sk_` key, or for a dashboard save the saving member's
  `GoodFlows.Review.dashboard_actor/1`), answering as a
  push does: `{:ok, :created | :duplicate, version, replaced}`. A push
  already committed answers with its first successful commit's status,
  version and replaced version, the version carrying the change's current
  state and approved version, and stores nothing new. Errors:
  `:not_found` (unknown, expired or ended push, another key's or
  member's, every key's commit of a dashboard save's push, or a dashboard
  save whose membership is gone, checked again under the commit's locks),
  `{:uploads_missing, paths}` (the push stays committable),
  a `t:push_conflict/0` (the push ends), `{:invalid_body, errors}` for an
  archive push whose type is not the approved version's or whose
  `qa-scenarios.md` does not only add scenarios to the approved version's,
  `:object_store_unconfigured` and `:object_store_unavailable`.
  """
  @spec commit(Project.t(), ApiKey.t() | Review.actor(), String.t()) ::
          {:ok, :created | :duplicate, Version.t(), pos_integer() | nil}
          | {:error,
             :not_found
             | push_conflict()
             | {:invalid_body, DocumentErrors.errors()}
             | artifact_error()}
  def commit(%Project{} = project, by, push_id) do
    pusher = pusher(by)

    with {:ok, pending} <- fetch_push(project, pusher, push_id) do
      case pending.status do
        "committed" -> {:ok, committed(pending)}
        "pending" -> commit_pending(project, pusher, pending)
      end
      |> case do
        {:ok, {status, version, replaced}} -> {:ok, status, version, replaced}
        other -> other
      end
    end
  end

  defp fetch_push(project, pusher, push_id) do
    with true <- RunValidator.canonical_uuid?(push_id),
         %PendingPush{} = pending <-
           PendingPush
           |> where([p], p.id == ^push_id and p.project_id == ^project.id)
           |> owned_by(pusher)
           |> Repo.one(),
         true <- DateTime.after?(pending.expires_at, DateTime.utc_now()) do
      {:ok, pending}
    else
      _other -> {:error, :not_found}
    end
  end

  defp committed(%PendingPush{} = pending) do
    version =
      Version
      |> Repo.get!(pending.result_version_id)
      |> Repo.preload(:stored_change)
      |> preload()

    status = if pending.result_status == "duplicate", do: :duplicate, else: :created
    {status, version, pending.result_replaced}
  end

  defp push_objects(pending_id) do
    Repo.all(
      from a in "stored_change_push_artifacts",
        join: o in Object,
        on: o.id == a.object_id,
        where: a.push_id == type(^pending_id, :binary_id),
        select: {a.path, o}
    )
  end

  defp commit_pending(project, pusher, pending) do
    artifacts = push_objects(pending.id)

    with :ok <- check_store(),
         {:ok, found} <-
           artifacts
           |> Enum.map(&elem(&1, 1))
           |> Enum.reject(& &1.verified)
           |> Enum.uniq_by(& &1.id)
           |> check_objects() do
      mark_verified(found)
      found_ids = MapSet.new(found, &elem(&1, 0))

      missing =
        for {path, object} <- artifacts,
            not object.verified and not MapSet.member?(found_ids, object.id),
            do: path

      if missing == [],
        do: commit_validated(project, pusher, pending),
        else: {:error, {:uploads_missing, Enum.sort(missing)}}
    end
  end

  # A pending push is validated at commit, outside the locks, against the
  # snapshot current then.
  defp commit_validated(project, pusher, pending) do
    {:ok, push} = Push.validate(pending.body, pending.change_id)

    case fetch(project, pending.change_id) do
      {:ok, change} ->
        with_push_check(project, change, push, &store_commit(project, pusher, pending, &1))

      {:error, :not_found} ->
        store_commit(project, pusher, pending, {:unfinished, Validation.unfinished(nil)})
    end
  end

  defp store_commit(project, pusher, pending, checked) do
    Repo.transaction(fn -> commit_locked(project, pusher, pending, checked) end)
    |> case do
      {:ok, {:ended, reason}} -> {:error, reason}
      {:ok, {:committed, again}} -> {:ok, committed(again)}
      {:ok, result} -> {:ok, result}
      {:error, reason} -> {:error, reason}
    end
  end

  defp commit_locked(project, pusher, pending, checked) do
    ChangeRequests.lock_change_id(project.id, pending.change_id)
    lock_project(project)
    lock_pusher(pusher)
    lock_objects(project.id)
    now = DateTime.utc_now()

    case Repo.one(from p in PendingPush, where: p.id == ^pending.id, lock: "FOR UPDATE") do
      %PendingPush{status: "committed"} = again ->
        {:committed, again}

      %PendingPush{status: "pending"} = pending ->
        if not DateTime.after?(pending.expires_at, now), do: Repo.rollback(:not_found)
        commit_checked(project, pusher, pending, checked)

      nil ->
        Repo.rollback(:not_found)
    end
  end

  defp commit_checked(project, pusher, pending, checked) do
    artifacts = push_objects(pending.id)

    case for({path, %Object{verified: false}} <- artifacts, do: path) do
      [] -> :ok
      missing -> Repo.rollback({:uploads_missing, Enum.sort(missing)})
    end

    {:ok, push} = Push.validate(pending.body, pending.change_id)
    objects = Map.new(artifacts, fn {_path, object} -> {object.sha256, object} end)
    {change, latest} = locked_change(project, push.change_id)

    case decide_push(change, latest, push) do
      :duplicate ->
        finish(pending, latest, "duplicate", latest.version)
        {:duplicate, preload(latest), latest.version}

      {:error, {:invalid_body, _errors} = reason} ->
        Repo.rollback(reason)

      {:error, reason} ->
        Repo.delete!(pending)
        {:ended, reason}

      :store ->
        commit_store({change, latest}, pusher, pending, push, objects, checked)
    end
  end

  # Stores a pending push at commit once the archive gate passes it; an
  # invalid archive push ends the pending push, and an unfinished
  # validation leaves it committable.
  defp commit_store({change, latest}, pusher, pending, push, objects, checked) do
    case gate_archive(push, change, checked) do
      {:ok, result} ->
        {:created, version, replaced} = store(change, latest, pusher, push, result, objects)
        finish(pending, version, "created", replaced)
        {:created, version, replaced}

      {:error, reason} when reason in [:validation_unfinished, :push_unchecked] ->
        Repo.rollback(reason)

      {:error, reason} ->
        Repo.delete!(pending)
        {:ended, reason}
    end
  end

  defp finish(pending, version, status, replaced) do
    pending
    |> Ecto.Changeset.change(
      status: "committed",
      result_version_id: version.id,
      result_status: status,
      result_replaced: replaced
    )
    |> Repo.update!()
  end

  @doc """
  The object of artifact `path` (with its leading `artifacts/`) of version
  `number` of the stored change `change_id`: `:not_found`,
  `:version_not_found` or `:artifact_not_found` otherwise.
  """
  @spec get_artifact(Project.t(), String.t(), pos_integer(), String.t()) ::
          {:ok, Object.t()} | {:error, :not_found | :version_not_found | :artifact_not_found}
  def get_artifact(%Project{} = project, change_id, number, path) do
    with {:ok, version} <- get_version(project, change_id, number) do
      case Enum.find(version.artifacts, &(&1.path == path)) do
        nil -> {:error, :artifact_not_found}
        artifact -> {:ok, artifact.object}
      end
    end
  end

  @doc """
  The project's verified artifact objects with the SHA-256 digests
  `shas`, by digest. The change editor previews a cited artifact the
  project already stores through `download_url/1` of its object.
  """
  @spec verified_objects(Project.t(), [String.t()]) :: %{String.t() => Object.t()}
  def verified_objects(_project, []), do: %{}

  def verified_objects(%Project{id: project_id}, shas) do
    Object
    |> where([o], o.project_id == ^project_id and o.verified and o.sha256 in ^shas)
    |> Repo.all()
    |> Map.new(&{&1.sha256, &1})
  end

  @doc """
  Presigns a download of an artifact object, valid for `download_ttl/0`
  seconds; the store serves its content type. With `attachment: true`
  the store serves it as an `application/octet-stream` attachment, so a
  browser saves it instead of rendering it.
  """
  @spec download_url(Object.t(), keyword()) :: String.t()
  def download_url(%Object{object_key: object_key}, opts \\ []) do
    query =
      if opts[:attachment],
        do: [
          {"response-content-disposition", "attachment"},
          {"response-content-type", "application/octet-stream"}
        ],
        else: []

    ObjectStore.presign_get(object_key, %{expires_in: download_ttl(), query: query})
  end

  @doc "How many seconds a presigned artifact download stays valid."
  @spec download_ttl() :: pos_integer()
  def download_ttl, do: Caches.setting(:cache_download_url_ttl_seconds)
end
