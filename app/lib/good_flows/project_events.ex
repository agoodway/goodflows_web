defmodule GoodFlows.ProjectEvents do
  @moduledoc """
  The per-project event feed (the `project-events` capability): an
  append-only log of change request and stored change activity with a
  keyset cursor and an optional long-poll.

  `record/5` inserts an event inside the caller's transaction, so a change
  that rolls back leaves no event. It first takes a per-project
  transaction-level advisory lock, held until commit, so event `id`s of a
  project are handed out in commit order: once a reader has seen an event,
  every event committed later has a higher `id` and `after` never skips
  one. While the project has an active webhook it adds the event to the
  webhook outbox (`GoodFlows.Webhooks.record_outbox/2`), in the same
  transaction, so only committed events are delivered. It then sends `pg_notify`, which Postgres delivers only on commit;
  `GoodFlows.ProjectEvents.Listener` turns it into a local PubSub
  broadcast on `topic/1`.

  `read/3` returns the events after a cursor and, when there are none and
  `wait` is positive, subscribes to the project's topic and waits (holding
  no database connection) until an event commits or `wait` seconds pass,
  then reads again. With `"change_request"`, a read returns only that
  change request's events; its cursor moves past the other events it
  examined, and a waiting read keeps waiting past them. Each node allows
  at most
  `config :good_flows, :project_events_max_waiters_per_account` (default
  20) waiting reads per account; a read over the limit is answered as
  if `wait` were 0.

  `sweep/1` deletes events older than 90 days and records the highest
  deleted `id` per project in `projects.events_deleted_through`; a read
  whose `after` is below it is `{:error, {:gone, latest_cursor}}`.
  """
  import Ecto.Query

  alias GoodFlows.Accounts.AccountUser
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.ProjectEvents.{Event, Listener}
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.Webhooks

  @types ~w(cr_state_changed cr_retargeted cr_parent_changed cr_dependencies_changed
            verdict_changed
            scenario_set_uploaded scenario_set_approved scenario_set_rejected answer_recorded
            answer_withdrawn
            task_created task_completed policy_version_created lease_acquired lease_renewed
            lease_expired lease_released merge_queue_ready merge_queue_removed merge_resolution_reported
            question_asked question_answered merge_approved defect_recorded workflow_run_stored verify_run_stored
            code_review_posted
            change_created change_pushed change_state_changed change_updated change_deleted release_published
            deployment_status_changed specs_uploaded tag_created tag_updated tag_deleted)
  @default_limit 100
  @max_limit 200
  @max_wait 30
  @default_max_waiters 20
  @retention_days 90
  @waiters GoodFlows.ProjectEvents.Waiters

  @typedoc "One page of events."
  @type page :: %{events: [Event.t()], next_cursor: non_neg_integer() | nil}

  @doc "The event types."
  @spec types() :: [String.t()]
  def types, do: @types

  @doc "The PubSub topic of a project's committed events."
  @spec topic(Ecto.UUID.t()) :: String.t()
  def topic(project_id), do: "project_events:" <> project_id

  @doc """
  The events about the stored change `change_id` after event `after` (nil
  for every event), oldest first, each with its `actor_membership` and
  that membership's user, and the newest event id of the project read
  before them, the cursor to pass next (nil while the project has none).
  The change editor names each in a banner.
  """
  @spec change_events(Project.t(), String.t(), non_neg_integer() | nil) ::
          {[Event.t()], non_neg_integer() | nil}
  def change_events(%Project{id: project_id}, change_id, after_id) do
    newest = latest_cursor(project_id)

    events =
      Event
      |> where(project_id: ^project_id)
      |> where(
        [e],
        e.type in ~w(change_pushed change_state_changed change_updated change_deleted)
      )
      |> where([e], fragment("?->>'change_id'", e.data) == ^change_id)
      |> then(&if after_id, do: where(&1, [e], e.id > ^after_id), else: &1)
      |> then(&if newest, do: where(&1, [e], e.id <= ^newest), else: &1)
      |> order_by(asc: :id)
      |> preload(actor_membership: :user)
      |> Repo.all()

    {events, newest || after_id}
  end

  @doc "The id of the project's newest event, or nil while it has none."
  @spec newest_id(Project.t()) :: non_neg_integer() | nil
  def newest_id(%Project{id: project_id}), do: latest_cursor(project_id)

  @doc "The registry of waiting reads (a child of the application)."
  @spec waiters() :: atom()
  def waiters, do: @waiters

  @doc """
  Inserts an event of `type` for the project inside the caller's
  transaction. `number` is the change request number or nil; `actor`
  (`t:GoodFlows.Review.actor/0`) is who caused it, or nil for a
  server-made event. The event records the actor's membership, key and
  channel.

  Lock order: call it after the transaction's change request row locks.
  It takes the per-project event advisory lock, held until commit, so a
  caller that locks change requests after it can deadlock with another
  writer. The insert's foreign key check also takes `FOR KEY SHARE` on
  the project row, so a transaction that locks the project row and then
  change request rows must use `FOR NO KEY UPDATE`, never `FOR UPDATE`.
  """
  @spec record(Ecto.UUID.t(), pos_integer() | nil, String.t(), map(), Review.actor() | nil) ::
          Event.t()
  def record(project_id, number, type, data, actor) when type in @types do
    {membership_id, key_id, channel} = actor_ids(actor)

    lock_feed(project_id)

    event =
      Repo.insert!(
        %Event{
          project_id: project_id,
          change_request_number: number,
          type: type,
          data: data,
          actor_membership_id: membership_id,
          actor_key_id: key_id,
          actor_channel: channel,
          inserted_at: DateTime.utc_now()
        },
        log: false
      )

    Webhooks.record_outbox(project_id, event.id)
    Repo.query!("SELECT pg_notify($1, $2)", [Listener.channel(), project_id], log: false)
    event
  end

  @doc """
  Takes the project's event feed lock: a transaction-level advisory lock,
  held until commit, that `record/5` takes before inserting an event.
  `GoodFlows.Webhooks` takes it to order a registration against events.
  It locks no row.
  """
  @spec lock_feed(Ecto.UUID.t()) :: :ok
  def lock_feed(project_id) do
    Repo.query!(
      "SELECT pg_advisory_xact_lock(hashtextextended('project_events:' || $1, 0))",
      [project_id],
      log: false
    )

    :ok
  end

  defp actor_ids(nil), do: {nil, nil, nil}

  defp actor_ids(%{
         account_user: %AccountUser{id: membership_id},
         api_key: api_key,
         channel: channel
       }),
       do: {membership_id, api_key && api_key.id, channel}

  @doc """
  Reads one page of the project's events, oldest first. Params: `"after"`
  (an event `id`), `"limit"` (1 to #{@max_limit}, default
  #{@default_limit}), `"wait"` (0 to #{@max_wait} seconds, default 0) and
  `"change_request"` (a change request number of the project; only its
  events are returned). `account_id` is counted against the waiter limit.
  Returns a changeset for bad params, including a `change_request` that
  names no change request of the project, and
  `{:error, {:gone, latest_cursor}}` when events after `after` were
  deleted by retention.

  `next_cursor` is the last returned event's `id`, or `after` when none
  is returned. With `change_request` and fewer than `limit` events, it is
  instead the highest of `after`, the last returned `id` and the project's
  newest event `id` read before the page, so it never falls below `after`; a
  filtered reader moves past other change requests' events without
  passing a matching one it was not given.
  """
  @spec read(Project.t(), Ecto.UUID.t(), map()) ::
          {:ok, page()}
          | {:error, Ecto.Changeset.t() | {:gone, non_neg_integer() | nil}}
  def read(%Project{id: project_id}, account_id, params) do
    with {:ok, params} <- read_params(project_id, params),
         {:ok, page} <- fetch(project_id, params) do
      case page do
        %{events: []} when params.wait > 0 -> wait(project_id, account_id, params)
        page -> {:ok, page}
      end
    end
  end

  defp read_params(project_id, params) do
    types = %{after: :integer, limit: :integer, wait: :integer, change_request: :integer}

    {%{after: nil, limit: @default_limit, wait: 0, change_request: nil}, types}
    |> Ecto.Changeset.cast(params, Map.keys(types), empty_values: [])
    |> Ecto.Changeset.validate_number(:after, greater_than_or_equal_to: 0)
    |> Ecto.Changeset.validate_number(:limit,
      greater_than_or_equal_to: 1,
      less_than_or_equal_to: @max_limit
    )
    |> Ecto.Changeset.validate_number(:wait,
      greater_than_or_equal_to: 0,
      less_than_or_equal_to: @max_wait
    )
    |> Ecto.Changeset.validate_number(:change_request, greater_than: 0)
    |> validate_change_request(project_id)
    |> Ecto.Changeset.apply_action(:read)
    |> case do
      {:ok, params} ->
        {:ok,
         %{
           cursor: Map.fetch!(params, :after),
           limit: params.limit,
           wait: params.wait,
           change_request: params.change_request
         }}

      error ->
        error
    end
  end

  defp validate_change_request(changeset, project_id) do
    Ecto.Changeset.validate_change(changeset, :change_request, fn :change_request, number ->
      exists? =
        changeset.errors[:change_request] != nil or
          Repo.exists?(
            from c in ChangeRequest, where: c.project_id == ^project_id and c.number == ^number
          )

      if exists?,
        do: [],
        else: [
          change_request:
            "names no change request of this project; send the number of one of its change " <>
              "requests, such as the one goodflows cr status shows"
        ]
    end)
  end

  defp check_retention(_project_id, nil), do: :ok

  defp check_retention(project_id, cursor) do
    deleted =
      Repo.one(from p in Project, where: p.id == ^project_id, select: p.events_deleted_through)

    if deleted != nil and cursor < deleted,
      do: {:error, {:gone, latest_cursor(project_id)}},
      else: :ok
  end

  defp latest_cursor(project_id),
    do: Repo.one(from e in Event, where: e.project_id == ^project_id, select: max(e.id))

  # The retention check runs after the page query: the sweep deletes
  # events and raises the watermark in one statement, so a page that
  # missed swept events is always followed by a check that sees them gone.
  defp fetch(project_id, params) do
    page = fetch_page(project_id, params)

    with :ok <- check_retention(project_id, params.cursor), do: {:ok, page}
  end

  defp fetch_page(project_id, %{change_request: nil} = params) do
    events = page_events(project_id, params)
    next = if events == [], do: params.cursor, else: List.last(events).id
    %{events: events, next_cursor: next}
  end

  # `newest` is read before the page. Ids follow commit order, so once
  # `newest` is visible every lower id has committed or rolled back, and
  # the page (a later snapshot) sees every matching event up to it. A
  # cursor of `newest` therefore never passes a matching event the page
  # did not return; a full page stops at its last event instead.
  defp fetch_page(project_id, params) do
    newest = latest_cursor(project_id)
    events = page_events(project_id, params)

    next =
      case {events, newest} do
        {events, _newest} when length(events) == params.limit -> List.last(events).id
        {[], nil} -> params.cursor
        {[], newest} -> max(params.cursor || 0, newest)
        {events, nil} -> List.last(events).id
        {events, newest} -> max(List.last(events).id, newest)
      end

    %{events: events, next_cursor: next}
  end

  defp page_events(project_id, params) do
    Event
    |> where(project_id: ^project_id)
    |> then(&if params.cursor, do: where(&1, [e], e.id > ^params.cursor), else: &1)
    |> then(
      &if params.change_request,
        do: where(&1, [e], e.change_request_number == ^params.change_request),
        else: &1
    )
    |> order_by(asc: :id)
    |> limit(^params.limit)
    |> preload(:actor_membership)
    |> Repo.all()
  end

  # Subscribes before registering as a waiter and reading again, so an
  # event committed after the first read is never missed.
  defp wait(project_id, account_id, params) do
    deadline = System.monotonic_time(:millisecond) + params.wait * 1_000
    Phoenix.PubSub.subscribe(GoodFlows.PubSub, topic(project_id))
    waiter? = acquire_waiter(account_id)

    try do
      case fetch(project_id, params) do
        {:ok, %{events: []}} when waiter? -> await(project_id, params, deadline)
        result -> result
      end
    after
      Phoenix.PubSub.unsubscribe(GoodFlows.PubSub, topic(project_id))
      if waiter?, do: Registry.unregister(@waiters, account_id)
      flush(project_id)
    end
  end

  # Reads again when an event of the project commits or the deadline
  # passes. A filtered read that finds only other change requests' events
  # keeps waiting for the time left.
  defp await(project_id, params, deadline) do
    remaining = max(deadline - System.monotonic_time(:millisecond), 0)

    receive do
      {:project_event, ^project_id} ->
        case fetch(project_id, params) do
          {:ok, %{events: []}} when params.change_request != nil ->
            await(project_id, params, deadline)

          result ->
            result
        end
    after
      remaining -> fetch(project_id, params)
    end
  end

  # A keep-alive connection reuses its process for the next request.
  defp flush(project_id) do
    receive do
      {:project_event, ^project_id} -> flush(project_id)
    after
      0 -> :ok
    end
  end

  defp acquire_waiter(account_id) do
    limit =
      Application.get_env(
        :good_flows,
        :project_events_max_waiters_per_account,
        @default_max_waiters
      )

    {:ok, _owner} = Registry.register(@waiters, account_id, nil)

    if Registry.count_match(@waiters, account_id, :_) > limit do
      Registry.unregister(@waiters, account_id)
      false
    else
      true
    end
  end

  @doc """
  Deletes events inserted more than #{@retention_days} days before `now`
  and raises each affected project's `events_deleted_through` to the
  highest deleted `id`. Returns the number deleted.
  """
  @spec sweep(DateTime.t()) :: non_neg_integer()
  def sweep(now \\ DateTime.utc_now()) do
    cutoff = DateTime.add(now, -@retention_days, :day)

    %{rows: [[count]]} =
      Repo.query!(
        """
        WITH deleted AS (
          DELETE FROM project_events WHERE inserted_at < $1 RETURNING project_id, id
        ), per_project AS (
          SELECT project_id, max(id) AS through FROM deleted GROUP BY project_id
        ), updated AS (
          UPDATE projects p
          SET events_deleted_through = GREATEST(COALESCE(p.events_deleted_through, 0), pp.through)
          FROM per_project pp WHERE p.id = pp.project_id
          RETURNING p.id
        )
        SELECT count(*) FROM deleted
        """,
        [cutoff],
        log: false
      )

    count
  end
end
