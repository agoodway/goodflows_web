defmodule GoodFlows.MergeLeases do
  @moduledoc """
  Merge slot leases (the `merge-coordination` capability): at most one
  active lease per project and target branch, held by one change request
  while its client merges on the Git host. The server never merges.

  `acquire/3` runs in one transaction. It takes a transaction-level
  advisory lock on the slot (project, target branch), so two acquires for
  the same slot serialize and exactly one can win, and the partial unique
  index `merge_leases_active_slot_index` backs that up. It then locks the
  change request rows it touches (`FOR UPDATE`, in `number` order): the
  acquiring one, and the holder of an active lease past its `expires_at`,
  which it marks `expired` (such a lease holds no slot). The change
  request must be `open` (`not_open`), at the named head (`stale_head`),
  and its verdict recomputed at that head `mergeable` (`not_mergeable`); a live
  lease of another change request or key is `slot_taken`, and the same key
  asking again for the change request that holds the lease gets that
  lease back (`:retry`, nothing recorded). A new lease expires
  `merge.lease_ttl` (policy current at acquire, default 10 minutes) later.

  `heartbeat/3` moves `expires_at` of an active, unexpired lease to now
  plus its TTL, with no overall cap, unless the change request's verdict
  is `needs_review`: then it releases the lease with `release_reason:
  "needs_review"` and answers `needs_review`. `release/3` releases it with
  `release_reason: "released"`. Both are `lease_not_active` for an unknown,
  released or expired lease ID. `release_held/3` (called by
  `GoodFlows.ChangeRequests` when a change request is merged or closed)
  releases a held lease, or expires one past its time. `expire_due/1`
  (run by `GoodFlows.MergeLeases.ExpiryJob`) marks every active lease past
  its `expires_at` `expired` with `UPDATE … WHERE state = 'active'`, so
  each lease expires once.

  While the slot's merge line (`GoodFlows.MergeQueue`) has entries, a
  free slot goes only to the change request whose entry is `ready`
  (`GoodFlows.MergeQueue.turn/3`), after the same-key retry of a live
  lease; its entry is claimed in the acquire's transaction. Every lease
  that ends (release, heartbeat release, merge, close or expiry) writes
  the request to advance the line in the same transaction
  (`GoodFlows.MergeQueue.schedule/2`), and the public functions advance
  it after the commit. `eligible_state/1` is the acquire's eligibility
  check without its side effects, for the queue.

  `report_resolution/4` stores the merge conflict resolution a lease
  holder reports (`GoodFlows.MergeLeases.Resolution`, one per change
  request). It applies while the change request is `draft` or `open` at
  its head (`applying_resolution/1`); an acquire, a retarget, a close and a
  new head delete it (`drop_resolution/1`). An acquire checks the verdict
  recomputed without it.

  Lock order in every path: the slot advisory lock (acquire only), the
  (project, commit) head lock (resolution report only), change
  request rows, lease rows, then `GoodFlows.ProjectEvents.record/5`. No
  path locks the project row. Change request rows are locked in `number`
  order, the order of every multi-row change request lock in
  `GoodFlows.ChangeRequests`. A parent's number is lower than its
  child's and numbers never change, so the order is parent-first without
  reading `parent_id`. Each change records its `lease_acquired`,
  `lease_renewed`, `lease_expired` or `lease_released` event in the same
  transaction, with the lease's change request as `number` and the
  request's key and its membership as `actor` (nil for expiry), and
  recomputes the change request's verdict
  (`GoodFlows.ChangeRequests.recompute/2`), since the merge-result check
  depends on the held lease. A merge's release does not recompute: the
  change request is `merged` and its verdict is frozen.
  """
  import Ecto.Query

  alias GoodFlows.Accounts.ApiKey
  alias GoodFlows.ChangeRequests
  alias GoodFlows.ChangeRequests.{ChangeRequest, Params, Verdict}
  alias GoodFlows.MergeLeases.{Lease, Resolution}
  alias GoodFlows.MergeQueue
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Projects
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.ReviewPolicies
  alias GoodFlows.ReviewPolicies.Document
  alias GoodFlows.StoredChanges.Follow

  @typedoc "A `409` with its `error` value and extra fields."
  @type conflict :: {:coded_conflict, String.t(), map()}

  @typedoc "A lease that ended with a merge or close: released, or expired past its time."
  @type ended :: {:released | :expired, Lease.t()}

  @doc """
  Acquires the merge slot of `change_request`'s project and target branch
  from a normalized body (`head`, `base`). Returns `{:ok, :created,
  lease}`, `{:ok, :retry, lease}`, `{:error, {:invalid_body, errors}}` or
  `{:error, {:coded_conflict, error, extra}}`.
  """
  @spec acquire(ChangeRequest.t(), ApiKey.t(), term()) ::
          {:ok, :created | :retry, Lease.t()}
          | {:error, {:invalid_body, map()} | conflict()}
  def acquire(%ChangeRequest{} = change_request, %ApiKey{} = api_key, body) do
    with {:ok, attrs} <- Params.acquire(body) do
      refresh_verdict(change_request)
      acquire_slot(change_request, api_key, attrs, 3)
    end
  end

  # A refused acquire rolls back, recompute included. Recomputing in its
  # own transaction first keeps the stored verdict as current as the
  # answer, such as after a producer binding was revoked.
  defp refresh_verdict(change_request) do
    Follow.transaction(fn ->
      change_request |> ChangeRequests.lock_active() |> ChangeRequests.recompute()
    end)

    MergeQueue.run_scheduled()
  end

  defp acquire_slot(change_request, api_key, attrs, attempts) do
    fresh = Repo.get!(ChangeRequest, change_request.id)

    case Follow.transaction(fn -> acquire_locked(fresh, api_key, attrs) end) do
      {:ok, {status, lease}} ->
        {:ok, status, lease}

      {:error, :target_moved} when attempts > 1 ->
        acquire_slot(change_request, api_key, attrs, attempts - 1)

      {:error, :target_moved} ->
        moved_result(change_request, api_key, attrs)

      {:error, reason} ->
        {:error, reason}
    end
  end

  # After every attempt lost a race with a retarget or a changing slot
  # holder, the answer comes from the change request as read now, in the
  # order of `acquire_locked/3`: `not_open`, `stale_head`, then the live
  # lease of its current slot (the caller's own is the `:retry`),
  # `stale_queue_entry` when a `queue_entry` was sent, the holder's
  # `slot_taken`, else `slot_taken` from the slot's line.
  defp moved_result(change_request, api_key, attrs) do
    fresh = Repo.get!(ChangeRequest, change_request.id)
    now = DateTime.utc_now()
    lease = active_lease(fresh.project_id, fresh.target_branch)
    lease = if lease && not expired?(lease, now), do: lease

    cond do
      fresh.state != "open" -> {:error, {:coded_conflict, "not_open", %{}}}
      fresh.head != attrs.head -> {:error, {:coded_conflict, "stale_head", %{head: fresh.head}}}
      true -> moved_slot_result(lease, fresh, api_key, attrs, now)
    end
  end

  defp moved_slot_result(lease, change_request, api_key, attrs, now) do
    cond do
      lease != nil and retry?(lease, change_request, api_key, attrs) ->
        {:ok, :retry, lease}

      Map.has_key?(attrs, :queue_entry) ->
        {:error, MergeQueue.stale_queue_entry()}

      lease == nil ->
        {:error, {:coded_conflict, "slot_taken", MergeQueue.line_conflict(change_request, now)}}

      true ->
        {:error, slot_taken(lease)}
    end
  end

  defp acquire_locked(change_request, api_key, attrs) do
    branch = change_request.target_branch
    lock_slot(change_request.project_id, branch)

    stale_holder = stale_holder(change_request.project_id, branch, DateTime.utc_now())
    locked = lock_change_requests(Enum.uniq([change_request.id | stale_holder]))
    change_request = Map.fetch!(locked, change_request.id)
    # Read after the row locks, so a turn that ended while this waited for
    # them is over.
    now = DateTime.utc_now()

    if change_request.target_branch != branch, do: Repo.rollback(:target_moved)
    check_acquirable(change_request, attrs)

    case lock_active_lease(change_request.project_id, branch) do
      nil -> claim_slot(change_request, api_key, attrs, now, [])
      %Lease{} = lease -> take_slot(lease, locked, change_request, api_key, attrs, now)
    end
  end

  # The change request holding an active lease past its `expires_at`, as a
  # list of at most one ID, so its row is locked before the lease is expired.
  defp stale_holder(project_id, branch, now) do
    case active_lease(project_id, branch) do
      %Lease{} = lease -> if expired?(lease, now), do: [lease.change_request_id], else: []
      nil -> []
    end
  end

  defp take_slot(lease, locked, change_request, api_key, attrs, now) do
    cond do
      expired?(lease, now) and Map.has_key?(locked, lease.change_request_id) ->
        expire!(lease)
        claim_slot(change_request, api_key, attrs, now, [lease])

      expired?(lease, now) ->
        Repo.rollback(:target_moved)

      retry?(lease, change_request, api_key, attrs) ->
        {:retry, lease}

      Map.has_key?(attrs, :queue_entry) ->
        Repo.rollback(MergeQueue.stale_queue_entry())

      true ->
        Repo.rollback(slot_taken(lease))
    end
  end

  # A free slot goes to the change request whose turn it is while a line
  # exists (`GoodFlows.MergeQueue.turn/3` refuses everyone else), and to
  # any acquire when there is no line.
  defp claim_slot(change_request, api_key, attrs, now, expired) do
    turn = MergeQueue.turn(change_request, Map.get(attrs, :queue_entry), now)
    create(change_request, api_key, attrs, now, expired, turn)
  end

  defp check_acquirable(%ChangeRequest{state: state}, _attrs) when state != "open",
    do: Repo.rollback({:coded_conflict, "not_open", %{}})

  defp check_acquirable(%ChangeRequest{head: head}, %{head: named}) when head != named,
    do: Repo.rollback({:coded_conflict, "stale_head", %{head: head}})

  defp check_acquirable(_change_request, _attrs), do: :ok

  defp retry?(lease, change_request, api_key, attrs) do
    lease.change_request_id == change_request.id and lease.api_key_id == api_key.id and
      lease.head == attrs.head
  end

  defp slot_taken(lease) do
    {:coded_conflict, "slot_taken",
     %{
       holder: %{change_request: number(lease), expires_at: DateTime.to_iso8601(lease.expires_at)}
     }}
  end

  defp create(change_request, api_key, attrs, now, expired, turn) do
    Enum.each(expired, fn lease ->
      record(lease, "lease_expired", nil)
      recompute_holder(lease)
    end)

    state = acquirable_state(change_request)

    if state != "mergeable",
      do: Repo.rollback({:coded_conflict, "not_mergeable", %{state: state}})

    ttl = ttl_seconds(change_request.project_id)
    if turn != :free, do: MergeQueue.claim!(turn)

    lease =
      %Lease{
        project_id: change_request.project_id,
        change_request_id: change_request.id,
        target_branch: change_request.target_branch,
        account_user_id: api_key.account_user_id,
        api_key_id: api_key.id,
        ttl_seconds: ttl,
        state: "active",
        acquired_at: now,
        expires_at: DateTime.add(now, ttl, :second)
      }
      |> Lease.acquire_changeset(attrs)
      |> Repo.insert!()

    record(lease, "lease_acquired", Review.cli_actor(api_key))
    ChangeRequests.recompute(change_request)
    {:created, lease}
  end

  # The verdict state an acquire checks. An acquire ends the change
  # request's resolution, so with one the verdict is first recomputed
  # without it (and without a lease, which is not inserted yet); a refused
  # acquire rolls both back.
  # Eligibility is rechecked here, never read from a cached verdict: a run
  # stored, a producer binding revoked or a resolution dropped since the
  # last recompute must not authorize the lease.
  defp acquirable_state(change_request) do
    drop_resolution(change_request)
    ChangeRequests.recompute(change_request, nil, queue: false)

    current = change_request.head

    case Repo.get(Verdict, change_request.id) do
      %Verdict{head: ^current, state: state} -> state
      _other -> "pending"
    end
  end

  @doc """
  Inside the caller's transaction, after it locked `change_request`'s row:
  the verdict state an acquire would check now (recomputed without the
  resolution and without a lease), with every change the check made
  rolled back to a savepoint, so the stored verdict and the resolution
  stay as they were.
  """
  @spec eligible_state(ChangeRequest.t()) :: String.t()
  def eligible_state(%ChangeRequest{} = change_request) do
    Repo.query!("SAVEPOINT merge_queue_eligibility", [], log: false)
    state = acquirable_state(change_request)
    Repo.query!("ROLLBACK TO SAVEPOINT merge_queue_eligibility", [], log: false)
    Repo.query!("RELEASE SAVEPOINT merge_queue_eligibility", [], log: false)
    state
  end

  defp recompute_holder(%Lease{change_request_id: id}),
    do: ChangeRequests.recompute(Repo.get!(ChangeRequest, id))

  @doc "The `merge.lease_ttl` of the project's current policy, in seconds."
  @spec ttl_seconds(Ecto.UUID.t()) :: pos_integer()
  def ttl_seconds(project_id) do
    ReviewPolicies.current(project_id).document
    |> Document.effective()
    |> get_in(["merge", "lease_ttl"])
    |> Document.lease_ttl_seconds()
  end

  @doc """
  Extends an active, unexpired lease of `project` to now plus its TTL.
  When its change request's verdict is `needs_review`, it releases the
  lease instead (`release_reason: "needs_review"`), records
  `lease_released`, recomputes the verdict and commits, so no client holds
  the slot while it waits for a person. Returns `{:ok, lease}`, or
  `{:error, {:coded_conflict, error, %{}}}` with `lease_not_active` or
  `needs_review`.
  """
  @spec heartbeat(Project.t(), ApiKey.t(), String.t()) :: {:ok, Lease.t()} | {:error, conflict()}
  def heartbeat(%Project{id: project_id}, %ApiKey{} = api_key, lease_id) do
    with {:ok, id} <- cast_id(lease_id),
         %Lease{} = lease <- Repo.get_by(Lease, id: id, project_id: project_id),
         {:ok, {:extended, lease}} <- Repo.transaction(fn -> heartbeat_locked(lease, api_key) end) do
      {:ok, lease}
    else
      nil ->
        {:error, not_active()}

      {:ok, {:released, _lease}} ->
        MergeQueue.run_scheduled()
        {:error, {:coded_conflict, "needs_review", %{}}}

      error ->
        error
    end
  end

  defp heartbeat_locked(lease, api_key) do
    locked = lock_change_requests([lease.change_request_id])
    change_request = Map.fetch!(locked, lease.change_request_id)

    if needs_review?(change_request),
      do: release_for_review(lease, change_request, api_key),
      else: {:extended, extend(lease.project_id, lease.id, api_key)}
  end

  defp needs_review?(%ChangeRequest{id: id, head: head}),
    do: match?(%Verdict{state: "needs_review", head: ^head}, Repo.get(Verdict, id))

  defp release_for_review(lease, change_request, api_key) do
    case end_lease(lease.id, :released, "needs_review", DateTime.utc_now()) do
      {1, [lease]} ->
        MergeQueue.schedule(lease.project_id, lease.target_branch)
        record(lease, "lease_released", Review.cli_actor(api_key))
        ChangeRequests.recompute(change_request)
        {:released, lease}

      {0, _} ->
        Repo.rollback(not_active())
    end
  end

  defp extend(project_id, id, api_key) do
    now = DateTime.utc_now()

    query =
      from l in Lease,
        where:
          l.id == ^id and l.project_id == ^project_id and l.state == "active" and
            l.expires_at > ^now,
        select: l,
        update: [
          set: [
            expires_at:
              fragment(
                "?::timestamp + make_interval(secs => ?)",
                type(^now, :utc_datetime_usec),
                l.ttl_seconds
              )
          ]
        ]

    case Repo.update_all(query, []) do
      {1, [lease]} ->
        record(lease, "lease_renewed", Review.cli_actor(api_key))
        lease

      {0, _} ->
        Repo.rollback(not_active())
    end
  end

  @doc """
  Releases an active, unexpired lease of `project` with `release_reason:
  "released"` and recomputes its change request's verdict. Returns `:ok`
  or `{:error, {:coded_conflict, "lease_not_active", %{}}}`.
  """
  @spec release(Project.t(), ApiKey.t(), String.t()) :: :ok | {:error, conflict()}
  def release(%Project{id: project_id}, %ApiKey{} = api_key, lease_id) do
    with {:ok, id} <- cast_id(lease_id),
         %Lease{} = lease <- Repo.get_by(Lease, id: id, project_id: project_id),
         {:ok, _} <- Repo.transaction(fn -> release_locked(lease, api_key) end) do
      MergeQueue.run_scheduled()
    else
      nil -> {:error, not_active()}
      error -> error
    end
  end

  defp release_locked(lease, api_key) do
    locked = lock_change_requests([lease.change_request_id])

    case end_lease(lease.id, :released, "released", DateTime.utc_now()) do
      {1, [lease]} ->
        MergeQueue.schedule(lease.project_id, lease.target_branch)
        record(lease, "lease_released", Review.cli_actor(api_key))
        ChangeRequests.recompute(Map.fetch!(locked, lease.change_request_id))

      {0, _} ->
        Repo.rollback(not_active())
    end
  end

  @doc """
  Inside the caller's transaction, after it locked `change_request`'s row
  and before it records any event: releases its active lease with
  `reason` (`merged` or `closed`), or marks it `expired` when it is past
  `expires_at`. Returns what ended, for `record_ended/3`.
  """
  @spec release_held(ChangeRequest.t(), String.t(), DateTime.t()) :: [ended()]
  def release_held(%ChangeRequest{id: id}, reason, now) when reason in ~w(merged closed) do
    leases =
      Repo.all(
        from l in Lease,
          where: l.change_request_id == ^id and l.state == "active",
          order_by: l.id,
          lock: "FOR UPDATE"
      )

    Enum.flat_map(leases, fn lease ->
      {kind, result} =
        if expired?(lease, now),
          do: {:expired, end_lease(lease.id, :expired, nil, nil)},
          else: {:released, end_lease(lease.id, :released, reason, now)}

      case result do
        {1, [ended]} ->
          MergeQueue.schedule(ended.project_id, ended.target_branch)
          [{kind, ended}]

        {0, _} ->
          []
      end
    end)
  end

  @doc """
  Records the `lease_released` (by `actor`) and `lease_expired`
  (actor nil) events of leases returned by `release_held/3`.
  """
  @spec record_ended([ended()], Review.actor()) :: :ok
  def record_ended(ended, actor) do
    Enum.each(ended, fn
      {:released, lease} -> record(lease, "lease_released", actor)
      {:expired, lease} -> record(lease, "lease_expired", nil)
    end)
  end

  @doc """
  Stores a merge conflict resolution reported under lease `lease_id` of
  `project` from a body of `commit`, `paths` and `patch_id`, as the lease
  change request's resolution at the lease's `head` and `base`, replacing
  any earlier one, and recomputes the verdict. The lease must be active
  and unexpired (`lease_not_active`) and its head the change request's
  head (`stale_head` with the current head). A report equal to the stored
  resolution (same head, base, commit, set of paths and patch ID) changes
  nothing and returns the stored one. A new or changed resolution records
  `merge_resolution_reported` in the same transaction, with the change
  request as `number` and the reporting key as `actor`.

  The transaction takes the (project, `commit`) head lock of
  `GoodFlows.ChangeRequests.lock_head/2` first, so a workflow run stored
  on `commit` sees the resolution or is seen by its recompute, then the
  change request row, so reports serialize with heartbeats, releases,
  merge reports and closes. Returns `{:ok, resolution, number}`.
  """
  @spec report_resolution(Project.t(), ApiKey.t(), String.t(), term()) ::
          {:ok, Resolution.t(), pos_integer()}
          | {:error, {:invalid_body, map()} | conflict()}
  def report_resolution(%Project{id: project_id}, %ApiKey{} = api_key, lease_id, body) do
    with {:ok, attrs} <- Params.resolution(body),
         {:ok, id} <- cast_id(lease_id),
         %Lease{} = lease <- Repo.get_by(Lease, id: id, project_id: project_id),
         {:ok, {resolution, number}} <-
           Repo.transaction(fn -> report_locked(lease, attrs, Review.cli_actor(api_key)) end) do
      {:ok, resolution, number}
    else
      nil -> {:error, not_active()}
      error -> error
    end
  end

  defp report_locked(%Lease{} = lease, attrs, actor) do
    ChangeRequests.lock_head(lease.project_id, attrs.commit)
    locked = lock_change_requests([lease.change_request_id])
    change_request = Map.fetch!(locked, lease.change_request_id)
    now = DateTime.utc_now()

    lease =
      Repo.one(
        from l in Lease,
          where: l.id == ^lease.id and l.state == "active" and l.expires_at > ^now,
          lock: "FOR UPDATE"
      )

    cond do
      lease == nil ->
        Repo.rollback(not_active())

      lease.head != change_request.head ->
        Repo.rollback({:coded_conflict, "stale_head", %{head: change_request.head}})

      true ->
        {store_resolution(change_request, lease, attrs, now, actor), change_request.number}
    end
  end

  defp store_resolution(change_request, lease, attrs, now, actor) do
    case Repo.get_by(Resolution, change_request_id: change_request.id) do
      %Resolution{} = stored ->
        if same_resolution?(stored, lease, attrs),
          do: stored,
          else: replace_resolution(stored, change_request, lease, attrs, now, actor)

      nil ->
        replace_resolution(nil, change_request, lease, attrs, now, actor)
    end
  end

  defp same_resolution?(stored, lease, attrs) do
    {stored.head, stored.base, stored.commit, stored.paths, stored.patch_id} ==
      {lease.head, lease.base, attrs.commit, attrs.paths, attrs.patch_id}
  end

  defp replace_resolution(stored, change_request, lease, attrs, now, actor) do
    if stored, do: Repo.delete!(stored)

    resolution =
      Repo.insert!(%Resolution{
        project_id: change_request.project_id,
        change_request_id: change_request.id,
        lease_id: lease.id,
        head: lease.head,
        base: lease.base,
        commit: attrs.commit,
        paths: attrs.paths,
        patch_id: attrs.patch_id,
        reported_at: now
      })

    ProjectEvents.record(
      change_request.project_id,
      change_request.number,
      "merge_resolution_reported",
      %{
        "lease_id" => lease.id,
        "target_branch" => lease.target_branch,
        "base" => lease.base,
        "commit" => resolution.commit,
        "path_count" => length(resolution.paths)
      },
      actor
    )

    ChangeRequests.recompute(change_request)
    resolution
  end

  @doc """
  The resolution that applies to `change_request`: its stored one when
  the change request is `draft` or `open` at the resolution's head, else
  nil. A later acquire, a retarget, a close and a new head delete the
  stored resolution (`drop_resolution/1`).
  """
  @spec applying_resolution(ChangeRequest.t()) :: Resolution.t() | nil
  def applying_resolution(%ChangeRequest{state: state, head: head} = change_request)
      when state in ~w(draft open) and is_binary(head),
      do: Repo.get_by(Resolution, change_request_id: change_request.id, head: head)

  def applying_resolution(%ChangeRequest{}), do: nil

  @doc """
  Inside the caller's transaction, after it locked `change_request`'s row:
  deletes its stored resolution, so it stops applying. Returns how many
  rows were deleted (0 or 1); the caller recomputes the verdict.
  """
  @spec drop_resolution(ChangeRequest.t()) :: non_neg_integer()
  def drop_resolution(%ChangeRequest{id: id}) do
    {count, _} = Repo.delete_all(from r in Resolution, where: r.change_request_id == ^id)
    count
  end

  @doc """
  The change request's active lease that has not passed `expires_at` at
  `now`, or nil.
  """
  @spec held(ChangeRequest.t(), DateTime.t()) :: Lease.t() | nil
  def held(%ChangeRequest{id: id}, now \\ DateTime.utc_now()) do
    Repo.one(
      from l in Lease,
        where: l.change_request_id == ^id and l.state == "active" and l.expires_at > ^now,
        limit: 1
    )
  end

  @doc """
  The active lease of the slot of `project_id` and `branch` that has not
  passed `expires_at` at `now`, or nil.
  """
  @spec slot_holder(Ecto.UUID.t(), String.t(), DateTime.t()) :: Lease.t() | nil
  def slot_holder(project_id, branch, now) do
    case active_lease(project_id, branch) do
      %Lease{} = lease -> if expired?(lease, now), do: nil, else: lease
      nil -> nil
    end
  end

  @doc """
  Marks every active lease past its `expires_at` at `now` as `expired`,
  one transaction per lease: it locks the change request row, runs
  `UPDATE … WHERE state = 'active'`, and only when that changed the row
  records `lease_expired` and recomputes the verdict, unless the project
  is archived. Returns how many leases expired.
  """
  @spec expire_due(DateTime.t()) :: non_neg_integer()
  def expire_due(now \\ DateTime.utc_now()) do
    Repo.all(
      from l in Lease,
        where: l.state == "active" and l.expires_at <= ^now,
        order_by: l.expires_at,
        select: {l.id, l.change_request_id}
    )
    |> Enum.count(fn {id, change_request_id} ->
      expired? = expire_one(id, change_request_id, now)
      MergeQueue.run_scheduled()
      expired?
    end)
  end

  defp expire_one(id, change_request_id, now) do
    {:ok, expired?} =
      Repo.transaction(fn ->
        locked = lock_change_requests([change_request_id])

        query =
          from l in Lease,
            where: l.id == ^id and l.state == "active" and l.expires_at <= ^now,
            select: l,
            update: [set: [state: "expired"]]

        case Repo.update_all(query, []) do
          {1, [lease]} -> expired_lease(lease, locked, change_request_id)
          {0, _} -> false
        end
      end)

    expired?
  end

  defp expired_lease(lease, locked, change_request_id) do
    MergeQueue.schedule(lease.project_id, lease.target_branch)
    record(lease, "lease_expired", nil)

    # An archived project's verdicts stand still; unarchiving
    # recomputes them.
    unless Projects.archived_id?(lease.project_id),
      do: ChangeRequests.recompute(Map.fetch!(locked, change_request_id))

    true
  end

  defp end_lease(id, :released, reason, now) do
    Repo.update_all(
      from(l in Lease,
        where: l.id == ^id and l.state == "active" and l.expires_at > ^now,
        select: l
      ),
      set: [state: "released", release_reason: reason]
    )
  end

  defp end_lease(id, :expired, nil, nil) do
    Repo.update_all(
      from(l in Lease, where: l.id == ^id and l.state == "active", select: l),
      set: [state: "expired"]
    )
  end

  defp expire!(%Lease{id: id}) do
    {1, _} = end_lease(id, :expired, nil, nil)
    :ok
  end

  defp expired?(%Lease{expires_at: expires_at}, now), do: not DateTime.after?(expires_at, now)

  defp active_lease(project_id, branch) do
    Repo.one(
      from l in Lease,
        where: l.project_id == ^project_id and l.target_branch == ^branch and l.state == "active"
    )
  end

  defp lock_active_lease(project_id, branch) do
    Repo.one(
      from l in Lease,
        where: l.project_id == ^project_id and l.target_branch == ^branch and l.state == "active",
        lock: "FOR UPDATE"
    )
  end

  @doc """
  Inside the caller's transaction: locks the change request rows of `ids`
  (`FOR UPDATE`) in `number` order, the order of every multi-row change
  request lock (a parent's number is lower than its child's, so it is
  parent-first), then their stored changes' rows. Returns them by ID.
  """
  @spec lock_change_requests([Ecto.UUID.t()]) :: %{Ecto.UUID.t() => ChangeRequest.t()}
  def lock_change_requests(ids) do
    locked =
      Repo.all(
        from c in ChangeRequest, where: c.id in ^ids, order_by: c.number, lock: "FOR UPDATE"
      )

    case locked do
      [] -> :ok
      [first | _] -> Follow.lock(first.project_id, locked)
    end

    Map.new(locked, &{&1.id, &1})
  end

  @doc """
  Inside the caller's transaction, before it locks any change request
  row: takes the advisory lock of the merge slot of `project_id` and
  `branch`, which acquires, queue joins and queue advances share.
  """
  @spec lock_slot(Ecto.UUID.t(), String.t()) :: :ok
  def lock_slot(project_id, branch) do
    Repo.query!(
      "SELECT pg_advisory_xact_lock(hashtextextended('merge_slot:' || $1 || ':' || $2, 0))",
      [project_id, branch],
      log: false
    )

    :ok
  end

  @doc "The number of the lease's change request."
  @spec number(Lease.t()) :: pos_integer()
  def number(%Lease{change_request_id: id}),
    do: Repo.one!(from c in ChangeRequest, where: c.id == ^id, select: c.number)

  defp record(%Lease{} = lease, type, actor) do
    number = number(lease)

    data = %{
      "lease_id" => lease.id,
      "target_branch" => lease.target_branch,
      "expires_at" => DateTime.to_iso8601(lease.expires_at)
    }

    data =
      if type == "lease_released",
        do: Map.put(data, "release_reason", lease.release_reason),
        else: data

    ProjectEvents.record(
      lease.project_id,
      number,
      type,
      data,
      actor
    )
  end

  defp cast_id(lease_id) do
    case Ecto.UUID.cast(lease_id) do
      {:ok, id} -> {:ok, id}
      :error -> {:error, not_active()}
    end
  end

  defp not_active, do: {:coded_conflict, "lease_not_active", %{}}
end
