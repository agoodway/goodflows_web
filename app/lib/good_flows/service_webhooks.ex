defmodule GoodFlows.ServiceWebhooks do
  @moduledoc """
  Webhooks a service identity's OAuth grant manages for itself over MCP
  (the `service-webhooks` capability).

  A subscription is a `GoodFlows.Webhooks.Webhook` row whose
  `service_grant_id` names the grant that registered it, on one project.
  It shares delivery, payload, signing, retries and cleanup with REST
  webhooks (`GoodFlows.Webhooks`), which never read, change or delete it.
  Its bearer key is the one submitted on its setup page, never an MCP
  argument.

  ## Lifecycle

  `register/3` needs `mcp:webhooks` on the project's live orchestrator
  entry of the calling grant and an approved destination: the built-in
  Grok routine pattern or an exact URL an owner or admin approved for the
  account (`approve_destination/3`). It leaves the subscription in
  `awaiting_key` with a setup link valid for 15 minutes; registering the
  same project, URL and change request again with the same grant replaces
  the filters, pauses delivery, drops queued deliveries and makes every
  earlier link, key and ping stale (`setup_generation`). Another grant's
  or a REST webhook's match is refused.

  `submit_key/2` takes the key from the setup page once, moves the
  subscription to `verifying` and queues a ping. The dispatcher sends it
  (`claim_probes/3`, `probe/2`): `{"type":"webhook_ping"}` with the key as
  bearer token. Only `200` for the current generation activates it, and
  only events recorded after activation are delivered. Transient failures
  retry as deliveries do, for 24 hours; `401` or `403` disables it as a
  refused key; any other answer disables it.

  Ending the grant's project entry deletes its subscriptions there
  (`release!/1`, `release_grant!/1`), which cancels setup, pings and
  queued deliveries and frees the destination for fresh setup. Removing a
  destination approval disables its subscriptions and invalidates their
  links; approving it again revives none.

  Nothing here logs or returns a key, a link token, a signing secret or
  a URL beyond its host.
  """
  import Ecto.Query

  alias GoodFlows.Accounts.{Account, User}
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Projects.Project
  alias GoodFlows.Repo
  alias GoodFlows.ServiceAccounts
  alias GoodFlows.ServiceAccounts.{Access, Grant, ServiceAccount}
  alias GoodFlows.ServiceWebhooks.Destination
  alias GoodFlows.Webhooks
  alias GoodFlows.Webhooks.{Address, Delivery, Sender, Signature, Webhook}

  @max_subscriptions 100
  @setup_minutes 15
  @probe_window_hours 24
  @lease_seconds 60
  @max_key_bytes 4096
  @ping ~s({"type":"webhook_ping"})
  @builtin ~r/\Ahttps:\/\/api2\.cursor\.sh\/automations\/webhook\/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\z/

  @doc "The most service subscriptions a project may hold."
  @spec max_subscriptions() :: pos_integer()
  def max_subscriptions, do: @max_subscriptions

  @doc "The body of every verification ping."
  @spec ping_body() :: String.t()
  def ping_body, do: @ping

  ## Destinations

  @doc "The account's approved destinations, newest first."
  @spec list_destinations(Account.t()) :: [Destination.t()]
  def list_destinations(%Account{id: account_id}) do
    Repo.all(
      from d in Destination,
        where: d.account_id == ^account_id,
        order_by: [desc: d.inserted_at, desc: d.id]
    )
  end

  @doc "A short fingerprint of a URL's SHA-256, for pages that may not show the URL."
  @spec fingerprint(String.t()) :: String.t()
  def fingerprint(sha), do: String.slice(sha, 0, 12)

  @doc """
  Approves the exact `url` as a destination for the account's service
  subscriptions. Only an owner or admin may. The URL must pass the webhook
  URL checks and carry no fragment. Approving one already approved returns
  it.
  """
  @spec approve_destination(User.t(), Account.t(), term()) ::
          {:ok, Destination.t()} | {:error, :forbidden | String.t()}
  def approve_destination(%User{} = actor, %Account{} = account, url) do
    with true <- ServiceAccounts.manager?(actor, account) || {:error, :forbidden},
         :ok <- check_destination_url(url) do
      sha = sha256(url)

      Repo.insert!(
        %Destination{
          account_id: account.id,
          url: url,
          url_sha256: sha,
          url_host: host(url),
          approved_by_user_id: actor.id,
          approved_by_email: actor.email
        },
        on_conflict: :nothing,
        conflict_target: [:account_id, :url_sha256],
        log: false
      )

      {:ok, Repo.get_by!(Destination, account_id: account.id, url_sha256: sha)}
    end
  end

  defp check_destination_url(url) when is_binary(url) do
    with {:ok, _host} <- Address.check_url(url),
         {:ok, %URI{fragment: nil}} <- URI.new(url) do
      :ok
    else
      {:ok, %URI{}} -> {:error, "must not carry a fragment (#…); approve the URL without it"}
      {:error, message} when is_binary(message) -> {:error, message}
    end
  end

  defp check_destination_url(_url), do: {:error, "is required: an https URL"}

  @doc """
  Removes an approved destination. Its subscriptions are disabled, their
  setup links and pings stop working and their queued deliveries are
  dropped; approving the URL again revives none of them.
  """
  @spec remove_destination(User.t(), Account.t(), term()) ::
          :ok | {:error, :forbidden | :not_found}
  def remove_destination(%User{} = actor, %Account{} = account, id) do
    with true <- ServiceAccounts.manager?(actor, account) || {:error, :forbidden},
         {:ok, uuid} <- Ecto.UUID.cast(id) do
      Repo.transaction(fn ->
        destination =
          Repo.one(
            from d in Destination,
              where: d.id == ^uuid and d.account_id == ^account.id,
              lock: "FOR UPDATE"
          ) || Repo.rollback(:not_found)

        ids =
          Repo.all(from w in Webhook, where: w.destination_id == ^destination.id, select: w.id)

        stop!(
          ids,
          "an owner or admin removed the approval of its destination; register it again once " <>
            "the destination is approved"
        )

        Repo.delete!(destination)
        :ok
      end)
      |> case do
        {:ok, :ok} -> :ok
        error -> error
      end
    else
      :error -> {:error, :not_found}
      error -> error
    end
  end

  # Disables subscriptions for good: no link, ping or queued delivery of
  # theirs works any more.
  defp stop!([], _reason), do: :ok

  defp stop!(ids, reason) do
    now = DateTime.utc_now()

    Repo.update_all(from(w in Webhook, where: w.id in ^ids),
      set: [
        state: "disabled",
        disabled_reason: reason,
        disabled_at: now,
        paused_until: nil,
        setup_token_sha256: nil,
        probe_next_at: nil,
        updated_at: now
      ],
      inc: [setup_generation: 1]
    )

    Repo.delete_all(from d in Delivery, where: d.webhook_id in ^ids)
    :ok
  end

  # `{:ok, destination_id}` when the account may send to `url`: nil for
  # the built-in Grok routine pattern, else its approval.
  defp destination(account_id, url) do
    if builtin?(url) do
      {:ok, nil}
    else
      sha = sha256(url)

      case Repo.one(
             from d in Destination,
               where: d.account_id == ^account_id and d.url_sha256 == ^sha,
               select: d.id
           ) do
        nil -> :error
        id -> {:ok, id}
      end
    end
  end

  defp builtin?(url), do: is_binary(url) and url =~ @builtin

  # Whether a subscription's destination is still allowed.
  defp destination_allowed?(%Webhook{destination_id: nil, url: url}), do: builtin?(url)

  defp destination_allowed?(%Webhook{destination_id: id}),
    do: Repo.exists?(from d in Destination, where: d.id == ^id)

  ## Registration

  @doc """
  Registers or replaces the calling grant's subscription on `project` from
  MCP arguments (`url`, optional `types` and `change_request`). Returns the
  subscription in `awaiting_key` and the token of its new setup link.
  """
  @spec register(Access.t(), Project.t(), map()) ::
          {:ok, Webhook.t(), String.t()} | {:error, term()}
  def register(%{grant_id: grant_id} = access, %Project{} = project, args) do
    body = Map.take(args, ["url", "types", "change_request"])

    with {:ok, attrs} <- Webhooks.registration_params(project, body),
         {:ok, destination_id} <- approved(project, attrs.url) do
      token = new_token()

      Repo.transaction(fn ->
        grant = lock_grant!(grant_id)
        authorize!(access, project)
        ProjectEvents.lock_feed(project.id)
        hook = upsert!(grant, project, attrs, destination_id, token)
        log!(grant, "webhook registered on #{project.slug} for #{hook.url_host}")
        hook
      end)
      |> case do
        {:ok, hook} -> {:ok, hook, token}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  defp approved(project, url) do
    case destination(project.account_id, url) do
      {:ok, id} -> {:ok, id}
      :error -> {:error, :destination_not_approved}
    end
  end

  defp upsert!(grant, project, attrs, destination_id, token) do
    sha = sha256(attrs.url)
    now = DateTime.utc_now()
    identity = Webhooks.identity(project.id, sha, attrs.change_request)

    own =
      Repo.one(
        from w in Webhook,
          where: ^identity,
          where: w.service_grant_id == ^grant.id,
          lock: "FOR UPDATE"
      )

    other? =
      Repo.exists?(
        from w in Webhook,
          where: ^identity,
          where: is_nil(w.service_grant_id) or w.service_grant_id != ^grant.id
      )

    if other?, do: Repo.rollback(:taken)

    case own do
      %Webhook{} = hook ->
        Repo.delete_all(from d in Delivery, where: d.webhook_id == ^hook.id)

        hook
        |> Ecto.Changeset.change(
          setup_fields(token, now) ++
            [
              types: attrs.types,
              destination_id: destination_id,
              disabled_reason: nil,
              disabled_at: nil,
              setup_generation: hook.setup_generation + 1
            ]
        )
        |> Repo.update!(log: false)

      nil ->
        if count(project.id) >= @max_subscriptions, do: Repo.rollback(:limit)

        Repo.insert!(
          struct(
            Webhook,
            setup_fields(token, now) ++
              [
                project_id: project.id,
                change_request_number: attrs.change_request,
                types: attrs.types,
                url: attrs.url,
                url_sha256: sha,
                url_host: host(attrs.url),
                signing_secret: Signature.generate_secret(),
                service_grant_id: grant.id,
                service_user_id: grant.service_account.user_id,
                destination_id: destination_id,
                setup_generation: 1,
                inserted_at: now,
                updated_at: now
              ]
          ),
          log: false
        )
    end
  end

  # A fresh setup: paused, without a key, ping or lease, and a new link.
  defp setup_fields(token, now) do
    [
      state: "awaiting_key",
      auth_token: nil,
      paused_until: nil,
      lease_token: nil,
      lease_until: nil,
      setup_token_sha256: sha256(token),
      setup_expires_at: DateTime.add(now, @setup_minutes, :minute),
      setup_used_at: nil,
      probe_attempts: 0,
      probe_next_at: nil,
      probe_deadline_at: nil,
      ping_status: nil,
      ping_at: nil,
      ping_error: nil
    ]
  end

  defp count(project_id),
    do:
      Repo.aggregate(
        from(w in Webhook, where: w.project_id == ^project_id and not is_nil(w.service_grant_id)),
        :count
      )

  @doc "The calling grant's subscriptions on `project`, newest first."
  @spec list(Access.t(), Project.t()) :: [Webhook.t()]
  def list(%{grant_id: grant_id}, %Project{id: project_id}) do
    Repo.all(
      from w in Webhook,
        where: w.service_grant_id == ^grant_id and w.project_id == ^project_id,
        order_by: [desc: w.inserted_at, desc: w.id]
    )
  end

  @doc """
  Deletes the calling grant's subscription `id` on `project`, with its
  setup link, ping and queued deliveries. Another grant's id, or one of
  another project, is `:not_found`.
  """
  @spec delete(Access.t(), Project.t(), term()) :: :ok | {:error, :not_found}
  def delete(%{grant_id: grant_id} = access, %Project{} = project, id) do
    with {:ok, uuid} <- Ecto.UUID.cast(id),
         {:ok, :ok} <- Repo.transaction(fn -> delete_locked(grant_id, access, project, uuid) end) do
      :ok
    else
      _missing -> {:error, :not_found}
    end
  end

  defp delete_locked(grant_id, access, project, uuid) do
    grant = lock_grant!(grant_id)
    authorize!(access, project)

    query =
      from w in Webhook,
        where: w.id == ^uuid and w.service_grant_id == ^grant_id and w.project_id == ^project.id,
        select: w.url_host

    case Repo.delete_all(query) do
      {1, [url_host]} ->
        log!(grant, "webhook on #{project.slug} for #{url_host} deleted")
        :ok

      {0, _rows} ->
        Repo.rollback(:not_found)
    end
  end

  ## Setup page

  @doc """
  What the setup page for `token` shows: `{:form, hook}` while the link
  takes a key, `{:used, hook}` once one was submitted, `:expired`,
  `:paused` while service access is off or the project is archived, or
  `:invalid` for a link that is unknown, replaced, canceled or whose
  connection lost the project. Opening the page changes nothing.
  """
  @spec setup_status(String.t()) ::
          {:form | :used, Webhook.t()} | :expired | :paused | :invalid
  def setup_status(token) when is_binary(token) do
    with %Webhook{} = hook <- by_token(token),
         :live <- setup_pause(hook) do
      cond do
        hook.setup_used_at != nil -> {:used, hook}
        expired?(hook, DateTime.utc_now()) -> :expired
        hook.state == "awaiting_key" -> {:form, hook}
        true -> :invalid
      end
    else
      refusal when refusal in [:expired, :paused] -> refusal
      _invalid -> :invalid
    end
  end

  def setup_status(_token), do: :invalid

  @doc """
  Takes the key submitted on the setup page of `token`. Exactly one
  submission per link wins; it moves the subscription to `verifying` and
  queues its ping. The link, the grant's webhook permission on the project
  and the destination are checked again first.
  """
  @spec submit_key(String.t(), term()) ::
          {:ok, Webhook.t()} | {:error, :invalid_key | :expired | :used | :paused | :invalid}
  def submit_key(token, key) when is_binary(token) do
    with %Webhook{} = found <- by_token(token) || {:error, :invalid},
         :live <- setup_pause(found),
         :ok <- check_key(key) do
      Repo.transaction(fn -> submit_locked(found, token, key) end)
    else
      refusal when refusal in [:expired, :paused, :invalid] -> {:error, refusal}
      error -> error
    end
  end

  def submit_key(_token, _key), do: {:error, :invalid}

  defp submit_locked(found, token, key) do
    grant = lock_grant!(found.service_grant_id, :invalid)
    hook = lock_hook!(found.id, token)
    project = Repo.get!(Project, hook.project_id)
    now = DateTime.utc_now()

    cond do
      hook.setup_used_at != nil -> Repo.rollback(:used)
      hook.state != "awaiting_key" -> Repo.rollback(:invalid)
      expired?(hook, now) -> Repo.rollback(:expired)
      Project.archived?(project) -> Repo.rollback(:paused)
      true -> :ok
    end

    authorize!(%{grant_id: grant.id}, project, :invalid)
    destination_allowed?(hook) || Repo.rollback(:invalid)

    hook =
      update!(hook,
        auth_token: key,
        state: "verifying",
        setup_used_at: now,
        probe_attempts: 0,
        probe_next_at: now,
        probe_deadline_at: DateTime.add(now, @probe_window_hours, :hour),
        ping_status: nil,
        ping_at: nil,
        ping_error: nil
      )

    log!(grant, "key received for the webhook on #{project.slug} for #{hook.url_host}")
    %{hook | project: project}
  end

  defp check_key(key)
       when is_binary(key) and byte_size(key) in 1..@max_key_bytes//1 do
    if key =~ ~r/\A[\x21-\x7E]+\z/, do: :ok, else: {:error, :invalid_key}
  end

  defp check_key(_key), do: {:error, :invalid_key}

  @doc "The longest key the setup page takes, in bytes."
  @spec max_key_bytes() :: pos_integer()
  def max_key_bytes, do: @max_key_bytes

  defp by_token(token) do
    sha = sha256(token)

    Repo.one(
      from w in Webhook,
        where: w.setup_token_sha256 == ^sha and not is_nil(w.service_grant_id),
        preload: :project
    )
  end

  defp lock_hook!(id, token) do
    sha = sha256(token)

    Repo.one(
      from w in Webhook,
        where: w.id == ^id and w.setup_token_sha256 == ^sha,
        lock: "FOR UPDATE"
    ) || Repo.rollback(:invalid)
  end

  defp expired?(hook, now), do: DateTime.compare(hook.setup_expires_at, now) != :gt

  # Whether a setup link works now (`:live`), lost its grant's permission
  # on the project, archived or not (`:invalid`), or waits while its
  # project is archived or service access is off (`:paused`, or `:expired`
  # once the time of a link that took no key is up).
  defp setup_pause(hook) do
    cond do
      not Access.permits?(hook.service_grant_id, hook.project_id, "mcp:webhooks") -> :invalid
      Project.archived?(hook.project) -> paused_or_expired(hook)
      not ServiceAccounts.enabled?() -> paused_or_expired(hook)
      true -> :live
    end
  end

  defp paused_or_expired(%Webhook{setup_used_at: nil} = hook),
    do: if(expired?(hook, DateTime.utc_now()), do: :expired, else: :paused)

  defp paused_or_expired(_used), do: :paused

  # Whether service access is on and the subscription's grant still has
  # webhooks on its project.
  defp live?(%Webhook{} = hook), do: ServiceAccounts.enabled?() and grant_allows?(hook)

  defp grant_allows?(hook) do
    project = hook.project || Repo.get!(Project, hook.project_id)
    Access.authorize_project(%{grant_id: hook.service_grant_id}, project, "mcp:webhooks") == :ok
  end

  ## Verification

  @doc """
  Leases up to `limit` subscriptions whose ping is due to `token`, while
  service access is on. A ping on an archived project waits for the
  unarchive. First, each due ping that waits because service access is
  off or its project is archived, and has waited over a minute, moves its
  due time and its 24-hour deadline on together to `now`, so a pause does
  not use up its retries (at most its last minute counts) and nothing
  else, such as a late dispatcher, moves the deadline.
  Returns their ids.
  """
  @spec claim_probes(non_neg_integer(), Ecto.UUID.t(), DateTime.t()) :: [Ecto.UUID.t()]
  def claim_probes(limit, token, now) do
    enabled = ServiceAccounts.enabled?()
    hold_paused_probes(now, enabled)
    if enabled and limit > 0, do: lease_probes(limit, token, now), else: []
  end

  defp hold_paused_probes(now, enabled) do
    Repo.query!(
      """
      UPDATE project_webhooks w
      SET probe_deadline_at = w.probe_deadline_at + ($1 - w.probe_next_at), probe_next_at = $1
      FROM projects p
      WHERE p.id = w.project_id AND w.state = 'verifying'
        AND w.probe_next_at + interval '1 minute' < $1
        AND (w.lease_until IS NULL OR w.lease_until < $1)
        AND (p.archived_at IS NOT NULL OR NOT $2)
      """,
      [now, enabled],
      log: false
    )
  end

  defp lease_probes(limit, token, now) do
    %{rows: rows} =
      Repo.query!(
        """
        WITH picked AS MATERIALIZED (
          SELECT w.id FROM project_webhooks w
          JOIN projects p ON p.id = w.project_id
          WHERE w.state = 'verifying' AND w.probe_next_at <= $3
            AND (w.lease_until IS NULL OR w.lease_until < $3)
            AND p.archived_at IS NULL
          ORDER BY w.probe_next_at
          LIMIT $4
          FOR UPDATE OF w SKIP LOCKED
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
  Sends the verification ping of a subscription leased to `token` and
  applies its outcome, unless the subscription was registered again,
  deleted or lost its grant's permission while the ping was in flight.
  """
  @spec probe(Ecto.UUID.t(), Ecto.UUID.t()) :: :ok
  def probe(id, token) do
    hook =
      Repo.one(
        from w in Webhook,
          where: w.id == ^id and w.lease_token == ^token and w.state == "verifying",
          preload: :project
      )

    cond do
      hook == nil or paused?(hook) ->
        :ok

      not live?(hook) ->
        release_ids!([hook.id])

      not destination_allowed?(hook) ->
        stop!([hook.id], "its destination is no longer approved; register it again")

      true ->
        result =
          Sender.send(hook, @ping, [{"authorization", "Bearer " <> hook.auth_token}])

        apply_ping(hook, result, DateTime.utc_now())
    end

    Repo.update_all(
      from(w in Webhook, where: w.id == ^id and w.lease_token == ^token),
      set: [lease_token: nil, lease_until: nil]
    )

    :ok
  end

  # A ping waits while service access is off or its project is archived.
  defp paused?(hook), do: not ServiceAccounts.enabled?() or Project.archived?(hook.project)

  # Applies a ping's result only to the setup it was sent for.
  defp apply_ping(sent, result, now) do
    Repo.transaction(fn ->
      with %Grant{} <-
             Repo.one(
               from g in Grant,
                 where: g.id == ^sent.service_grant_id and g.status == :active,
                 lock: "FOR SHARE"
             ),
           true <- live?(sent),
           _lock = ProjectEvents.lock_feed(sent.project_id),
           %Webhook{} = hook <-
             Repo.one(
               from w in Webhook,
                 where:
                   w.id == ^sent.id and w.state == "verifying" and
                     w.setup_generation == ^sent.setup_generation and
                     w.setup_used_at == ^sent.setup_used_at,
                 lock: "FOR UPDATE"
             ) do
        outcome(%{hook | project: sent.project}, result, now)
      else
        _stale -> :ignored
      end
    end)

    :ok
  end

  defp outcome(hook, {:status, 200, _headers}, now) do
    update!(hook,
      state: "active",
      deliver_after_event_id: Webhooks.watermark(hook.project_id),
      probe_next_at: nil,
      ping_status: 200,
      ping_at: now,
      ping_error: nil
    )

    log_hook!(hook, "webhook on #{hook.project.slug} for #{hook.url_host} is active")
  end

  defp outcome(hook, {:status, status, _headers}, now) when status in [401, 403] do
    disable!(
      hook,
      now,
      status,
      "the receiver at #{hook.url_host} answered #{status} to the verification ping, so it " <>
        "refused the submitted key; register the webhook again for a new setup link and " <>
        "submit a key the receiver accepts"
    )
  end

  defp outcome(hook, {:status, 429, headers}, now) do
    next =
      Webhooks.retry_after(Map.get(headers, "retry-after", []), now) ||
        Webhooks.backoff(hook.probe_attempts + 1, now)

    retry!(hook, now, next, 429, "the receiver answered 429 to the verification ping; retrying")
  end

  defp outcome(hook, {:status, status, _headers}, now)
       when status == 408 or status in 500..599 do
    retry!(
      hook,
      now,
      Webhooks.backoff(hook.probe_attempts + 1, now),
      status,
      "the receiver answered #{status} to the verification ping; retrying"
    )
  end

  defp outcome(hook, {:status, status, _headers}, now) do
    disable!(
      hook,
      now,
      status,
      "the receiver at #{hook.url_host} answered #{status} to the verification ping, and only " <>
        "200 activates a webhook; fix the receiver, then register the webhook again"
    )
  end

  defp outcome(hook, {:error, message}, now),
    do: retry!(hook, now, Webhooks.backoff(hook.probe_attempts + 1, now), nil, message)

  defp outcome(hook, {:refused, reason}, now), do: disable!(hook, now, nil, reason)

  defp retry!(hook, now, next, status, error) do
    if DateTime.compare(next, hook.probe_deadline_at) == :lt do
      update!(hook,
        probe_attempts: hook.probe_attempts + 1,
        probe_next_at: next,
        ping_status: status,
        ping_at: now,
        ping_error: error
      )
    else
      disable!(
        hook,
        now,
        status,
        error <>
          "; the verification ping did not succeed within 24 hours, so register the webhook " <>
          "again for a new setup link"
      )
    end
  end

  defp disable!(hook, now, status, reason) do
    update!(hook,
      state: "disabled",
      disabled_reason: reason,
      disabled_at: now,
      probe_next_at: nil,
      ping_status: status,
      ping_at: now,
      ping_error: reason
    )

    log_hook!(hook, "webhook on #{hook.project.slug} for #{hook.url_host} was disabled")
  end

  defp update!(hook, changes),
    do: hook |> Ecto.Changeset.change(changes) |> Repo.update!(log: false)

  ## Delivery and the grant's lifetime

  @doc """
  Whether an active subscription may still be sent to, checked before
  each delivery attempt: nil when it may, `:skip` to drop this delivery
  while service access is off or its project is archived, `:gone` after deleting a subscription
  whose grant lost webhooks on the project, or the reason to disable it.
  """
  @spec delivery_refusal(Webhook.t()) :: nil | :skip | :gone | String.t()
  def delivery_refusal(%Webhook{} = hook) do
    project = Repo.get!(Project, hook.project_id)

    cond do
      not ServiceAccounts.enabled?() or Project.archived?(project) ->
        :skip

      Access.authorize_project(%{grant_id: hook.service_grant_id}, project, "mcp:webhooks") !=
          :ok ->
        release_ids!([hook.id])
        :gone

      not destination_allowed?(hook) ->
        stop!([hook.id], "its destination is no longer approved; register it again")
        :gone

      true ->
        nil
    end
  end

  @doc """
  Deletes the subscriptions of each `{grant_id, project_id}` whose entry
  ended, with their setup links, pings and queued deliveries, so the
  destination is free for fresh setup. Runs inside the removal's
  transaction.
  """
  @spec release!([{Ecto.UUID.t(), Ecto.UUID.t()}]) :: :ok
  def release!([]), do: :ok

  def release!(entries) do
    entries
    |> Enum.reduce(false, fn {grant_id, project_id}, query ->
      dynamic([w], ^query or (w.service_grant_id == ^grant_id and w.project_id == ^project_id))
    end)
    |> then(&Repo.delete_all(from w in Webhook, where: ^&1))

    :ok
  end

  @doc "Deletes every subscription of an ending grant. Runs inside its transaction."
  @spec release_grant!(Ecto.UUID.t()) :: :ok
  def release_grant!(grant_id) do
    Repo.delete_all(from w in Webhook, where: w.service_grant_id == ^grant_id)
    :ok
  end

  defp release_ids!(ids) do
    Repo.delete_all(from w in Webhook, where: w.id in ^ids)
    :ok
  end

  @doc """
  How many subscriptions of `grant_ids` on the project are not disabled:
  what a change that removes the project from those grants stops.
  """
  @spec count_live([Ecto.UUID.t()], Ecto.UUID.t()) :: non_neg_integer()
  def count_live([], _project_id), do: 0

  def count_live(grant_ids, project_id) do
    Repo.aggregate(
      from(w in Webhook,
        where:
          w.service_grant_id in ^grant_ids and w.project_id == ^project_id and
            w.state != "disabled"
      ),
      :count
    )
  end

  @doc "The subscriptions of `grant_ids`, grouped by `{grant_id, project_id}`."
  @spec by_entry([Ecto.UUID.t()]) :: %{{Ecto.UUID.t(), Ecto.UUID.t()} => [Webhook.t()]}
  def by_entry([]), do: %{}

  def by_entry(grant_ids) do
    Repo.all(
      from w in Webhook,
        where: w.service_grant_id in ^grant_ids,
        order_by: [desc: w.inserted_at, desc: w.id]
    )
    |> Enum.group_by(&{&1.service_grant_id, &1.project_id})
  end

  ## Helpers

  defp lock_grant!(grant_id, reason \\ :unknown_project) do
    Repo.one(
      from g in Grant,
        where: g.id == ^grant_id and g.status == :active,
        preload: :service_account,
        lock: fragment("FOR SHARE OF ?", g)
    ) || Repo.rollback(reason)
  end

  defp authorize!(access, project, hidden \\ :unknown_project) do
    case Access.authorize_project(access, project, "mcp:webhooks") do
      :ok -> :ok
      :hidden -> Repo.rollback(hidden)
      {:error, :scope} -> Repo.rollback({:service_scope, "mcp:webhooks", project.slug})
    end
  end

  defp log!(%Grant{service_account: %ServiceAccount{} = service} = grant, detail),
    do:
      ServiceAccounts.log!(
        service,
        "connection #{ServiceAccounts.short_id(grant)}",
        "webhook",
        detail
      )

  defp log_hook!(hook, detail) do
    grant =
      Repo.one!(from g in Grant, where: g.id == ^hook.service_grant_id, preload: :service_account)

    log!(grant, detail)
  end

  defp new_token, do: 32 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)

  defp sha256(value), do: :sha256 |> :crypto.hash(value) |> Base.encode16(case: :lower)

  defp host(url), do: URI.parse(url).host |> String.downcase()
end
