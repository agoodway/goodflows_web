defmodule GoodFlows.MCPServiceWebhooksTest do
  # Webhooks a service grant registers over MCP (service-webhooks): owned by
  # the grant and project, sent only to approved destinations, activated
  # only by a successful ping after a key arrives through a private setup
  # link, and stopped when the grant's project entry ends.
  use GoodFlows.MCPCase, async: false

  import Ecto.Query
  import ExUnit.CaptureLog
  import GoodFlows.ChangeRequestFixtures, only: [create_cr: 3, cr_path: 3, post_json: 3]
  import GoodFlows.SpryFixtures, only: [project_fixture: 2]
  import Phoenix.LiveViewTest

  alias GoodFlows.Accounts
  alias GoodFlows.Oauth
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.ServiceAccounts
  alias GoodFlows.ServiceAccounts.Grant
  alias GoodFlows.ServiceWebhooks
  alias GoodFlows.WebhookReceiver
  alias GoodFlows.Webhooks.{Delivery, Dispatcher, Webhook}
  alias GoodFlowsWeb.ConnCase

  @all "mcp:read mcp:write mcp:decide mcp:webhooks"
  @cursor "https://api2.cursor.sh/automations/webhook/0b0e8f3c-7d4a-4c1e-9f1a-2a3b4c5d6e7f"

  setup :setup_mcp_account

  setup do
    on_exit(fn -> Application.put_env(:good_flows, :webhook_backoff_base_ms, 100) end)
  end

  # Acme's alpha and beta, Pilot the orchestrator of both, an approved
  # loopback receiver, and a dispatcher delivering from this test.
  setup %{user: owner, account: account} do
    alpha = project_fixture(account, %{slug: "alpha", name: "alpha"})
    beta = project_fixture(account, %{slug: "beta", name: "beta"})

    {:ok, pilot} =
      ServiceAccounts.create(owner, account, %{"name" => "Pilot", "purpose" => "Review changes"})

    assign!(owner, account, pilot, alpha, :orchestrator)
    assign!(owner, account, pilot, beta, :orchestrator)
    {_key, sk} = api_key_fixture(Accounts.get_account_user(owner, account), %{type: :private})
    api = ConnCase.api_conn(sk)
    create_cr(api, "alpha", %{})
    create_cr(api, "beta", %{})

    receiver = WebhookReceiver.start!()
    {:ok, _destination} = ServiceWebhooks.approve_destination(owner, account, receiver.url)
    start_supervised!({Dispatcher, interval_ms: 20, name: nil})

    %{alpha: alpha, beta: beta, pilot: pilot, api: api, receiver: receiver}
  end

  defp assign!(owner, account, service, project, role) do
    {:ok, review} = ServiceAccounts.review(account, service, project.id, role)

    {:ok, _review} =
      ServiceAccounts.apply_review(owner, account, service, project.id, role, review.stamp,
        confirm_replace: true
      )
  end

  defp grant!(ctx, projects),
    do: service_token_response(ctx.user, ctx.account, ctx.pilot, projects, scope: @all)

  defp mcp(ctx, response), do: %{account: ctx.account, token: response["access_token"]}

  defp register(token, project, url, extra \\ %{}),
    do:
      call_tool(
        token,
        "register_webhook",
        Map.merge(%{"project" => project, "url" => url}, extra)
      )

  defp register!(token, project, url, extra \\ %{}) do
    assert {:ok, result} = register(token, project, url, extra)
    result
  end

  defp list(token, project) do
    {:ok, %{"data" => hooks}} = call_tool(token, "list_webhooks", %{"project" => project})
    hooks
  end

  defp setup_path(%{"setup_url" => url}), do: URI.parse(url).path

  defp submit(result, key) do
    build_conn() |> post(setup_path(result), %{"setup" => %{"bearer_token" => key}})
  end

  defp refresh(ctx, response, scope) do
    build_conn()
    |> post("/oauth/token", %{
      "grant_type" => "refresh_token",
      "refresh_token" => response["refresh_token"],
      "client_id" => Oauth.client_id(),
      "scope" => scope,
      "resource" => Oauth.account_mcp_url(ctx.account.slug)
    })
  end

  defp record!(project, type, actor \\ nil) do
    {:ok, event} =
      Repo.transaction(fn ->
        ProjectEvents.record(project.id, 1, type, %{"question_id" => Ecto.UUID.generate()}, actor)
      end)

    event
  end

  defp next_request!(%{ref: ref}, timeout \\ 3_000) do
    assert_receive {:webhook_request, ^ref, request}, timeout
    request
  end

  defp no_request!(%{ref: ref}, timeout \\ 400),
    do: refute_receive({:webhook_request, ^ref, _request}, timeout)

  defp hook(id), do: Repo.get(Webhook, id)

  defp eventually(fun, timeout \\ 3_000) do
    deadline = System.monotonic_time(:millisecond) + timeout

    Stream.repeatedly(fn ->
      result = fun.()
      if !result and System.monotonic_time(:millisecond) < deadline, do: Process.sleep(20)
      result
    end)
    |> Enum.find(&(&1 || System.monotonic_time(:millisecond) >= deadline))
  end

  # Submits `key`, answers the ping with 200 and waits until the hook is active.
  defp activate!(result, receiver, key) do
    assert submit(result, key).status == 200
    ping = next_request!(receiver)
    assert ping.body == ~s({"type":"webhook_ping"})
    assert ping.headers["authorization"] == "Bearer " <> key
    id = result["data"]["id"]
    assert eventually(fn -> hook(id).state == "active" end)
    hook(id)
  end

  # A link that took a key, opened or submitted to during a pause.
  defp assert_used_link_paused!(result) do
    for page <- [
          build_conn() |> get(setup_path(result)) |> html_response(404),
          submit(result, "key-during-pause") |> html_response(404)
        ] do
      assert page =~ "paused"
      assert page =~ "state again"
      refute page =~ "expired"
      refute page =~ "nothing was changed"
      refute page =~ "Register the webhook again"
    end
  end

  describe "ownership and destinations (scenario 5)" do
    test "needs mcp:webhooks and an approved destination, and lists the scope", ctx do
      # No webhook permission anywhere on the grant: refused before the tool.
      plain = grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:decide"]})

      conn =
        mcp_post(mcp(ctx, plain), "tools/call", %{
          "name" => "register_webhook",
          "arguments" => %{"project" => "alpha", "url" => @cursor}
        })

      assert json_response(conn, 403)["error"] == "insufficient_scope"
      refute json_response(conn, 403)["error_description"] =~ "tick the box for mcp:webhooks"

      # Webhooks on beta only: alpha is refused as a tool error.
      token =
        mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read"], ctx.beta.id => ["mcp:webhooks"]}))

      assert {:error, "forbidden: " <> message} = register(token, "alpha", @cursor)
      assert message =~ "mcp:webhooks on project alpha"

      other = "http://127.0.0.1:#{ctx.receiver.port}/other"
      assert {:error, refused} = register(token, "beta", other)
      assert refused =~ "not an approved destination"
      refute refused =~ "/other"

      lookalike =
        "https://api2.cursor.sh.example.org/automations/webhook/0b0e8f3c-7d4a-4c1e-9f1a-2a3b4c5d6e7f"

      assert {:error, _} = register(token, "beta", lookalike)

      assert {:error, _} =
               register(token, "beta", "https://user@api2.cursor.sh/automations/webhook/x")

      assert {:error, _} = register(token, "beta", @cursor <> "#frag")
      assert {:error, "Unknown argument" <> _} = register(token, "beta", @cursor, %{"key" => "x"})
      assert {:error, _} = register(token, "beta", @cursor, %{"types" => ["nope"]})
      assert Repo.aggregate(Webhook, :count) == 0
      no_request!(ctx.receiver)

      # The built-in Grok pattern needs no approval.
      assert %{"data" => %{"state" => "awaiting_key", "url_host" => "api2.cursor.sh"}} =
               register!(token, "beta", @cursor)

      metadata =
        build_conn()
        |> get("/.well-known/oauth-protected-resource/accounts/#{ctx.account.slug}/mcp")
        |> json_response(200)

      assert "mcp:webhooks" in metadata["scopes_supported"]
      refute "mcp:webhooks" in Oauth.default_scopes()
    end

    test "a sibling grant and REST see and change nothing of another grant's hook", ctx do
      token = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))
      sibling = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))
      url = ctx.receiver.url

      result = register!(token, "alpha", url, %{"types" => ["question_asked"]})
      id = result["data"]["id"]
      assert result["data"]["types"] == ["question_asked"]
      assert result["setup_url"] =~ "/webhook-setup/"
      assert {:error, _} = register(token, "alpha", String.replace(url, "/hook/", "/hook2/"))

      assert list(sibling, "alpha") == []
      assert {:error, taken} = register(sibling, "alpha", url, %{"types" => []})
      refute taken =~ id

      assert {:error, _} =
               call_tool(sibling, "delete_webhook", %{"project" => "alpha", "id" => id})

      assert hook(id).types == ["question_asked"]

      assert ctx.api |> get("/api/v1/projects/alpha/webhooks") |> json_response(200) == %{
               "data" => []
             }

      assert ctx.api |> delete("/api/v1/projects/alpha/webhooks/#{id}") |> response(404)

      assert ctx.api
             |> post("/api/v1/projects/alpha/webhooks/#{id}/rotate_secret")
             |> response(404)

      assert [%{"id" => ^id, "state" => "awaiting_key"}] = list(token, "alpha")
    end

    test "a REST webhook registered after the grant's own makes its next registration taken",
         ctx do
      token = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))
      url = ctx.receiver.url
      result = register!(token, "alpha", url, %{"types" => ["question_asked"]})
      id = result["data"]["id"]

      # REST never sees the service subscription, so it registers the same url.
      assert ctx.api
             |> post_json("/api/v1/projects/alpha/webhooks", %{"url" => url})
             |> json_response(201)

      assert {:error, taken} = register(token, "alpha", url, %{"types" => []})
      assert taken =~ "already registered this url"
      refute taken =~ id
      assert hook(id).types == ["question_asked"]
      assert hook(id).setup_generation == 1
      assert Repo.aggregate(Webhook, :count) == 2
    end

    test "removing the approval stops the hook and its link; reapproval does not revive it",
         ctx do
      token = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))
      result = register!(token, "alpha", ctx.receiver.url)
      [destination] = ServiceWebhooks.list_destinations(ctx.account)
      assert destination.url_host == "127.0.0.1"

      :ok = ServiceWebhooks.remove_destination(ctx.user, ctx.account, destination.id)
      assert submit(result, "key-one").status in [404, 410]
      {:ok, _} = ServiceWebhooks.approve_destination(ctx.user, ctx.account, ctx.receiver.url)
      assert submit(result, "key-one").status in [404, 410]
      no_request!(ctx.receiver)
      assert hook(result["data"]["id"]).state == "disabled"

      assert {:ok, _} =
               call_tool(token, "delete_webhook", %{
                 "project" => "alpha",
                 "id" => result["data"]["id"]
               })

      assert list(token, "alpha") == []
    end

    test "a person cannot approve a destination unless owner or admin, and sees host only",
         ctx do
      member = user_fixture()
      account_user_fixture(ctx.account, member, :member)

      assert {:error, :forbidden} =
               ServiceWebhooks.approve_destination(member, ctx.account, "https://example.com/h")

      {:ok, view, _html} =
        build_conn()
        |> ConnCase.log_in_user(ctx.user)
        |> live("/dashboard/accounts/#{ctx.account.slug}/service-accounts")

      html = render(view)
      assert html =~ "127.0.0.1"
      refute html =~ ctx.receiver.secret

      view
      |> form("#webhook-destination-form", %{"destination" => %{"url" => "https://example.com/h"}})
      |> render_submit()

      assert Enum.any?(
               ServiceWebhooks.list_destinations(ctx.account),
               &(&1.url_host == "example.com")
             )

      refute render(view) =~ "/h\""
    end
  end

  describe "setup and verification (scenario 6)" do
    setup ctx do
      token = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))
      before = DateTime.utc_now()
      %{token: token, before: before, result: register!(token, "alpha", ctx.receiver.url)}
    end

    test "the setup link lasts 15 minutes", ctx do
      {:ok, returned, 0} = DateTime.from_iso8601(ctx.result["setup_expires_at"])
      stored = hook(ctx.result["data"]["id"]).setup_expires_at
      assert DateTime.compare(returned, stored) == :eq
      after_ = DateTime.utc_now()
      assert DateTime.diff(stored, ctx.before, :second) in 899..901
      assert DateTime.diff(stored, after_, :second) in 898..900
    end

    test "an invalid key is refused without using up the link", ctx do
      id = ctx.result["data"]["id"]
      too_long = String.duplicate("a", ServiceWebhooks.max_key_bytes() + 1)

      for key <- ["has space", too_long] do
        assert submit(ctx.result, key).status == 422
        assert %Webhook{state: "awaiting_key", setup_used_at: nil} = hook(id)
      end

      no_request!(ctx.receiver)
      activate!(ctx.result, ctx.receiver, "valid-key")
    end

    test "only 200 activates: a 204 or a redirect disables it without following", ctx do
      for status <- [204, 302] do
        result = register!(ctx.token, "alpha", ctx.receiver.url)
        target = String.replace(ctx.receiver.url, "/hook/", "/elsewhere/")
        WebhookReceiver.script(ctx.receiver, [{status, [{"location", target}]}])
        assert submit(result, "key-#{status}").status == 200
        assert next_request!(ctx.receiver).body == ~s({"type":"webhook_ping"})
        id = result["data"]["id"]
        assert eventually(fn -> hook(id).state == "disabled" end)
        assert hook(id).disabled_reason =~ "only 200"
        assert hook(id).ping_status == status
        no_request!(ctx.receiver)
      end
    end

    test "a ping that fails past its 24-hour deadline disables it", ctx do
      Application.put_env(:good_flows, :webhook_backoff_base_ms, 60_000)
      WebhookReceiver.script(ctx.receiver, [{503, []}, {503, []}])
      id = ctx.result["data"]["id"]
      assert submit(ctx.result, "key-deadline").status == 200
      next_request!(ctx.receiver)
      assert eventually(fn -> hook(id).probe_attempts == 1 end)
      assert hook(id).state == "verifying"

      now = DateTime.utc_now()

      Repo.update_all(from(w in Webhook, where: w.id == ^id),
        set: [probe_deadline_at: DateTime.add(now, -1, :second), probe_next_at: now]
      )

      next_request!(ctx.receiver)
      assert eventually(fn -> hook(id).state == "disabled" end)
      assert hook(id).disabled_reason =~ "within 24 hours"
      no_request!(ctx.receiver)
    end

    test "repeated 429s with Retry-After: 0 keep the ping's 24-hour deadline", ctx do
      id = ctx.result["data"]["id"]
      WebhookReceiver.script(ctx.receiver, List.duplicate({429, [{"retry-after", "0"}]}, 200))
      assert submit(ctx.result, "key-429").status == 200
      original = DateTime.add(hook(id).setup_used_at, 24, :hour)

      for _ping <- 1..5, do: next_request!(ctx.receiver)
      assert eventually(fn -> hook(id).probe_attempts >= 5 end)
      assert %Webhook{state: "verifying"} = retried = hook(id)
      assert DateTime.compare(retried.probe_deadline_at, original) == :eq

      # Bring the deadline close: the hook is disabled when it comes.
      deadline = DateTime.add(DateTime.utc_now(), 500, :millisecond)

      Repo.update_all(from(w in Webhook, where: w.id == ^id),
        set: [probe_deadline_at: deadline]
      )

      assert eventually(fn -> hook(id).state == "disabled" end)
      disabled = hook(id)
      assert DateTime.compare(disabled.probe_deadline_at, deadline) == :eq
      assert DateTime.compare(disabled.disabled_at, deadline) != :lt
      assert DateTime.diff(disabled.disabled_at, deadline, :millisecond) < 400
      assert disabled.disabled_reason =~ "within 24 hours"
    end

    test "one key wins, only pings arrive before success, and no early event", ctx do
      WebhookReceiver.script(ctx.receiver, [{503, []}, {200, []}])
      page = build_conn() |> get(setup_path(ctx.result))
      assert html_response(page, 200) =~ ~s(type="password")
      assert get_resp_header(page, "cache-control") == ["no-store"]
      assert get_resp_header(page, "referrer-policy") == ["no-referrer"]
      assert build_conn() |> get(setup_path(ctx.result)) |> html_response(200)

      statuses =
        ["key-one", "key-two"]
        |> Enum.map(fn key -> Task.async(fn -> submit(ctx.result, key).status end) end)
        |> Enum.map(&Task.await/1)
        |> Enum.sort()

      assert [200, _refused] = statuses
      assert Enum.count(statuses, &(&1 == 200)) == 1

      first = next_request!(ctx.receiver)
      assert first.body == ~s({"type":"webhook_ping"})
      "Bearer " <> key = first.headers["authorization"]
      assert key in ["key-one", "key-two"]

      # An event while the ping is being retried is never sent.
      record!(ctx.alpha, "question_asked")
      second = next_request!(ctx.receiver)
      assert second.body == ~s({"type":"webhook_ping"})
      assert second.headers["authorization"] == "Bearer " <> key
      id = ctx.result["data"]["id"]
      assert eventually(fn -> hook(id).state == "active" end)
      no_request!(ctx.receiver)
    end

    test "after activation only new events arrive, and nothing leaks", ctx do
      previous = Logger.level()
      Logger.configure(level: :debug)
      on_exit(fn -> Logger.configure(level: previous) end)

      log =
        capture_log(fn ->
          hook = activate!(ctx.result, ctx.receiver, "synthetic-key-6")
          event = record!(ctx.alpha, "question_asked")
          delivery = next_request!(ctx.receiver)
          assert Jason.decode!(delivery.body)["event"]["id"] == event.id
          assert delivery.headers["authorization"] == "Bearer synthetic-key-6"

          assert GoodFlows.StandardWebhooks.verify(
                   delivery.headers,
                   delivery.body,
                   hook.signing_secret
                 ) == :ok

          assert [%{"state" => "active", "ping" => %{"status" => 200}} = listed] =
                   list(ctx.token, "alpha")

          refute Jason.encode!(listed) =~ ctx.receiver.secret
          replay = submit(ctx.result, "synthetic-key-7")
          assert replay.status in [404, 409, 410]
          refute replay.resp_body =~ "synthetic-key"
        end)

      token = ctx.result["setup_url"] |> String.split("/") |> List.last()

      for secret <- ["synthetic-key-6", "synthetic-key-7", token, ctx.receiver.secret] do
        refute log =~ secret
      end

      activity = ServiceAccounts.activity(ctx.pilot) |> Enum.map_join(" ", & &1.detail)
      assert activity =~ "webhook"

      for secret <- ["synthetic-key-6", token, ctx.receiver.secret],
          do: refute(activity =~ secret)
    end
  end

  describe "rotation (scenario 7)" do
    setup ctx do
      token = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))
      first = register!(token, "alpha", ctx.receiver.url)
      activate!(first, ctx.receiver, "key-a")
      %{token: token, first: first}
    end

    # Runs `fun` with debug logs captured and checks that no key, setup
    # token or receiver path in `secrets` or the returned results appears.
    defp no_secrets_logged(ctx, secrets, fun) do
      previous = Logger.level()
      Logger.configure(level: :debug)
      on_exit(fn -> Logger.configure(level: previous) end)
      {results, log} = with_log(fun)

      tokens =
        for %{"setup_url" => url} <- List.wrap(results),
            do: url |> String.split("/") |> List.last()

      for secret <- secrets ++ tokens ++ [ctx.receiver.secret, URI.parse(ctx.receiver.url).path],
          do: refute(log =~ secret)
    end

    test "no update logs a key, a setup token or the receiver path", ctx do
      no_secrets_logged(ctx, ["key-x", "key-y", "key-w"], fn ->
        again = register!(ctx.token, "alpha", ctx.receiver.url)
        WebhookReceiver.script(ctx.receiver, [{401, []}])
        assert submit(again, "key-x").status == 200
        next_request!(ctx.receiver)
        id = ctx.first["data"]["id"]
        assert eventually(fn -> hook(id).state == "disabled" end)
        replacement = register!(ctx.token, "alpha", ctx.receiver.url)
        activate!(replacement, ctx.receiver, "key-y")
        assert submit(replacement, "key-w").status in [404, 409, 410]
        [again, replacement]
      end)
    end

    test "re-registering pauses it; stale and expired links are refused", ctx do
      earlier = register!(ctx.token, "alpha", ctx.receiver.url, %{"types" => ["task_completed"]})
      latest = register!(ctx.token, "alpha", ctx.receiver.url, %{"types" => ["question_asked"]})
      id = ctx.first["data"]["id"]
      assert earlier["data"]["id"] == id and latest["data"]["id"] == id
      assert Repo.aggregate(Webhook, :count) == 1
      assert hook(id).state == "awaiting_key"
      assert hook(id).types == ["question_asked"]

      assert submit(earlier, "key-b").status in [404, 410]

      Repo.update_all(from(w in Webhook, where: w.id == ^id),
        set: [setup_expires_at: DateTime.add(DateTime.utc_now(), -1, :second)]
      )

      assert submit(latest, "key-b").status == 410
      record!(ctx.alpha, "question_asked")
      no_request!(ctx.receiver)
      assert hook(id).state == "awaiting_key"
    end

    test "a late success cannot activate it, and a refused key shows as refused", ctx do
      fresh = register!(ctx.token, "alpha", ctx.receiver.url)
      WebhookReceiver.script(ctx.receiver, [{:delay, 1_000, 200}])
      assert submit(fresh, "key-b").status == 200
      assert next_request!(ctx.receiver).headers["authorization"] == "Bearer key-b"
      again = register!(ctx.token, "alpha", ctx.receiver.url)
      Process.sleep(1_300)
      id = ctx.first["data"]["id"]
      assert hook(id).state == "awaiting_key"

      WebhookReceiver.script(ctx.receiver, [{401, []}])
      assert submit(again, "key-c").status == 200
      assert next_request!(ctx.receiver).headers["authorization"] == "Bearer key-c"
      assert eventually(fn -> hook(id).state == "disabled" end)

      assert [%{"state" => "disabled", "ping" => %{"status" => 401}} = listed] =
               list(ctx.token, "alpha")

      assert listed["disabled_reason"] =~ "refused"
      assert build_conn() |> get(setup_path(again)) |> html_response(200) =~ "refused"
      record!(ctx.alpha, "question_asked")
      no_request!(ctx.receiver)
    end

    test "only the replacement key authorizes delivery", ctx do
      replacement = register!(ctx.token, "alpha", ctx.receiver.url)
      activate!(replacement, ctx.receiver, "key-z")
      record!(ctx.alpha, "question_asked")
      assert next_request!(ctx.receiver).headers["authorization"] == "Bearer key-z"
    end
  end

  describe "a connection's lifetime (scenarios 8 and 11)" do
    test "refresh keeps delivery and the bot's own events are skipped", ctx do
      response = grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:decide", "mcp:webhooks"]})
      token = mcp(ctx, response)

      result =
        register!(token, "alpha", ctx.receiver.url, %{
          "types" => ["question_answered", "question_asked"]
        })

      activate!(result, ctx.receiver, "key-8")
      refreshed = ctx |> refresh(response, @all) |> json_response(200)
      assert refreshed["scope"] =~ "mcp:webhooks"

      pilot_membership =
        Accounts.get_account_user(Repo.get!(Accounts.User, ctx.pilot.user_id), ctx.account)

      record!(ctx.alpha, "question_answered", Review.mcp_actor(pilot_membership))

      ctx.api
      |> post_json(cr_path("alpha", 1, "/questions"), %{
        "question" => "Keep v1?",
        "risk" => "ordinary"
      })
      |> json_response(201)

      delivery = next_request!(ctx.receiver)
      assert Jason.decode!(delivery.body)["event"]["type"] == "question_asked"
      assert delivery.headers["authorization"] == "Bearer key-8"
      assert delivery.headers["webhook-signature"] =~ "v1,"
      no_request!(ctx.receiver)
      assert list(mcp(ctx, refreshed), "alpha") |> length() == 1
    end

    test "revoking the grant stops retries and setup; a sibling still reads", ctx do
      response = grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]})
      sibling = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read"]}))
      token = mcp(ctx, response)
      active = register!(token, "alpha", ctx.receiver.url)
      activate!(active, ctx.receiver, "key-r")
      pending = register!(token, "alpha", @cursor)

      Application.put_env(:good_flows, :webhook_backoff_base_ms, 60_000)
      WebhookReceiver.script(ctx.receiver, [{503, []}])
      record!(ctx.alpha, "question_asked")
      next_request!(ctx.receiver)
      assert eventually(fn -> Repo.one(from d in Delivery, select: max(d.attempts)) == 1 end)

      grant = Repo.get!(Grant, hook(active["data"]["id"]).service_grant_id)
      :ok = ServiceAccounts.revoke_grant(ctx.user, ctx.account, grant.id)

      assert Repo.aggregate(Webhook, :count) == 0
      assert Repo.aggregate(Delivery, :count) == 0
      assert submit(pending, "key-p").status in [404, 410]
      assert json_response(mcp_post(token, "tools/list", %{}), 401)["error"] == "invalid_token"
      assert refresh(ctx, response, nil).status in [400, 401]
      assert {:ok, _} = call_tool(sibling, "list_change_requests", %{"project" => "alpha"})
      no_request!(ctx.receiver)
    end

    test "removing one project stops only its hooks; the last ends the grant", ctx do
      response =
        grant!(ctx, %{
          ctx.alpha.id => ["mcp:read", "mcp:decide", "mcp:webhooks"],
          ctx.beta.id => ["mcp:read", "mcp:webhooks"]
        })

      token = mcp(ctx, response)
      beta_url = String.replace(ctx.receiver.url, "/hook/", "/beta/")
      {:ok, _} = ServiceWebhooks.approve_destination(ctx.user, ctx.account, beta_url)
      alpha_hook = register!(token, "alpha", ctx.receiver.url)
      activate!(alpha_hook, ctx.receiver, "key-alpha")
      beta_hook = register!(token, "beta", beta_url)
      activate!(beta_hook, ctx.receiver, "key-beta")

      assert {:error, _} =
               call_tool(token, "delete_webhook", %{
                 "project" => "alpha",
                 "id" => beta_hook["data"]["id"]
               })

      assert hook(beta_hook["data"]["id"])

      Application.put_env(:good_flows, :webhook_backoff_base_ms, 60_000)
      WebhookReceiver.script(ctx.receiver, [{503, []}])
      record!(ctx.alpha, "question_asked")
      next_request!(ctx.receiver)
      pending = register!(token, "alpha", @cursor)
      Application.put_env(:good_flows, :webhook_backoff_base_ms, 100)

      [grant] = Repo.all(Grant)
      :ok = ServiceAccounts.remove_grant_project(ctx.user, ctx.account, grant.id, ctx.alpha.id)

      assert hook(alpha_hook["data"]["id"]) == nil
      assert submit(pending, "key-p").status in [404, 410]
      assert {:error, _} = call_tool(token, "list_webhooks", %{"project" => "alpha"})
      refreshed = ctx |> refresh(response, @all) |> json_response(200)
      assert refreshed["scope"] == "mcp:read mcp:webhooks"
      assert Repo.aggregate(GoodFlows.ServiceAccounts.Assignment, :count) == 2

      record!(ctx.alpha, "question_asked")
      event = record!(ctx.beta, "question_asked")
      delivery = next_request!(ctx.receiver)
      assert delivery.path =~ "/beta/"
      assert Jason.decode!(delivery.body)["event"]["id"] == event.id
      no_request!(ctx.receiver)

      :ok = ServiceAccounts.remove_grant_project(ctx.user, ctx.account, grant.id, ctx.beta.id)
      assert Repo.get!(Grant, grant.id).status == :ended
      assert hook(beta_hook["data"]["id"]) == nil
      record!(ctx.beta, "question_asked")
      no_request!(ctx.receiver)
    end

    test "the dashboard counts the hooks a role change stops", ctx do
      token = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))
      register!(token, "alpha", ctx.receiver.url)
      service = ServiceAccounts.get(ctx.account, ctx.pilot.id)
      {:ok, review} = ServiceAccounts.review(ctx.account, service, ctx.alpha.id, :reader)
      assert review.hooks_stopping == 1
    end
  end

  describe "rollout" do
    test "while service access is off nothing is sent and setup links do not work", ctx do
      token = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))
      active = register!(token, "alpha", ctx.receiver.url)
      activate!(active, ctx.receiver, "key-on")
      pending = register!(token, "alpha", @cursor)

      env = Application.fetch_env!(:good_flows, :service_accounts)
      on_exit(fn -> Application.put_env(:good_flows, :service_accounts, env) end)
      Application.put_env(:good_flows, :service_accounts, enabled: false)

      assert submit(pending, "key-off").status == 404
      record!(ctx.alpha, "question_asked")
      no_request!(ctx.receiver)
      assert hook(active["data"]["id"]).state == "active"
    end

    test "the setup page says a link is paused while service access is off", ctx do
      token = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))
      pending = register!(token, "alpha", @cursor)

      env = Application.fetch_env!(:good_flows, :service_accounts)
      on_exit(fn -> Application.put_env(:good_flows, :service_accounts, env) end)
      Application.put_env(:good_flows, :service_accounts, enabled: false)

      page = build_conn() |> get(setup_path(pending)) |> html_response(404)
      assert page =~ "paused"
      assert page =~ "works again"
      refute page =~ "Register the webhook again"
      submitted = submit(pending, "key-off") |> html_response(404)
      assert submitted =~ "paused"
      refute submitted =~ "Register the webhook again"
      assert %Webhook{state: "awaiting_key", setup_used_at: nil} = hook(pending["data"]["id"])

      Application.put_env(:good_flows, :service_accounts, env)
      assert build_conn() |> get(setup_path(pending)) |> html_response(200) =~ ~s(type="password")
    end

    test "a used setup link says paused while service access is off, at any age", ctx do
      token = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))
      used = register!(token, "alpha", ctx.receiver.url)
      activate!(used, ctx.receiver, "key-used-off")

      env = Application.fetch_env!(:good_flows, :service_accounts)
      on_exit(fn -> Application.put_env(:good_flows, :service_accounts, env) end)
      Application.put_env(:good_flows, :service_accounts, enabled: false)
      assert_used_link_paused!(used)

      id = used["data"]["id"]
      expired = DateTime.add(DateTime.utc_now(), -1, :hour)
      Repo.update_all(from(w in Webhook, where: w.id == ^id), set: [setup_expires_at: expired])
      assert_used_link_paused!(used)

      Application.put_env(:good_flows, :service_accounts, env)
      assert build_conn() |> get(setup_path(used)) |> html_response(200) =~ "Active."
    end

    test "a ping that waits while access is off keeps the rest of its 24 hours", ctx do
      Application.put_env(:good_flows, :webhook_backoff_base_ms, 60_000)
      token = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))
      verifying = register!(token, "alpha", ctx.receiver.url)
      id = verifying["data"]["id"]
      WebhookReceiver.script(ctx.receiver, [{503, []}, {503, []}])
      assert submit(verifying, "key-off-window").status == 200
      next_request!(ctx.receiver)
      assert eventually(fn -> hook(id).probe_attempts == 1 end)

      env = Application.fetch_env!(:good_flows, :service_accounts)
      on_exit(fn -> Application.put_env(:good_flows, :service_accounts, env) end)
      Application.put_env(:good_flows, :service_accounts, enabled: false)

      # The ping came due two hours ago with one hour of its window left,
      # and access stayed off past the deadline.
      now = DateTime.utc_now()

      Repo.update_all(from(w in Webhook, where: w.id == ^id),
        set: [
          probe_next_at: DateTime.add(now, -2, :hour),
          probe_deadline_at: DateTime.add(now, -1, :hour)
        ]
      )

      no_request!(ctx.receiver)
      Application.put_env(:good_flows, :service_accounts, env)
      next_request!(ctx.receiver)
      assert eventually(fn -> hook(id).probe_attempts == 2 end)
      assert %Webhook{state: "verifying"} = waited = hook(id)
      assert DateTime.diff(waited.probe_deadline_at, now, :minute) in 55..65
    end
  end

  describe "an archived project" do
    test "hides its hooks and sends nothing until it is unarchived", ctx do
      token = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))
      active = register!(token, "alpha", ctx.receiver.url)
      activate!(active, ctx.receiver, "key-archive")

      {:ok, archived} = GoodFlows.Projects.archive_project(ctx.account, ctx.alpha)
      record!(ctx.alpha, "question_asked")
      no_request!(ctx.receiver)
      assert {:error, _} = call_tool(token, "list_webhooks", %{"project" => "alpha"})
      assert {:error, _} = register(token, "alpha", @cursor)

      {:ok, _} = GoodFlows.Projects.unarchive_project(ctx.account, archived)
      event = record!(ctx.alpha, "question_asked")
      assert Jason.decode!(next_request!(ctx.receiver).body)["event"]["id"] == event.id
    end

    test "pauses its subscriptions: keys refused, pings wait, none deleted", ctx do
      Application.put_env(:good_flows, :webhook_backoff_base_ms, 60_000)
      token = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))
      pending = register!(token, "alpha", @cursor)
      verifying = register!(token, "alpha", ctx.receiver.url)
      id = verifying["data"]["id"]
      WebhookReceiver.script(ctx.receiver, [{503, []}])
      assert submit(verifying, "key-paused").status == 200
      next_request!(ctx.receiver)
      assert eventually(fn -> hook(id).probe_attempts == 1 end)

      {:ok, archived} = GoodFlows.Projects.archive_project(ctx.account, ctx.alpha)

      Repo.update_all(from(w in Webhook, where: w.id == ^id),
        set: [probe_next_at: DateTime.utc_now()]
      )

      assert submit(pending, "key-archived").status == 404
      no_request!(ctx.receiver, 600)
      assert %Webhook{state: "verifying", probe_attempts: 1} = hook(id)
      assert %Webhook{state: "awaiting_key", setup_used_at: nil} = hook(pending["data"]["id"])

      {:ok, _} = GoodFlows.Projects.unarchive_project(ctx.account, archived)
      assert next_request!(ctx.receiver).body == ~s({"type":"webhook_ping"})
      assert eventually(fn -> hook(id).state == "active" end)
      assert build_conn() |> get(setup_path(pending)) |> html_response(200) =~ ~s(type="password")
    end

    test "the setup page says a link is paused, not broken", ctx do
      token = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))
      pending = register!(token, "alpha", @cursor)
      {:ok, archived} = GoodFlows.Projects.archive_project(ctx.account, ctx.alpha)

      page = build_conn() |> get(setup_path(pending)) |> html_response(404)
      assert page =~ "paused"
      assert page =~ "archived"
      assert page =~ "works again"
      refute page =~ "Register the webhook again"
      submitted = submit(pending, "key-archived") |> html_response(404)
      assert submitted =~ "paused"
      refute submitted =~ "Register the webhook again"

      {:ok, _} = GoodFlows.Projects.unarchive_project(ctx.account, archived)
      assert build_conn() |> get(setup_path(pending)) |> html_response(200) =~ ~s(type="password")
    end

    test "a used setup link says paused while the project is archived, at any age", ctx do
      token = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))
      used = register!(token, "alpha", ctx.receiver.url)
      activate!(used, ctx.receiver, "key-used-archive")
      {:ok, archived} = GoodFlows.Projects.archive_project(ctx.account, ctx.alpha)
      assert_used_link_paused!(used)

      id = used["data"]["id"]
      expired = DateTime.add(DateTime.utc_now(), -1, :hour)
      Repo.update_all(from(w in Webhook, where: w.id == ^id), set: [setup_expires_at: expired])
      assert_used_link_paused!(used)

      {:ok, _} = GoodFlows.Projects.unarchive_project(ctx.account, archived)
      assert build_conn() |> get(setup_path(used)) |> html_response(200) =~ "Active."
    end

    test "a link whose connection lost webhooks there does not promise to work again", ctx do
      token = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))
      pending = register!(token, "alpha", @cursor)
      {:ok, _archived} = GoodFlows.Projects.archive_project(ctx.account, ctx.alpha)

      Repo.update_all(
        from(e in GoodFlows.ServiceAccounts.GrantProject, where: e.project_id == ^ctx.alpha.id),
        set: [scopes: ["mcp:read"]]
      )

      page = build_conn() |> get(setup_path(pending)) |> html_response(404)
      assert page =~ "does not work"
      refute page =~ "paused"
      refute page =~ "works again"
      submitted = submit(pending, "key-lost") |> html_response(404)
      assert submitted =~ "does not work"
      refute submitted =~ "paused"
    end

    test "a ping that waits through the archive keeps the rest of its 24 hours", ctx do
      Application.put_env(:good_flows, :webhook_backoff_base_ms, 60_000)
      token = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))
      verifying = register!(token, "alpha", ctx.receiver.url)
      id = verifying["data"]["id"]
      WebhookReceiver.script(ctx.receiver, [{503, []}, {503, []}])
      assert submit(verifying, "key-window").status == 200
      next_request!(ctx.receiver)
      assert eventually(fn -> hook(id).probe_attempts == 1 end)

      {:ok, archived} = GoodFlows.Projects.archive_project(ctx.account, ctx.alpha)

      # The ping came due two hours ago with one hour of its window left,
      # and the project stayed archived past the deadline.
      now = DateTime.utc_now()

      Repo.update_all(from(w in Webhook, where: w.id == ^id),
        set: [
          probe_next_at: DateTime.add(now, -2, :hour),
          probe_deadline_at: DateTime.add(now, -1, :hour)
        ]
      )

      no_request!(ctx.receiver)
      {:ok, _} = GoodFlows.Projects.unarchive_project(ctx.account, archived)
      next_request!(ctx.receiver)
      assert eventually(fn -> hook(id).probe_attempts == 2 end)
      assert %Webhook{state: "verifying"} = waited = hook(id)
      assert DateTime.diff(waited.probe_deadline_at, now, :minute) in 55..65
    end

    test "a ping leased before the archive is not sent and keeps the hook", ctx do
      Application.put_env(:good_flows, :webhook_backoff_base_ms, 60_000)
      token = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))
      verifying = register!(token, "alpha", ctx.receiver.url)
      id = verifying["data"]["id"]
      WebhookReceiver.script(ctx.receiver, [{503, []}, {401, []}])
      assert submit(verifying, "key-leased").status == 200
      next_request!(ctx.receiver)
      assert eventually(fn -> hook(id).probe_attempts == 1 and hook(id).lease_token == nil end)

      # Lease the next ping at its due time, ahead of the dispatcher.
      lease = Ecto.UUID.generate()
      due = hook(id).probe_next_at
      assert ServiceWebhooks.claim_probes(1, lease, due) == [id]
      {:ok, _archived} = GoodFlows.Projects.archive_project(ctx.account, ctx.alpha)

      assert ServiceWebhooks.probe(id, lease) == :ok
      no_request!(ctx.receiver)
      assert %Webhook{state: "verifying", probe_attempts: 1, lease_token: nil} = hook(id)
    end
  end

  describe "limits" do
    test "service hooks count apart from REST hooks, 100 a project", ctx do
      token = mcp(ctx, grant!(ctx, %{ctx.alpha.id => ["mcp:read", "mcp:webhooks"]}))

      for _n <- 1..100,
          do:
            register!(
              token,
              "alpha",
              "https://api2.cursor.sh/automations/webhook/#{Ecto.UUID.generate()}"
            )

      assert {:error, full} = register(token, "alpha", @cursor)
      assert full =~ "100"

      assert ctx.api
             |> post_json("/api/v1/projects/alpha/webhooks", %{
               "url" => "https://example.com/rest"
             })
             |> json_response(201)
    end
  end
end
