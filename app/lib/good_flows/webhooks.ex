defmodule GoodFlows.Webhooks do
  @moduledoc """
  Project event webhooks (the `project-event-webhooks` capability).

  ## Registration

  `register/3` upserts on the project, the submitted URL bytes
  (`url_sha256`) and the change request, under the project's event feed
  lock (`GoodFlows.ProjectEvents.lock_feed/1`), an advisory lock, never a
  row lock on the project. Holding it serializes registrations of a
  project, so the 100-webhook limit and the one-webhook-per-identity rule
  hold under concurrency, and orders each registration against every
  event: an event either committed before the registration read the
  project's newest event id (`deliver_after_event_id`) and is not
  delivered, or it is recorded after the registration committed and sees
  the webhook.

  At the limit, a registration that creates a webhook first deletes one
  prunable webhook (`make_room/1`): the earliest disabled one, else the
  one of a merged or closed change request that finished earliest, on
  the cleanup's clock. It logs the project and the deleted id after
  commit, never the URL or token; with nothing prunable it is refused.

  ## Delivery

  `GoodFlows.ProjectEvents.record/5` calls `record_outbox/2` in the
  event's transaction: while the project has an active webhook it adds
  one outbox row for the event, so a rolled-back event leaves nothing to
  deliver. After commit, `GoodFlows.Webhooks.Dispatcher` turns outbox rows
  into one delivery per matching webhook (`fan_out/1`), leases webhooks
  with due deliveries (`claim/3`) and runs `deliver/2` for each in its own
  task: one delivery in flight per webhook, oldest event first, and a slow
  receiver holds only its own task. `GoodFlows.Webhooks.Sender` resolves
  and checks the host and sends the request.

  Every attempt is signed when it is made (`GoodFlows.Webhooks.Signature`,
  Standard Webhooks `v1`): `webhook-id` is the event id, `webhook-timestamp`
  the attempt time, and `webhook-signature` carries the current secret's
  signature and, within 24 hours of a rotation (`rotate_secret/2`), the
  previous secret's. A webhook with no secret gets one first. A webhook
  with an `auth_token` sends it as `Authorization: Bearer`.

  Outcomes: `2xx` delivers; a timeout, connection error, unresolved host,
  `408` or `5xx` retries with exponential backoff
  (`config :good_flows, :webhook_backoff_base_ms`, default 10 seconds,
  doubling to at most an hour) until 24 hours after the event, when the
  delivery is dropped; `429` pauses the whole webhook until `Retry-After`
  or the next backoff step; `404`, `410`, `401` or `403` to a webhook with
  an `auth_token`, a refused address, or a revoked,
  expired or missing registering key disable the webhook and drop its
  deliveries; any other status fails the event without retrying. Every
  attempt is recorded in `last_delivery`; response bodies never are.

  ## Cleanup

  `cleanup/1`, run every 5 minutes by `GoodFlows.Caches.SweepJob`, deletes
  webhooks of a change request `merged` or `closed` 7 days ago (counted
  from the later of the latest merge or close and the first
  registration), webhooks disabled 7 days ago, and disables webhooks
  whose registering key expired.
  """
  import Ecto.Query

  require Logger

  alias GoodFlows.Accounts.ApiKey
  alias GoodFlows.ChangeRequests.ChangeRequest
  alias GoodFlows.ProjectEvents
  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.ServiceWebhooks
  alias GoodFlows.Webhooks.{Address, Delivery, Sender, Signature, Webhook}
  alias GoodFlowsWeb.Api.V1.EventJSON

  @max_webhooks 100
  @retention_days 7
  @delivery_window_hours 24
  @default_backoff_base_ms 10_000
  @max_backoff_ms 60 * 60_000
  @lease_seconds 60
  @fan_out_batch 1_000
  @max_error_bytes 500
  @max_auth_token_bytes 4096

  # When webhook `w` of finished change request `c` finished: the later of
  # its first registration and the change request's merge, or its latest
  # close (its last update when no close event is left).
  @finish_sql """
  GREATEST(
    w.inserted_at,
    CASE WHEN c.state = 'merged' THEN c.merged_at
         ELSE COALESCE(
           (SELECT max(e.inserted_at) FROM change_request_events e
            WHERE e.change_request_id = c.id AND e.to_state = 'closed'),
           c.updated_at)
    END
  )
  """

  # The webhook a registration at the limit deletes: disabled ones first,
  # earliest disabled first, then those of a merged or closed change
  # request, earliest finish first; ties go to the first registered, then
  # the lowest id. Locks no row.
  @prunable_sql """
  SELECT w.id FROM project_webhooks w
  LEFT JOIN change_requests c
    ON w.state = 'active' AND c.project_id = w.project_id
    AND c.number = w.change_request_number AND c.state IN ('merged', 'closed')
  WHERE w.project_id = $1 AND w.service_grant_id IS NULL
    AND (w.state = 'disabled' OR c.id IS NOT NULL)
  ORDER BY w.state = 'disabled' DESC,
    CASE WHEN w.state = 'disabled' THEN w.disabled_at ELSE #{@finish_sql} END,
    w.inserted_at, w.id
  LIMIT 1
  """

  @doc "The most webhooks a project may hold."
  @spec max_webhooks() :: pos_integer()
  def max_webhooks, do: @max_webhooks

  ## Registration

  @doc """
  Registers a webhook from a decoded JSON body (`url`, `change_request`,
  `types`, `auth_token`) with `api_key`, the key recorded as the webhook's
  registrant. A new webhook gets a new signing secret; registering an
  existing one replaces its `types` and `auth_token` (a missing token
  clears it) and keeps its secret. Returns
  `{:ok, :created | :updated, webhook}`; a changeset keyed on `url`,
  `types`, `change_request` or `auth_token`; `{:unprocessable, detail}` at the
  limit; or `{:invalid_body, errors}` when the body is not an object.
  """
  @spec register(Project.t(), ApiKey.t(), term()) ::
          {:ok, :created | :updated, Webhook.t()}
          | {:error, Ecto.Changeset.t() | {:unprocessable, String.t()} | {:invalid_body, map()}}
  def register(%Project{} = project, %ApiKey{} = api_key, body) when is_map(body) do
    with {:ok, attrs} <- registration_params(project, body) do
      Repo.transaction(fn ->
        ProjectEvents.lock_feed(project.id)
        upsert(project, api_key, attrs, DateTime.utc_now())
      end)
      |> case do
        {:ok, {:created, webhook, nil}} ->
          {:ok, :created, webhook}

        {:ok, {:created, webhook, pruned}} ->
          Logger.info(
            "Deleted webhook #{pruned} of project #{project.slug} (#{project.id}) to make room " <>
              "for webhook #{webhook.id} at the #{@max_webhooks}-webhook limit"
          )

          {:ok, :created, webhook}

        {:ok, {kind, webhook}} ->
          {:ok, kind, webhook}

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  def register(%Project{}, %ApiKey{}, _body),
    do: {:error, {:invalid_body, %{body: ["must be a JSON object"]}}}

  @doc """
  Validates the `url`, `change_request`, `types` and `auth_token` of a
  registration body with the rules of `register/3`. Also used by service
  registrations (`GoodFlows.ServiceWebhooks`).
  """
  @spec registration_params(Project.t(), map()) :: {:ok, map()} | {:error, Ecto.Changeset.t()}
  def registration_params(project, body) do
    types = %{url: :string, change_request: :integer, types: {:array, :string}}

    {%{change_request: nil, types: [], auth_token: nil}, Map.put(types, :auth_token, :string)}
    |> Ecto.Changeset.cast(body, Map.keys(types))
    |> Ecto.Changeset.validate_required(:url, message: "is required: an https URL")
    |> Ecto.Changeset.validate_change(:url, fn :url, url ->
      case Address.check_url(url) do
        {:ok, _host} -> []
        {:error, message} -> [url: message]
      end
    end)
    |> Ecto.Changeset.validate_change(:types, fn :types, types ->
      case types -- ProjectEvents.types() do
        [] ->
          []

        unknown ->
          [
            types:
              "names unknown event types #{Enum.join(unknown, ", ")}; use types of the event feed"
          ]
      end
    end)
    |> validate_change_request(project.id)
    |> validate_auth_token(Map.get(body, "auth_token"))
    |> Ecto.Changeset.apply_action(:register)
    |> case do
      {:ok, attrs} -> {:ok, %{attrs | types: attrs.types || []}}
      error -> error
    end
  end

  # Checked on the raw value: casting would turn "" or blanks into nil.
  # The message never carries the value.
  defp validate_auth_token(changeset, nil), do: changeset

  defp validate_auth_token(changeset, token)
       when is_binary(token) and byte_size(token) in 1..@max_auth_token_bytes//1 do
    if token =~ ~r/\A[\x21-\x7E]+\z/,
      do: Ecto.Changeset.put_change(changeset, :auth_token, token),
      else: auth_token_error(changeset)
  end

  defp validate_auth_token(changeset, _token), do: auth_token_error(changeset)

  defp auth_token_error(changeset) do
    Ecto.Changeset.add_error(
      changeset,
      :auth_token,
      "must be a string of 1 to #{@max_auth_token_bytes} visible ASCII characters " <>
        "(U+0021 to U+007E, no spaces) or null; send the bearer token your receiver expects"
    )
  end

  defp validate_change_request(changeset, project_id) do
    changeset
    |> Ecto.Changeset.validate_number(:change_request, greater_than: 0)
    |> Ecto.Changeset.validate_change(:change_request, fn :change_request, number ->
      exists? =
        changeset.errors[:change_request] != nil or number < 1 or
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

  defp upsert(project, api_key, attrs, now) do
    sha = :sha256 |> :crypto.hash(attrs.url) |> Base.encode16(case: :lower)

    case existing(project.id, sha, attrs.change_request) do
      %Webhook{state: "active"} = webhook ->
        {:updated,
         update!(webhook,
           types: attrs.types,
           auth_token: attrs.auth_token,
           api_key_id: api_key.id
         )}

      %Webhook{} = webhook ->
        after_id = watermark(project.id)

        # A fan-out that raced the disable can leave a delivery behind;
        # a disabled webhook registered again gets only newer events.
        Repo.delete_all(
          from d in Delivery, where: d.webhook_id == ^webhook.id and d.event_id <= ^after_id
        )

        {:updated,
         update!(webhook,
           types: attrs.types,
           auth_token: attrs.auth_token,
           api_key_id: api_key.id,
           state: "active",
           disabled_reason: nil,
           disabled_at: nil,
           paused_until: nil,
           deliver_after_event_id: after_id
         )}

      nil ->
        pruned = make_room(project.id)

        # Not logged: Ecto logs the URL, token and secret before encrypting them.
        webhook =
          Repo.insert!(
            %Webhook{
              project_id: project.id,
              change_request_number: attrs.change_request,
              types: attrs.types,
              url: attrs.url,
              url_sha256: sha,
              url_host: url_host(attrs.url),
              auth_token: attrs.auth_token,
              signing_secret: Signature.generate_secret(),
              api_key_id: api_key.id,
              deliver_after_event_id: watermark(project.id),
              inserted_at: now,
              updated_at: now
            },
            log: false
          )

        {:created, webhook, pruned}
    end
  end

  # At the limit, deletes the oldest prunable webhook (disabled, or of a
  # merged or closed change request) and returns its id, or rolls back
  # when none is. Returns nil below the limit, and when the pick was
  # deleted by a DELETE or the cleanup first: the project then has room.
  # The pick reads change_requests without locking them: merge, close and
  # reopen lock that row before the feed lock this runs under.
  defp make_room(project_id) do
    if count(project_id) >= @max_webhooks do
      %{rows: rows} = Repo.query!(@prunable_sql, [Ecto.UUID.dump!(project_id)], log: false)

      case rows do
        [] -> Repo.rollback(limit_error())
        [[id]] -> prune(Ecto.UUID.load!(id))
      end
    end
  end

  defp prune(id) do
    case Repo.delete_all(from w in Webhook, where: w.id == ^id) do
      {1, _rows} -> id
      {0, _rows} -> nil
    end
  end

  defp limit_error do
    {:unprocessable,
     "The project already holds #{@max_webhooks} webhooks and none is disabled or of a merged " <>
       "or closed change request; delete one it no longer needs, then register again"}
  end

  defp existing(project_id, sha, number),
    do: Repo.one(from w in rest(), where: ^identity(project_id, sha, number))

  @doc """
  The condition of a webhook with the project, URL SHA-256 and change
  request (nil matching nil) of a registration.
  """
  @spec identity(Ecto.UUID.t(), String.t(), pos_integer() | nil) :: Ecto.Query.dynamic_expr()
  def identity(project_id, sha, nil),
    do:
      dynamic(
        [w],
        w.project_id == ^project_id and w.url_sha256 == ^sha and is_nil(w.change_request_number)
      )

  def identity(project_id, sha, number),
    do:
      dynamic(
        [w],
        w.project_id == ^project_id and w.url_sha256 == ^sha and
          w.change_request_number == ^number
      )

  # REST webhooks: those no service grant owns. Every REST read and write
  # goes through it, so REST never sees a service subscription.
  defp rest, do: from(w in Webhook, where: is_nil(w.service_grant_id))

  # Not logged: Ecto logs the token and secrets before encrypting them.
  defp update!(webhook, changes),
    do: webhook |> Ecto.Changeset.change(changes) |> Repo.update!(log: false)

  defp count(project_id),
    do: Repo.aggregate(from(w in rest(), where: w.project_id == ^project_id), :count)

  @doc "The highest event id the project has had; read under the feed lock."
  @spec watermark(Ecto.UUID.t()) :: non_neg_integer()
  def watermark(project_id) do
    Repo.one(
      from p in Project,
        left_join: e in Event,
        on: e.project_id == p.id,
        where: p.id == ^project_id,
        group_by: p.events_deleted_through,
        select:
          fragment(
            "GREATEST(COALESCE(max(?), 0), COALESCE(?, 0))",
            e.id,
            p.events_deleted_through
          )
    )
  end

  defp url_host(url), do: URI.parse(url).host |> String.downcase()

  @doc """
  The project's webhooks, newest first; with `"change_request"` only that
  change request's. A `change_request` that is not a positive integer or
  names no change request of the project is a changeset error.
  """
  @spec list(Project.t(), map()) :: {:ok, [Webhook.t()]} | {:error, Ecto.Changeset.t()}
  def list(%Project{id: project_id}, params) do
    {%{change_request: nil}, %{change_request: :integer}}
    |> Ecto.Changeset.cast(params, [:change_request], empty_values: [])
    |> validate_change_request(project_id)
    |> Ecto.Changeset.apply_action(:list)
    |> case do
      {:ok, %{change_request: number}} ->
        {:ok,
         rest()
         |> where(project_id: ^project_id)
         |> then(&if number, do: where(&1, change_request_number: ^number), else: &1)
         |> order_by(desc: :inserted_at, desc: :id)
         |> Repo.all()}

      error ->
        error
    end
  end

  @doc "Deletes webhook `id` of the project with its pending deliveries."
  @spec delete(Project.t(), term()) :: :ok | {:error, :not_found}
  def delete(%Project{id: project_id}, id) do
    with {:ok, uuid} <- Ecto.UUID.cast(id),
         {1, _rows} <-
           Repo.delete_all(from w in rest(), where: w.id == ^uuid and w.project_id == ^project_id) do
      :ok
    else
      _missing -> {:error, :not_found}
    end
  end

  @doc """
  Replaces the signing secret of webhook `id` of the project with a new
  one and keeps the replaced secret as the previous one, which also signs
  deliveries for 24 hours; any older previous secret is dropped. The
  webhook's row is locked, so concurrent rotations take effect one after
  another and each one's secret is the next one's previous. State,
  pending deliveries and the registering key are untouched. Returns the
  webhook with its new `signing_secret`. An id that is malformed, unknown
  or of another project gets the same `{:not_found, detail}` error; an
  id that is not valid UTF-8 is named by its `inspect/1` form.
  """
  @spec rotate_secret(Project.t(), String.t()) ::
          {:ok, Webhook.t()} | {:error, {:not_found, String.t()}}
  def rotate_secret(%Project{id: project_id} = project, id) do
    with {:ok, uuid} <- Ecto.UUID.cast(id),
         {:ok, webhook} <- Repo.transaction(fn -> rotate_locked(project_id, uuid) end) do
      {:ok, webhook}
    else
      _missing ->
        shown = if String.valid?(id), do: id, else: inspect(id)

        {:error,
         {:not_found,
          "No webhook #{shown} in project #{project.slug}; list the project's webhooks " <>
            "with GET /api/v1/projects/#{project.slug}/webhooks to find its id"}}
    end
  end

  defp rotate_locked(project_id, uuid) do
    Repo.one(
      from w in rest(),
        where: w.id == ^uuid and w.project_id == ^project_id,
        lock: "FOR UPDATE"
    )
    |> case do
      nil ->
        Repo.rollback(:not_found)

      webhook ->
        update!(webhook,
          previous_signing_secret: webhook.signing_secret,
          signing_secret: Signature.generate_secret(),
          signing_secret_rotated_at: DateTime.utc_now()
        )
    end
  end

  ## Outbox and fan-out

  @doc """
  Called by `GoodFlows.ProjectEvents.record/5` inside the event's
  transaction, after the feed lock: adds an outbox row for the event while
  the project has an active webhook.
  """
  @spec record_outbox(Ecto.UUID.t(), pos_integer()) :: :ok
  def record_outbox(project_id, event_id) do
    Repo.query!(
      """
      INSERT INTO project_webhook_outbox (event_id)
      SELECT $1 WHERE EXISTS (
        SELECT 1 FROM project_webhooks WHERE project_id = $2 AND state = 'active'
      )
      """,
      [event_id, Ecto.UUID.dump!(project_id)],
      log: false
    )

    :ok
  end

  @doc """
  Turns committed outbox rows into one delivery per active webhook whose
  change request and types match and that was registered before the
  event. Returns the number of outbox rows taken.
  """
  @spec fan_out(DateTime.t()) :: non_neg_integer()
  def fan_out(now) do
    %{rows: [[taken]]} =
      Repo.query!(
        """
        WITH taken AS (
          DELETE FROM project_webhook_outbox
          WHERE event_id IN (
            SELECT event_id FROM project_webhook_outbox
            ORDER BY event_id LIMIT $2 FOR UPDATE SKIP LOCKED
          )
          RETURNING event_id
        ), inserted AS (
          INSERT INTO project_webhook_deliveries
            (webhook_id, event_id, attempts, next_attempt_at, expires_at, inserted_at)
          SELECT w.id, e.id, 0, $1, e.inserted_at + make_interval(hours => $3), $1
          FROM taken t
          JOIN project_events e ON e.id = t.event_id
          JOIN project_webhooks w ON w.project_id = e.project_id
          WHERE w.state = 'active'
            AND e.id > w.deliver_after_event_id
            AND (w.change_request_number IS NULL OR w.change_request_number = e.change_request_number)
            AND (cardinality(w.types) = 0 OR e.type = ANY(w.types))
            AND (w.service_user_id IS NULL OR NOT EXISTS (
              SELECT 1 FROM account_users au
              WHERE au.id = e.actor_membership_id AND au.user_id = w.service_user_id
            ))
          ON CONFLICT DO NOTHING
          RETURNING 1
        )
        SELECT count(*) FROM taken
        """,
        [now, @fan_out_batch, @delivery_window_hours],
        log: false
      )

    taken
  end

  ## Delivery

  @doc """
  Leases up to `limit` active, unpaused webhooks with a due delivery and
  no live lease to `token`, least recently attempted first. Returns their
  ids.
  """
  @spec claim(non_neg_integer(), Ecto.UUID.t(), DateTime.t()) :: [Ecto.UUID.t()]
  def claim(0, _token, _now), do: []

  # The pick is a materialized CTE: as an `IN (... LIMIT)` subquery the
  # planner rescans it per row and leases more than `limit` webhooks.
  def claim(limit, token, now) do
    %{rows: rows} =
      Repo.query!(
        """
        WITH picked AS MATERIALIZED (
          SELECT w.id FROM project_webhooks w
          WHERE w.state = 'active'
            AND (w.lease_until IS NULL OR w.lease_until < $3)
            AND (w.paused_until IS NULL OR w.paused_until <= $3)
            AND w.id IN (
              SELECT d.webhook_id FROM project_webhook_deliveries d WHERE d.next_attempt_at <= $3
            )
          ORDER BY w.last_delivery_at NULLS FIRST
          LIMIT $4
          FOR UPDATE SKIP LOCKED
        )
        UPDATE project_webhooks w SET lease_token = $1, lease_until = $2
        FROM picked WHERE w.id = picked.id
        RETURNING w.id
        """,
        [Ecto.UUID.dump!(token), DateTime.add(now, @lease_seconds), now, limit],
        log: false
      )

    Enum.map(rows, fn [id] -> Ecto.UUID.load!(id) end)
  end

  @doc """
  Delivers the due deliveries of a webhook leased to `token`, one at a
  time, oldest event first, until none is due, an attempt times out or
  cannot connect, or the webhook is paused, disabled or gone; then
  releases the lease.
  """
  @spec deliver(Ecto.UUID.t(), Ecto.UUID.t()) :: :ok
  def deliver(webhook_id, token) do
    case next_delivery(webhook_id, token, DateTime.utc_now()) do
      {:ok, webhook, delivery} ->
        case attempt(webhook, delivery) do
          :continue -> deliver(webhook_id, token)
          :stop -> release(webhook_id, token)
        end

      :none ->
        release(webhook_id, token)
    end
  end

  defp next_delivery(webhook_id, token, now) do
    renewed =
      Repo.update_all(
        from(w in Webhook,
          where:
            w.id == ^webhook_id and w.lease_token == ^token and w.state == "active" and
              (is_nil(w.paused_until) or w.paused_until <= ^now),
          select: w
        ),
        set: [lease_until: DateTime.add(now, @lease_seconds)]
      )

    with {1, [webhook]} <- renewed do
      Repo.delete_all(
        from d in Delivery, where: d.webhook_id == ^webhook_id and d.expires_at <= ^now
      )

      Repo.one(
        from d in Delivery,
          where: d.webhook_id == ^webhook_id and d.next_attempt_at <= ^now,
          order_by: d.event_id,
          limit: 1
      )
      |> case do
        nil -> :none
        delivery -> {:ok, webhook, delivery}
      end
    else
      _other -> :none
    end
  end

  defp release(webhook_id, token) do
    Repo.update_all(
      from(w in Webhook, where: w.id == ^webhook_id and w.lease_token == ^token),
      set: [lease_token: nil, lease_until: nil]
    )

    :ok
  end

  defp attempt(webhook, delivery) do
    now = DateTime.utc_now()

    with nil <- refusal(webhook, now),
         {%Event{} = event, slug} <- event_and_slug(delivery.event_id),
         %Webhook{} = webhook <- with_secret(webhook) do
      body = payload(webhook, slug, event)
      outcome(Sender.send(webhook, body, headers(webhook, event.id, body)), webhook, delivery)
    else
      skip when skip in [nil, :skip] ->
        Repo.delete_all(from d in Delivery, where: d.id == ^delivery.id)
        :continue

      :gone ->
        :stop

      reason when is_binary(reason) ->
        disable(webhook.id, reason, now)
        :stop
    end
  end

  # A REST webhook needs its registering key; a service subscription its
  # grant's live webhook permission on the project and its destination.
  defp refusal(%Webhook{service_grant_id: nil} = webhook, now),
    do: key_refusal(webhook.api_key_id, now)

  defp refusal(%Webhook{} = webhook, _now), do: ServiceWebhooks.delivery_refusal(webhook)

  # A webhook registered before signing, or by the code before it during
  # a deploy, gets a secret before its first signed attempt. A rotation
  # that committed first wins; the webhook is read again either way.
  defp with_secret(%Webhook{signing_secret: nil} = webhook) do
    Repo.update_all(
      from(w in Webhook, where: w.id == ^webhook.id and is_nil(w.signing_secret)),
      [set: [signing_secret: Signature.generate_secret()]],
      log: false
    )

    Repo.get(Webhook, webhook.id) || :gone
  end

  defp with_secret(%Webhook{} = webhook), do: webhook

  # Signed now, with the secrets current now: the previous secret signs
  # too within 24 hours of the rotation that replaced it.
  defp headers(webhook, event_id, body) do
    now = DateTime.utc_now()

    previous =
      if webhook.previous_signing_secret && webhook.signing_secret_rotated_at &&
           DateTime.after?(
             DateTime.add(webhook.signing_secret_rotated_at, @delivery_window_hours, :hour),
             now
           ),
         do: [webhook.previous_signing_secret],
         else: []

    authorization =
      if webhook.auth_token, do: [{"authorization", "Bearer " <> webhook.auth_token}], else: []

    [{"idempotency-key", Integer.to_string(event_id)}] ++
      Signature.headers(
        [webhook.signing_secret | previous],
        Integer.to_string(event_id),
        DateTime.to_unix(now),
        body
      ) ++ authorization
  end

  defp event_and_slug(event_id) do
    Repo.one(
      from e in Event,
        join: p in Project,
        on: p.id == e.project_id,
        where: e.id == ^event_id,
        preload: :actor_membership,
        select: {e, p.slug}
    )
  end

  defp payload(webhook, slug, event) do
    Jason.encode!(%{
      format: "goodflows-webhook/1",
      project: slug,
      webhook_id: webhook.id,
      event: EventJSON.sk_event(event)
    })
  end

  defp outcome({:status, status, _headers}, webhook, delivery) when status in 200..299 do
    finish(webhook, delivery, status, nil)
    :continue
  end

  defp outcome({:status, 429, headers}, webhook, delivery) do
    now = DateTime.utc_now()

    resume =
      retry_after(Map.get(headers, "retry-after", []), now) ||
        backoff(delivery.attempts + 1, now)

    message =
      "the receiver answered 429; deliveries to this webhook wait until " <>
        DateTime.to_iso8601(resume)

    Repo.transaction(fn ->
      Repo.update_all(from(w in Webhook, where: w.id == ^webhook.id and w.state == "active"),
        set: [paused_until: resume]
      )

      retry(webhook, delivery, now, resume, 429, message)
    end)

    :stop
  end

  defp outcome({:status, status, _headers}, webhook, delivery) when status in [404, 410] do
    reason =
      "the receiver at #{webhook.url_host} answered #{status}; register the webhook again " <>
        "with a URL that is live"

    record_attempt(webhook.id, delivery.event_id, DateTime.utc_now(), status, reason)
    disable(webhook.id, reason, DateTime.utc_now())
    :stop
  end

  defp outcome({:status, status, _headers}, %Webhook{auth_token: token} = webhook, delivery)
       when status in [401, 403] and is_binary(token) do
    reason =
      "the receiver at #{webhook.url_host} answered #{status}, rejecting this webhook's " <>
        "credentials; " <> credentials_advice(webhook)

    record_attempt(webhook.id, delivery.event_id, DateTime.utc_now(), status, reason)
    disable(webhook.id, reason, DateTime.utc_now())
    :stop
  end

  defp outcome({:status, status, _headers}, webhook, delivery)
       when status == 408 or status in 500..599 do
    now = DateTime.utc_now()

    Repo.transaction(fn ->
      retry(
        webhook,
        delivery,
        now,
        backoff(delivery.attempts + 1, now),
        status,
        "the receiver answered #{status}; retrying"
      )
    end)

    :continue
  end

  defp outcome({:status, status, _headers}, webhook, delivery) do
    finish(
      webhook,
      delivery,
      status,
      "the receiver answered #{status}; this event is not retried"
    )

    :continue
  end

  defp outcome({:error, message}, webhook, delivery) do
    now = DateTime.utc_now()
    Logger.warning("Webhook #{webhook.id} delivery to #{webhook.url_host} failed: #{message}")

    Repo.transaction(fn ->
      retry(webhook, delivery, now, backoff(delivery.attempts + 1, now), nil, message)
    end)

    # Release the lease: a dead receiver's backlog must not hold this
    # node's slot while other webhooks wait.
    :stop
  end

  defp outcome({:refused, reason}, webhook, delivery) do
    now = DateTime.utc_now()
    Logger.warning("Webhook #{webhook.id} disabled: #{reason}")
    record_attempt(webhook.id, delivery.event_id, now, nil, reason)
    disable(webhook.id, reason, now)
    :stop
  end

  defp credentials_advice(%Webhook{service_grant_id: nil}),
    do: "register the webhook again with an auth_token the receiver accepts"

  defp credentials_advice(%Webhook{}),
    do: "register the webhook again and submit a key the receiver accepts on its setup page"

  defp finish(webhook, delivery, status, error) do
    Repo.transaction(fn ->
      Repo.delete_all(from d in Delivery, where: d.id == ^delivery.id)
      record_attempt(webhook.id, delivery.event_id, DateTime.utc_now(), status, error)
    end)
  end

  # Schedules the next attempt, or drops the delivery once its 24 hours
  # have passed.
  defp retry(webhook, delivery, now, next, status, error) do
    if DateTime.compare(now, delivery.expires_at) == :lt do
      next = Enum.min([next, delivery.expires_at], DateTime)

      Repo.update_all(from(d in Delivery, where: d.id == ^delivery.id),
        set: [attempts: delivery.attempts + 1, next_attempt_at: next]
      )

      record_attempt(webhook.id, delivery.event_id, now, status, error)
    else
      Repo.delete_all(from d in Delivery, where: d.id == ^delivery.id)

      record_attempt(
        webhook.id,
        delivery.event_id,
        now,
        status,
        error <> "; dropped 24 hours after the event"
      )
    end
  end

  defp record_attempt(webhook_id, event_id, at, status, error) do
    Repo.update_all(from(w in Webhook, where: w.id == ^webhook_id),
      set: [
        last_delivery_event_id: event_id,
        last_delivery_at: at,
        last_delivery_status: status,
        last_delivery_error: error && bounded(error)
      ]
    )
  end

  defp bounded(text) when byte_size(text) <= @max_error_bytes, do: text

  defp bounded(text),
    do: String.slice(text, 0, @max_error_bytes - 3) <> "..."

  @doc """
  The wait after the `attempt`th failed attempt: the base delay
  (`config :good_flows, :webhook_backoff_base_ms`, default 10 seconds)
  doubled per earlier attempt, at most an hour.
  """
  @spec backoff(pos_integer(), DateTime.t()) :: DateTime.t()
  def backoff(attempt, now) do
    base = Application.get_env(:good_flows, :webhook_backoff_base_ms, @default_backoff_base_ms)
    delay = min(base * Integer.pow(2, min(attempt - 1, 30)), @max_backoff_ms)
    DateTime.add(now, delay, :millisecond)
  end

  @doc """
  The time a `Retry-After` header (seconds or an HTTP date) names, or nil.
  A time more than 24 hours ahead, the delivery window, is invalid, and so nil.
  """
  @spec retry_after([String.t()], DateTime.t()) :: DateTime.t() | nil
  def retry_after([value | _rest], now) do
    value = String.trim(value)

    cond do
      value =~ ~r/\A0*\d{1,6}\z/ -> retry_after_seconds(String.to_integer(value), now)
      http_date?(value) -> http_date(value, now)
      true -> nil
    end
  end

  def retry_after(_values, _now), do: nil

  defp retry_after_seconds(seconds, now) when seconds <= @delivery_window_hours * 3600,
    do: DateTime.add(now, seconds)

  defp retry_after_seconds(_seconds, _now), do: nil

  # The three HTTP-date forms (RFC 9110): IMF-fixdate, RFC 850 and asctime.
  defp http_date?(value),
    do:
      value =~
        ~r/\A(?:[A-Za-z]{3}, \d{2} [A-Za-z]{3} \d{4} \d{2}:\d{2}:\d{2} GMT|[A-Za-z]{6,9}, \d{2}-[A-Za-z]{3}-\d{2} \d{2}:\d{2}:\d{2} GMT|[A-Za-z]{3} [A-Za-z]{3} [ \d]\d \d{2}:\d{2}:\d{2} \d{4})\z/

  defp http_date(value, now) do
    with {{_y, _m, _d}, {_h, _min, _s}} = erl <-
           :httpd_util.convert_request_date(String.to_charlist(value)),
         {:ok, naive} <- NaiveDateTime.from_erl(erl),
         {:ok, at} <- DateTime.from_naive(naive, "Etc/UTC") do
      later(at, now)
    else
      _bad -> nil
    end
  catch
    _kind, _reason -> nil
  end

  defp later(at, now) do
    cond do
      DateTime.compare(at, now) != :gt -> now
      DateTime.diff(at, now) > @delivery_window_hours * 3600 -> nil
      true -> at
    end
  end

  ## Disabling

  @doc """
  Disables an active webhook with `reason` and drops its pending
  deliveries. Returns whether it was active.
  """
  @spec disable(Ecto.UUID.t(), String.t(), DateTime.t()) :: boolean()
  def disable(webhook_id, reason, now) do
    {:ok, disabled} =
      Repo.transaction(fn ->
        {count, _rows} =
          Repo.update_all(
            from(w in Webhook, where: w.id == ^webhook_id and w.state == "active"),
            set: [state: "disabled", disabled_reason: reason, disabled_at: now, paused_until: nil]
          )

        Repo.delete_all(from d in Delivery, where: d.webhook_id == ^webhook_id)
        count == 1
      end)

    disabled
  end

  @doc """
  Disables the active webhooks `api_key` last registered, because it was
  revoked, and drops their pending deliveries.
  """
  @spec disable_for_key(ApiKey.t()) :: non_neg_integer()
  def disable_for_key(%ApiKey{id: key_id}) do
    now = DateTime.utc_now()

    ids =
      Repo.all(
        from w in Webhook, where: w.api_key_id == ^key_id and w.state == "active", select: w.id
      )

    Enum.count(ids, &disable(&1, key_reason("was revoked"), now))
  end

  defp key_refusal(nil, _now), do: key_reason("no longer exists")

  defp key_refusal(key_id, now) do
    case Repo.get(ApiKey, key_id) do
      nil -> key_reason("no longer exists")
      %ApiKey{status: :revoked} -> key_reason("was revoked")
      %ApiKey{expires_at: nil} -> nil
      %ApiKey{expires_at: at} -> if DateTime.after?(at, now), do: nil, else: key_reason("expired")
    end
  end

  defp key_reason(what),
    do: "the API key that registered this webhook #{what}; register it again with a valid sk_ key"

  ## Cleanup

  @doc """
  Deletes webhooks of a change request `merged` or `closed` more than 7
  days before `now` (from the later of its latest merge or close and the
  webhook's first registration), deletes webhooks disabled more than 7
  days before `now`, and disables active webhooks whose registering key
  expired, was revoked or is gone. Returns the counts.
  """
  @spec cleanup(DateTime.t()) :: %{
          webhooks_finished: non_neg_integer(),
          webhooks_expired: non_neg_integer(),
          webhooks_key_disabled: non_neg_integer()
        }
  def cleanup(now \\ DateTime.utc_now()) do
    cutoff = DateTime.add(now, -@retention_days, :day)

    %{num_rows: finished} =
      Repo.query!(
        """
        DELETE FROM project_webhooks w USING change_requests c
        WHERE c.project_id = w.project_id AND c.number = w.change_request_number
          AND c.state IN ('merged', 'closed')
          AND #{@finish_sql} < $1
        """,
        [cutoff],
        log: false
      )

    {expired, _rows} =
      Repo.delete_all(from w in Webhook, where: w.state == "disabled" and w.disabled_at < ^cutoff)

    stale_keys =
      Repo.all(
        from w in Webhook,
          left_join: k in ApiKey,
          on: k.id == w.api_key_id,
          where: w.state == "active" and is_nil(w.service_grant_id),
          where:
            is_nil(k.id) or k.status == :revoked or
              (not is_nil(k.expires_at) and k.expires_at <= ^DateTime.truncate(now, :second)),
          select: w
      )

    disabled =
      Enum.count(stale_keys, fn webhook ->
        reason = key_refusal(webhook.api_key_id, now)
        reason != nil and disable(webhook.id, reason, now)
      end)

    %{webhooks_finished: finished, webhooks_expired: expired, webhooks_key_disabled: disabled}
  end
end
