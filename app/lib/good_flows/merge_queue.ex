defmodule GoodFlows.MergeQueue do
  @moduledoc """
  The merge line ahead of each merge slot (the `merge-coordination`
  capability): change requests wait in arrival order per project and
  target branch, each bound to the head it joined at, and only the first
  eligible one gets the next turn.

  `join/2` adds the change request's entry (`waiting`), `status/1` and
  `list/1` read entries, and `leave/1` removes one. An entry becomes
  `ready` when the slot is free and it is first (`advance/3`); its turn
  lasts until `claim_by`, five minutes after promotion. While a line
  exists only its `ready` change request can acquire the slot
  (`turn/3`, called by `GoodFlows.MergeLeases.acquire/3`), and its entry
  becomes `claimed` in the acquire's transaction (`claim!/2`). An entry is
  removed when it leaves, closes, merges, moves back to draft, gets a new
  head, is retargeted, loses acquisition eligibility (checked by every
  verdict recompute, `recomputed/3`, and by the sweep) or misses its turn.

  Every promotion goes through `promote/3` and every removal through
  `remove/5`, inside the transaction that changes the entry and under its
  change request's row lock. Each records its event there, so it commits
  with the transition: `merge_queue_ready` (`entry_id`, `head`,
  `target_branch`, `claim_by`; server-made, `actor` null) and
  `merge_queue_removed` (`entry_id`, `head`, `target_branch`, `reason`;
  `actor` is the request that removed it, null for the advance and the
  sweep). A claim (`claim!/2`) records neither. A lease that ends or an entry that is
  removed writes a `merge_queue_advances` row in the same transaction
  (`schedule/2`); the caller runs `run_scheduled/0` after it commits, and
  the expiry sweep (`sweep/1`, every 30 seconds) handles any row left
  behind and removes entries that lost eligibility.

  Lock order: the slot advisory lock of `GoodFlows.MergeLeases`, change
  request rows in `number` order, entry rows, then events. Advance rows
  have no unique key, so writing one never waits, wherever it happens
  relative to the event feed lock. An advance never runs inside another
  transaction, because a release already holds change request rows and
  cannot take the slot lock after them.

  While the project is archived the line stands still: an advance (and so
  the sweep) and `recomputed/3` promote and remove nothing, and turns do
  not expire. Unarchiving renews each turn that was open at the archive
  (`renew_turns/2`) and advances the lines (`resume/1`).

  Eligibility (`GoodFlows.MergeLeases.eligible_state/1`) is the verdict an
  acquire would check: recomputed without the retained resolution and
  without a lease, then rolled back, so the resolution keeps applying
  until an acquire succeeds.
  """
  import Ecto.Query

  require Logger

  alias GoodFlows.Accounts.ApiKey
  alias GoodFlows.ChangeRequests.{ChangeRequest, Params}
  alias GoodFlows.MergeLeases
  alias GoodFlows.MergeQueue.Entry
  alias GoodFlows.ProjectEvents
  alias GoodFlows.ProjectEvents.Listener
  alias GoodFlows.Projects
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.Review

  @claim_seconds 300
  @current ~w(waiting ready)
  @scheduled {__MODULE__, :scheduled}

  @typedoc "An entry as the API shows it."
  @type view :: %{
          entry_id: Ecto.UUID.t(),
          change_request: pos_integer(),
          head: String.t(),
          target_branch: String.t(),
          position: pos_integer(),
          state: String.t(),
          claim_by: DateTime.t() | nil
        }

  @typedoc "A `409` with its `error` value and extra fields."
  @type conflict :: {:coded_conflict, String.t(), map()}

  @doc "How long a `ready` entry keeps its turn, in seconds."
  @spec claim_seconds() :: pos_integer()
  def claim_seconds, do: @claim_seconds

  @doc """
  Adds `change_request` to the line of its target branch from a body of
  exactly `head` and `target_branch`. The change request must be `open`
  (`not_open`), at `head` (`stale_head`), on
  `target_branch` (`target_changed`), hold no live lease
  (`already_leased`) and be eligible to acquire (`not_mergeable` with the
  verdict `state`, after its current entry is removed as `ineligible` and
  that removal commits). Its current entry is returned unchanged
  (`:existing`); an entry whose turn expired is removed first, and the
  new one goes to the back. After the join commits the line advances, so
  a change request that joins first while the slot is free comes back
  `ready`. Returns `{:ok, :created | :existing, view}`.
  """
  @spec join(ChangeRequest.t(), ApiKey.t(), term()) ::
          {:ok, :created | :existing, view()} | {:error, {:invalid_body, map()} | conflict()}
  def join(%ChangeRequest{} = change_request, %ApiKey{} = api_key, body) do
    with {:ok, attrs} <- Params.join(body),
         actor = Review.cli_actor(api_key),
         {:ok, {status, entry}} <-
           Repo.transaction(fn -> join_locked(change_request, attrs, actor) end) do
      run_scheduled()

      case status do
        :refused ->
          {:error, entry}

        status ->
          advance(change_request.project_id, attrs.target_branch)
          {:ok, status, current_view(entry)}
      end
    end
  end

  # The entry the join made or found, as it is now; one that ended since
  # (claimed or removed) is shown as the join saw it.
  defp current_view(%Entry{id: id} = entry) do
    now = DateTime.utc_now()

    case Repo.get(Entry, id) do
      %Entry{} = fresh -> if visible?(fresh, now), do: view(fresh, now), else: view(entry, now)
      nil -> view(entry, now)
    end
  end

  defp join_locked(change_request, attrs, actor) do
    MergeLeases.lock_slot(change_request.project_id, attrs.target_branch)
    change_request = lock(change_request)
    now = DateTime.utc_now()

    cond do
      change_request.state != "open" ->
        Repo.rollback({:coded_conflict, "not_open", %{}})

      change_request.head != attrs.head ->
        Repo.rollback({:coded_conflict, "stale_head", %{}})

      change_request.target_branch != attrs.target_branch ->
        Repo.rollback({:coded_conflict, "target_changed", %{}})

      MergeLeases.held(change_request, now) != nil ->
        Repo.rollback({:coded_conflict, "already_leased", %{}})

      true ->
        case MergeLeases.eligible_state(change_request) do
          "mergeable" -> rejoin(lock_current(change_request), change_request, actor, now)
          state -> refuse_ineligible(change_request, state, actor)
        end
    end
  end

  # A join that finds the change request ineligible removes its current
  # entry (`ineligible`) and commits that before answering `not_mergeable`,
  # so a verdict that recovers later does not keep its place.
  defp refuse_ineligible(change_request, state, actor) do
    remove_current(change_request, "ineligible", actor)
    {:refused, {:coded_conflict, "not_mergeable", %{state: state}}}
  end

  # The current entry stays; one whose turn expired makes way for a new
  # one at the back.
  defp rejoin(nil, change_request, _actor, now), do: insert(change_request, now)

  defp rejoin(%Entry{} = entry, change_request, actor, now) do
    if visible?(entry, now) do
      {:existing, entry}
    else
      remove(entry, change_request, "claim_expired", actor, now)
      insert(change_request, now)
    end
  end

  # A join records no event, so it tells the project's open pages itself:
  # Postgres delivers the notification only when the join commits.
  defp insert(change_request, now) do
    entry =
      Repo.insert!(%Entry{
        project_id: change_request.project_id,
        change_request_id: change_request.id,
        target_branch: change_request.target_branch,
        head: change_request.head,
        state: "waiting",
        joined_at: now
      })

    Repo.query!("SELECT pg_notify($1, $2)", [Listener.queue_channel(), entry.project_id],
      log: false
    )

    {:created, entry}
  end

  @doc """
  The PubSub topic of `project_id`'s queue. After a join commits, every
  node's `GoodFlows.ProjectEvents.Listener` broadcasts
  `{:merge_queue_changed, project_id}` on it. Promotions, removals and
  lease changes record project events instead (`GoodFlows.ProjectEvents.topic/1`).
  """
  @spec topic(Ecto.UUID.t()) :: String.t()
  def topic(project_id), do: "merge_queue:" <> project_id

  @doc """
  The project's slots for the dashboard, by target branch: each target
  with a live lease or a current entry, its `holder` (the leased change
  request's `number` and `title`, and `expires_at`) or nil, and its
  `entries` as `list/2` gives them, each with the change request's
  `title`.
  """
  @spec lines(Project.t(), DateTime.t()) :: [
          %{
            target_branch: String.t(),
            holder: %{number: pos_integer(), title: String.t(), expires_at: DateTime.t()} | nil,
            entries: [map()]
          }
        ]
  def lines(%Project{id: project_id} = project, now \\ DateTime.utc_now()) do
    holders =
      Repo.all(
        from l in MergeLeases.Lease,
          join: c in ChangeRequest,
          on: c.id == l.change_request_id,
          where: l.project_id == ^project_id and l.state == "active" and l.expires_at > ^now,
          select: {l.target_branch, %{number: c.number, title: c.title, expires_at: l.expires_at}}
      )
      |> Map.new()

    entries = list(project, now)
    numbers = Enum.map(entries, & &1.change_request)

    titles =
      Repo.all(
        from c in ChangeRequest,
          where: c.project_id == ^project_id and c.number in ^numbers,
          select: {c.number, c.title}
      )
      |> Map.new()

    by_branch = Enum.group_by(entries, & &1.target_branch)

    (Map.keys(holders) ++ Map.keys(by_branch))
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.map(fn branch ->
      %{
        target_branch: branch,
        holder: holders[branch],
        entries:
          for(
            entry <- Map.get(by_branch, branch, []),
            do: Map.put(entry, :title, titles[entry.change_request])
          )
      }
    end)
  end

  @doc """
  The change request's current entry, or nil. A `ready` entry at or past
  `claim_by` is nil even before the sweep removes it, unless its project
  is archived and the turn was still open at the archive.
  """
  @spec status(ChangeRequest.t(), DateTime.t()) :: view() | nil
  def status(%ChangeRequest{id: id}, now \\ DateTime.utc_now()) do
    case Repo.one(from e in visible(now), where: e.change_request_id == ^id) do
      %Entry{} = entry -> view(entry, now)
      nil -> nil
    end
  end

  @doc """
  The current entries of `project`, by target branch and in arrival order
  within each, with one-based positions. Entries whose turn expired are
  left out; while the project is archived, a turn that was still open at
  the archive is kept.
  """
  @spec list(Project.t(), DateTime.t()) :: [view()]
  def list(%Project{id: project_id}, now \\ DateTime.utc_now()) do
    from(e in visible(now),
      join: c in ChangeRequest,
      on: c.id == e.change_request_id,
      where: e.project_id == ^project_id,
      order_by: [e.target_branch, e.joined_at, e.id],
      select: {e, c.number}
    )
    |> Repo.all()
    |> Enum.chunk_by(fn {entry, _number} -> entry.target_branch end)
    |> Enum.flat_map(fn line ->
      line
      |> Enum.with_index(1)
      |> Enum.map(fn {{entry, number}, position} -> to_view(entry, number, position) end)
    end)
  end

  @doc """
  Removes the change request's current entry (`left`, or `claim_expired`
  for a turn that already expired), with `api_key` as the removal's
  actor. Leaving without an entry is `:ok`. A lease the change request
  holds stays.
  """
  @spec leave(ChangeRequest.t(), ApiKey.t()) :: :ok
  def leave(%ChangeRequest{} = change_request, %ApiKey{} = api_key) do
    actor = Review.cli_actor(api_key)

    {:ok, :ok} =
      Repo.transaction(fn ->
        change_request = lock(change_request)
        remove_current(change_request, "left", actor)
      end)

    run_scheduled()
  end

  @doc """
  Inside the caller's transaction, after it locked `change_request`'s row:
  removes its current entry with `reason` (`claim_expired` instead for a
  turn that already expired) and records `merge_queue_removed` by `actor`
  (`t:GoodFlows.Review.actor/0`, or nil). It takes the event feed lock, so
  the caller must lock no change request row after it.
  """
  @spec remove_current(ChangeRequest.t(), String.t(), Review.actor() | nil) :: :ok
  def remove_current(%ChangeRequest{} = change_request, reason, actor) do
    now = DateTime.utc_now()

    case lock_current(change_request) do
      %Entry{} = entry ->
        reason = if visible?(entry, now), do: reason, else: "claim_expired"
        remove(entry, change_request, reason, actor, now)

      nil ->
        :ok
    end
  end

  @doc """
  Inside `GoodFlows.ChangeRequests.recompute/3`, after it stored the
  verdict `state` of `change_request`, whose row the caller locked:
  removes the change request's current entry with reason `ineligible`
  (`actor` null) when it lost acquisition eligibility, so a verdict that
  recovers before the next sweep does not keep its place. With no
  applying `resolution` the stored verdict is the one an acquire checks;
  with one, `GoodFlows.MergeLeases.eligible_state/1` decides. Every
  caller whose transaction recomputes runs `run_scheduled/0` after it
  commits, so the line advances then; the sweep still checks every entry.
  """
  @spec recomputed(ChangeRequest.t(), String.t(), MergeLeases.Resolution.t() | nil) :: :ok
  def recomputed(%ChangeRequest{state: "open"} = change_request, state, resolution)
      when state != "mergeable" do
    if current?(change_request) and not Projects.archived_id?(change_request.project_id) and
         (resolution == nil or not eligible?(change_request)),
       do: remove_current(change_request, "ineligible", nil),
       else: :ok
  end

  def recomputed(%ChangeRequest{}, _state, _resolution), do: :ok

  defp current?(%ChangeRequest{id: id}),
    do: Repo.exists?(from e in Entry, where: e.change_request_id == ^id and e.state in @current)

  @doc """
  Inside an acquire's transaction, after it took the slot lock and locked
  the change request: who may take the free slot. With no line and no
  `queue_entry`, `:free`. When the change request holds the `ready` turn
  at its head (and `queue_entry`, when given, is that entry's ID), the
  entry, for `claim!/2`. Otherwise it rolls back with
  `stale_queue_entry` when `queue_entry` was given, else `slot_taken`
  with `next_change_request` (the first in line) and the caller's
  `position` when it is in line.
  """
  @spec turn(ChangeRequest.t(), String.t() | nil, DateTime.t()) :: :free | Entry.t()
  def turn(%ChangeRequest{} = change_request, queue_entry, now) do
    line = line(change_request, now)
    first = List.first(line)

    cond do
      line == [] and is_nil(queue_entry) ->
        :free

      own_turn?(first, change_request) and queue_entry in [nil, elem(first, 0).id] ->
        elem(first, 0)

      is_binary(queue_entry) ->
        Repo.rollback(stale_queue_entry())

      true ->
        Repo.rollback({:coded_conflict, "slot_taken", behind(line, change_request)})
    end
  end

  @doc """
  The extra fields of the `slot_taken` a change request gets from its
  slot's line as read at `now`, outside any lock: `next_change_request`
  and the caller's `position` when it is in line, or none for an empty
  line.
  """
  @spec line_conflict(ChangeRequest.t(), DateTime.t()) :: map()
  def line_conflict(%ChangeRequest{} = change_request, now) do
    case line(change_request, now) do
      [] -> %{}
      line -> behind(line, change_request)
    end
  end

  defp line(change_request, now) do
    Repo.all(
      from e in visible(now),
        join: c in ChangeRequest,
        on: c.id == e.change_request_id,
        where:
          e.project_id == ^change_request.project_id and
            e.target_branch == ^change_request.target_branch,
        order_by: [e.joined_at, e.id],
        select: {e, c.number}
    )
  end

  defp own_turn?({%Entry{state: "ready"} = entry, _number}, change_request),
    do: entry.change_request_id == change_request.id and entry.head == change_request.head

  defp own_turn?(_first, _change_request), do: false

  defp behind([{_first, number} | _rest] = line, change_request) do
    case Enum.find_index(line, fn {entry, _n} -> entry.change_request_id == change_request.id end) do
      nil -> %{next_change_request: number}
      index -> %{next_change_request: number, position: index + 1}
    end
  end

  @doc "The `409` of an acquire whose `queue_entry` names no current turn."
  @spec stale_queue_entry() :: conflict()
  def stale_queue_entry, do: {:coded_conflict, "stale_queue_entry", %{}}

  @doc """
  Inside the acquire's transaction, just before the lease is inserted:
  marks the winner's `ready` entry `claimed`. It is not a removal. Rolls
  back with `stale_queue_entry` when the turn ended meanwhile, judged by
  the clock read here, after the acquire's locks and verdict recompute.
  """
  @spec claim!(Entry.t()) :: :ok
  def claim!(%Entry{id: id}) do
    now = DateTime.utc_now()

    query =
      from e in Entry,
        where: e.id == ^id and e.state == "ready" and e.claim_by > ^now

    case Repo.update_all(query, set: [state: "claimed", ended_at: now]) do
      {1, _} -> :ok
      {0, _} -> Repo.rollback(stale_queue_entry())
    end
  end

  @doc """
  Inside the caller's transaction: writes the durable request to advance
  the line of `project_id` and `branch`, and remembers it for
  `run_scheduled/0` after the commit.
  """
  @spec schedule(Ecto.UUID.t(), String.t()) :: :ok
  def schedule(project_id, branch) do
    Repo.insert_all("merge_queue_advances", [
      %{
        project_id: Ecto.UUID.dump!(project_id),
        target_branch: branch,
        inserted_at: DateTime.utc_now()
      }
    ])

    Process.put(
      @scheduled,
      MapSet.put(Process.get(@scheduled, MapSet.new()), {project_id, branch})
    )

    :ok
  end

  @doc """
  Advances the lines `schedule/2` remembered in this process. Outside a
  transaction only; inside one it leaves them for a later call or the
  sweep. An advance that fails is logged, not raised: the write before it
  committed, and the sweep advances the line from its advance row.
  """
  @spec run_scheduled() :: :ok
  def run_scheduled do
    if Repo.in_transaction?() do
      :ok
    else
      slots = Process.delete(@scheduled) || MapSet.new()
      Enum.each(slots, fn {project_id, branch} -> safe_advance(project_id, branch, []) end)
    end
  end

  # The write before it committed, and the sweep advances a line whose
  # advance row stayed, so an advance that fails is logged, not raised.
  defp safe_advance(project_id, branch, opts) do
    advance(project_id, branch, opts)
  rescue
    error ->
      Logger.error(
        "merge queue advance of #{project_id} #{branch} failed: " <>
          Exception.format(:error, error, __STACKTRACE__)
      )

      :error
  end

  @doc """
  Advances the line of `project_id` and `branch` in its own transaction:
  removes entries that closed, merged, moved to draft, changed head or
  target, or missed their turn, and, when no live lease holds the slot
  and no entry is `ready`, promotes the first waiting entry that is
  eligible, removing each ineligible one before it. With `check_all:
  true` (the sweep) every entry's eligibility is checked. Deletes the
  slot's advance row. Must not run inside another transaction.
  """
  @spec advance(Ecto.UUID.t(), String.t(), keyword()) :: :ok
  def advance(project_id, branch, opts \\ []) do
    if Repo.in_transaction?(),
      do: raise(ArgumentError, "advance/3 must run outside a transaction")

    {:ok, :ok} =
      Repo.transaction(fn ->
        advance_locked(project_id, branch, Keyword.get(opts, :check_all, false))
      end)

    case Process.get(@scheduled) do
      nil -> :ok
      slots -> Process.put(@scheduled, MapSet.delete(slots, {project_id, branch}))
    end

    :ok
  end

  # An archived project's line stands still (`lock_archive/1`): nothing is
  # promoted or removed, and its advance row stays for `resume/1`.
  defp advance_locked(project_id, branch, check_all?) do
    MergeLeases.lock_slot(project_id, branch)
    lock_archive_shared(project_id)

    if Projects.archived_id?(project_id),
      do: :ok,
      else: advance_unarchived(project_id, branch, check_all?)
  end

  defp advance_unarchived(project_id, branch, check_all?) do
    now = DateTime.utc_now()

    ids =
      Repo.all(
        from e in Entry,
          where:
            e.project_id == ^project_id and e.target_branch == ^branch and e.state in @current,
          select: e.change_request_id
      )

    locked = MergeLeases.lock_change_requests(ids)

    entries =
      Repo.all(
        from e in Entry,
          where:
            e.project_id == ^project_id and e.target_branch == ^branch and e.state in @current and
              e.change_request_id in ^Map.keys(locked),
          order_by: [e.joined_at, e.id],
          lock: "FOR UPDATE"
      )

    turn = if MergeLeases.slot_holder(project_id, branch, now), do: :closed, else: :open
    walk(entries, locked, turn, check_all?, now)

    Repo.delete_all(
      from a in "merge_queue_advances",
        where: a.project_id == type(^project_id, :binary_id) and a.target_branch == ^branch
    )

    :ok
  end

  defp walk([], _locked, _turn, _check_all?, _now), do: :ok

  defp walk([entry | rest], locked, turn, check_all?, now) do
    change_request = Map.fetch!(locked, entry.change_request_id)

    turn =
      case stale_reason(entry, change_request, now) do
        nil ->
          step(entry, change_request, turn, check_all?, now)

        reason ->
          remove(entry, change_request, reason, nil, now)
          turn
      end

    walk(rest, locked, turn, check_all?, now)
  end

  # A valid entry: a `ready` one holds the turn; while the turn is open
  # the first eligible waiting one gets it; an entry whose eligibility is
  # checked and fails is removed. The result says whether the turn is
  # still open for the entries behind it.
  defp step(entry, change_request, turn, check_all?, now) do
    checked? = check_all? or (entry.state == "waiting" and turn == :open)

    cond do
      checked? and not eligible?(change_request) ->
        remove(entry, change_request, "ineligible", nil, now)
        turn

      entry.state == "waiting" and turn == :open ->
        promote(entry, change_request, now)
        :closed

      true ->
        :closed
    end
  end

  defp eligible?(change_request), do: MergeLeases.eligible_state(change_request) == "mergeable"

  defp stale_reason(entry, change_request, now) do
    cond do
      change_request.state == "closed" -> "closed"
      change_request.state == "merged" -> "merged"
      change_request.state != "open" -> "ineligible"
      change_request.head != entry.head -> "head_changed"
      change_request.target_branch != entry.target_branch -> "retargeted"
      not visible?(entry, now) -> "claim_expired"
      true -> nil
    end
  end

  # The one place an entry becomes `ready`, inside the advance's
  # transaction under the slot lock and its change request's row lock.
  # Its server-made `merge_queue_ready` commits with it.
  defp promote(%Entry{id: id} = entry, change_request, now) do
    claim_by = DateTime.add(now, @claim_seconds, :second)

    {1, _} =
      Repo.update_all(
        from(e in Entry, where: e.id == ^id and e.state == "waiting"),
        set: [state: "ready", promoted_at: now, claim_by: claim_by]
      )

    record(
      entry,
      change_request,
      "merge_queue_ready",
      %{"claim_by" => DateTime.to_iso8601(claim_by)},
      nil
    )
  end

  # The one place an entry is removed, inside the transaction that holds
  # its change request's row lock. It records `merge_queue_removed` and
  # schedules the line to advance.
  defp remove(%Entry{id: id} = entry, change_request, reason, actor, now)
       when is_binary(reason) do
    {1, _} =
      Repo.update_all(
        from(e in Entry, where: e.id == ^id and e.state in @current),
        set: [state: "removed", removal_reason: reason, ended_at: now]
      )

    schedule(entry.project_id, entry.target_branch)
    record(entry, change_request, "merge_queue_removed", %{"reason" => reason}, actor)
  end

  defp record(entry, change_request, type, extra, actor) do
    data =
      Map.merge(
        %{"entry_id" => entry.id, "head" => entry.head, "target_branch" => entry.target_branch},
        extra
      )

    ProjectEvents.record(entry.project_id, change_request.number, type, data, actor)
    :ok
  end

  @doc """
  The expiry sweep: advances every line with an entry or an advance row,
  checking the eligibility of every entry. A line whose advance fails is
  logged and left for the next sweep. Returns how many lines it advanced.
  """
  @spec sweep() :: non_neg_integer()
  def sweep do
    with_entries =
      Repo.all(
        from e in Entry,
          where: e.state in @current,
          distinct: true,
          select: {e.project_id, e.target_branch}
      )

    pending =
      Repo.all(
        from a in "merge_queue_advances",
          distinct: true,
          select: {type(a.project_id, :binary_id), a.target_branch}
      )

    slots = Enum.uniq(with_entries ++ pending)

    Enum.count(slots, fn {project_id, branch} ->
      safe_advance(project_id, branch, check_all: true) == :ok
    end)
  end

  @doc """
  Inside the transaction that archives or unarchives `project_id`, before
  it updates the project row: takes the project's archive lock, a
  transaction-level advisory lock that every advance takes in shared mode
  after the slot lock. So an advance that started before the archive
  commits first, and one after it sees the project archived and changes
  nothing; an advance waiting on an unarchive sees its renewed turns.
  """
  @spec lock_archive(Ecto.UUID.t()) :: :ok
  def lock_archive(project_id) do
    Repo.query!(
      "SELECT pg_advisory_xact_lock(hashtextextended('merge_archive:' || $1, 0))",
      [project_id],
      log: false
    )

    :ok
  end

  defp lock_archive_shared(project_id) do
    Repo.query!(
      "SELECT pg_advisory_xact_lock_shared(hashtextextended('merge_archive:' || $1, 0))",
      [project_id],
      log: false
    )

    :ok
  end

  @doc """
  Inside the unarchive's transaction, after `lock_archive/1` and before
  the project row loses `archived_at`: gives every `ready` entry of
  `project_id` whose turn was still open when the project was archived a
  new turn ending `claim_seconds/0` after `now`. A turn that had already
  expired at the archive is left for the next advance to remove as
  `claim_expired`. Records no event. Returns how many turns it renewed.
  """
  @spec renew_turns(Ecto.UUID.t(), DateTime.t()) :: non_neg_integer()
  def renew_turns(project_id, now) do
    claim_by = DateTime.add(now, @claim_seconds, :second)

    {count, _} =
      Repo.update_all(
        from(e in Entry,
          join: p in Project,
          on: p.id == e.project_id,
          where: e.project_id == ^project_id and e.state == "ready" and e.claim_by > p.archived_at
        ),
        set: [claim_by: claim_by]
      )

    count
  end

  @doc """
  After an unarchive commits: advances every line of `project_id` that has
  an entry or an advance row, as the sweep would, so the queues move
  again without waiting for it. A line whose advance fails is logged and
  left for the sweep.
  """
  @spec resume(Ecto.UUID.t()) :: :ok
  def resume(project_id) do
    branches =
      Repo.all(
        from e in Entry,
          where: e.project_id == ^project_id and e.state in @current,
          distinct: true,
          select: e.target_branch
      ) ++
        Repo.all(
          from a in "merge_queue_advances",
            where: a.project_id == type(^project_id, :binary_id),
            distinct: true,
            select: a.target_branch
        )

    branches
    |> Enum.uniq()
    |> Enum.each(&safe_advance(project_id, &1, check_all: true))

    run_scheduled()
  end

  defp lock(%ChangeRequest{id: id}) do
    MergeLeases.lock_change_requests([id]) |> Map.fetch!(id)
  end

  defp lock_current(%ChangeRequest{id: id}) do
    Repo.one(
      from e in Entry,
        where: e.change_request_id == ^id and e.state in @current,
        lock: "FOR UPDATE"
    )
  end

  # A turn still open when its project was archived stays shown while the
  # project is archived, since nothing removes it until `renew_turns/2`.
  defp visible(now) do
    from e in Entry,
      join: p in Project,
      on: p.id == e.project_id,
      where:
        e.state == "waiting" or
          (e.state == "ready" and (e.claim_by > ^now or e.claim_by > p.archived_at))
  end

  defp visible?(%Entry{state: "waiting"}, _now), do: true

  defp visible?(%Entry{state: "ready", claim_by: claim_by}, now),
    do: DateTime.after?(claim_by, now)

  defp visible?(%Entry{}, _now), do: false

  defp view(%Entry{} = entry, now) do
    position =
      Repo.aggregate(
        from(e in visible(now),
          where:
            e.project_id == ^entry.project_id and e.target_branch == ^entry.target_branch and
              (e.joined_at < ^entry.joined_at or
                 (e.joined_at == ^entry.joined_at and e.id < ^entry.id))
        ),
        :count
      )

    number =
      Repo.one!(
        from c in ChangeRequest, where: c.id == ^entry.change_request_id, select: c.number
      )

    to_view(entry, number, position + 1)
  end

  defp to_view(%Entry{} = entry, number, position) do
    %{
      entry_id: entry.id,
      change_request: number,
      head: entry.head,
      target_branch: entry.target_branch,
      position: position,
      state: entry.state,
      claim_by: if(entry.state == "ready", do: entry.claim_by)
    }
  end
end
