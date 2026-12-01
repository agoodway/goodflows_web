defmodule GoodFlows.WebhooksDeliveryTest do
  # Not async: a dispatcher and its delivery tasks use the shared sandbox
  # connection, and address resolution is stubbed globally.
  use GoodFlowsWeb.ConnCase, async: false
  use Mimic

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.MergeFixtures
  import GoodFlows.ReviewFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.Accounts
  alias GoodFlows.ChangeRequests
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Repo
  alias GoodFlows.Review
  alias GoodFlows.WebhookReceiver
  alias GoodFlows.Webhooks
  alias GoodFlows.Webhooks.{Address, Delivery, Dispatcher, Webhook}

  setup :set_mimic_global
  setup :api_setup

  setup do
    on_exit(fn ->
      Application.put_env(:good_flows, :webhooks_allow_loopback, true)
      Application.put_env(:good_flows, :webhook_backoff_base_ms, 100)
    end)
  end

  setup ctx do
    project = project_fixture(ctx.account)
    for _n <- 1..2, do: create_cr(ctx.sk_conn, project.slug)

    start_supervised!(
      {Dispatcher, Keyword.merge([interval_ms: 20, name: nil], ctx[:dispatcher] || [])}
    )

    %{project: project, receiver: WebhookReceiver.start!()}
  end

  defp path(ctx), do: "/api/v1/projects/#{ctx.project.slug}/webhooks"

  defp register!(ctx, body, status \\ 201) do
    ctx.sk_conn |> post_json(path(ctx), body) |> json_response(status) |> Map.fetch!("data")
  end

  defp record!(ctx, number, type \\ "task_completed") do
    {:ok, event} =
      Repo.transaction(fn ->
        ProjectEvents.record(
          ctx.project.id,
          number,
          type,
          %{"task_id" => Ecto.UUID.generate(), "item_id" => "x"},
          nil
        )
      end)

    event
  end

  defp next_request!(%{ref: ref}, timeout \\ 3_000) do
    assert_receive {:webhook_request, ^ref, request}, timeout
    request
  end

  defp event_id(request), do: Jason.decode!(request.body)["event"]["id"]

  defp webhook(id), do: Repo.get!(Webhook, id)

  defp eventually(fun, timeout \\ 3_000),
    do: eventually(fun, System.monotonic_time(:millisecond) + timeout, timeout)

  defp eventually(fun, deadline, timeout) do
    cond do
      result = fun.() ->
        result

      System.monotonic_time(:millisecond) > deadline ->
        flunk("condition not met in #{timeout} ms")

      true ->
        Process.sleep(20)
        eventually(fun, deadline, timeout)
    end
  end

  # Resolves `host` to `ips`, and every other host as usual.
  defp resolve!(host, ips) do
    stub(Address, :resolve, fn
      ^host -> ips
      other -> call_original(Address, :resolve, [other])
    end)
  end

  describe "matching events are delivered only once committed" do
    test "a dashboard answer reaches the change request's webhook as the sk_ feed shows it",
         ctx do
      slug = ctx.project.slug
      before = record!(ctx, 1)

      hook =
        register!(ctx, %{
          "url" => ctx.receiver.url,
          "change_request" => 1,
          "types" => ~w(answer_recorded task_created verdict_changed)
        })

      facts!(ctx.sk_conn, slug, 1, sha(1))
      claims!(ctx.sk_conn, slug, 1, sha(1), %{"cr" => 1, "door" => "one_way"})
      door = item!(packet(ctx.sk_conn, slug, 1), "one_way_door")
      membership = Repo.preload(ctx.sk_key, :account_user).account_user
      {:ok, cr} = ChangeRequests.get(ctx.project, 1)

      {:ok, _answer} =
        Review.answer(cr, Review.dashboard_actor(membership), door["id"], %{
          "head" => sha(1),
          "answer" => "request_change",
          "note" => "split it"
        })

      feed =
        events(ctx.sk_conn, slug, %{"after" => before.id})["data"]
        |> Enum.filter(&(&1["number"] == 1 and &1["type"] in hook["types"]))

      types = Enum.map(feed, & &1["type"])
      assert "answer_recorded" in types and "task_created" in types

      received =
        for _event <- feed do
          request = next_request!(ctx.receiver)
          assert request.method == "POST"
          assert request.headers["content-type"] == "application/json"
          assert request.headers["user-agent"] == "GoodFlows-Webhooks/1"
          body = Jason.decode!(request.body)
          assert request.headers["idempotency-key"] == Integer.to_string(body["event"]["id"])
          assert body["format"] == "goodflows-webhook/1"
          assert body["project"] == slug
          assert body["webhook_id"] == hook["id"]
          assert is_integer(body["event"]["id"])
          body["event"]
        end

      assert Enum.sort_by(received, & &1["id"]) == feed

      answer = Enum.find(received, &(&1["type"] == "answer_recorded"))
      assert answer["data"]["note"] == "split it"
      assert answer["actor"]["user_id"] == membership.user_id
      refute Enum.any?(received, &(&1["id"] == before.id))

      # An answer on another change request sends nothing.
      _ = record!(ctx, 2, "answer_recorded")
      refute_receive {:webhook_request, _ref, _request}, 300
    end

    test "an event of a rolled-back transaction is never delivered", ctx do
      _ = register!(ctx, %{"url" => ctx.receiver.url, "change_request" => 1})

      {:error, :boom} =
        Repo.transaction(fn ->
          _ = ProjectEvents.record(ctx.project.id, 1, "task_completed", %{}, nil)
          Repo.rollback(:boom)
        end)

      refute_receive {:webhook_request, _ref, _request}, 300
      assert Repo.aggregate(Delivery, :count) == 0

      event = record!(ctx, 1)
      assert event_id(next_request!(ctx.receiver)) == event.id
    end

    test "a webhook with types gets only those types; project-wide gets every change request",
         ctx do
      _ = register!(ctx, %{"url" => ctx.receiver.url, "types" => ["task_completed"]})
      _ = record!(ctx, 1, "answer_recorded")
      e2 = record!(ctx, 2, "task_completed")
      e3 = record!(ctx, nil, "task_completed")
      ids = for _n <- 1..2, do: event_id(next_request!(ctx.receiver))
      assert Enum.sort(ids) == [e2.id, e3.id]
      refute_receive {:webhook_request, _ref, _request}, 300
    end

    test "re-registering keeps a delivery waiting to retry", ctx do
      WebhookReceiver.script(ctx.receiver, [{503, []}])
      hook = register!(ctx, %{"url" => ctx.receiver.url, "change_request" => 1})
      Application.put_env(:good_flows, :webhook_backoff_base_ms, 1_000)

      try do
        event = record!(ctx, 1)
        assert event_id(next_request!(ctx.receiver)) == event.id

        assert register!(ctx, %{"url" => ctx.receiver.url, "change_request" => 1}, 200)["id"] ==
                 hook["id"]

        assert event_id(next_request!(ctx.receiver)) == event.id
        eventually(fn -> webhook(hook["id"]).last_delivery_status == 200 end)
      after
        Application.put_env(:good_flows, :webhook_backoff_base_ms, 100)
      end
    end

    test "a disabled webhook registered again is not sent a delivery left from before", ctx do
      hook = register!(ctx, %{"url" => ctx.receiver.url, "change_request" => 1})
      assert Webhooks.disable(hook["id"], "disabled by the test", DateTime.utc_now())
      old = record!(ctx, 1)

      # A fan-out that raced the disable left this delivery behind.
      now = DateTime.utc_now()

      Repo.insert!(%Delivery{
        webhook_id: hook["id"],
        event_id: old.id,
        next_attempt_at: now,
        expires_at: DateTime.add(now, 3_600),
        inserted_at: now
      })

      assert register!(ctx, %{"url" => ctx.receiver.url, "change_request" => 1}, 200)["state"] ==
               "active"

      new = record!(ctx, 1)
      assert event_id(next_request!(ctx.receiver)) == new.id
      refute_receive {:webhook_request, _ref, _request}, 300
    end
  end

  describe "only public https hosts receive deliveries" do
    test "a host resolving to a private address disables the webhook and sends nothing", ctx do
      resolve!("hooks.example.com", {:ok, [{10, 0, 0, 5}]})
      hook = register!(ctx, %{"url" => "https://hooks.example.com/x?cap=s3cret"})
      _ = record!(ctx, 1)

      webhook = eventually(fn -> (w = webhook(hook["id"])).state == "disabled" && w end)
      assert webhook.disabled_reason =~ "10.0.0.5"
      assert webhook.disabled_reason =~ "private"
      refute webhook.disabled_reason =~ "s3cret"
      assert Repo.aggregate(Delivery, :count) == 0
    end

    test "one IPv4-mapped private address among public ones disables the webhook", ctx do
      resolve!(
        "hooks.example.com",
        {:ok, [{93, 184, 216, 34}, {0, 0, 0, 0, 0, 0xFFFF, 0x0A00, 0x0005}]}
      )

      hook = register!(ctx, %{"url" => "https://hooks.example.com/x"})
      _ = record!(ctx, 1)
      webhook = eventually(fn -> (w = webhook(hook["id"])).state == "disabled" && w end)
      assert webhook.disabled_reason =~ "IPv4-mapped"
    end

    test "loopback is allowed only for http loopback URLs while the setting is on", ctx do
      resolve!("hooks.example.com", {:ok, [{127, 0, 0, 1}]})
      hook = register!(ctx, %{"url" => "https://hooks.example.com/x"})
      _ = record!(ctx, 1)
      webhook = eventually(fn -> (w = webhook(hook["id"])).state == "disabled" && w end)
      assert webhook.disabled_reason =~ "loopback"

      local = register!(ctx, %{"url" => ctx.receiver.url})
      Application.put_env(:good_flows, :webhooks_allow_loopback, false)

      try do
        _ = record!(ctx, 1)
        w = eventually(fn -> (w = webhook(local["id"])).state == "disabled" && w end)
        assert w.disabled_reason =~ "loopback"
        refute_receive {:webhook_request, _ref, _request}, 100
      after
        Application.put_env(:good_flows, :webhooks_allow_loopback, true)
      end
    end

    test "a host that does not resolve retries instead of disabling", ctx do
      resolve!("hooks.example.com", {:error, :nxdomain})
      hook = register!(ctx, %{"url" => "https://hooks.example.com/x"})
      event = record!(ctx, 1)

      webhook =
        eventually(fn -> (w = webhook(hook["id"])).last_delivery_event_id == event.id && w end)

      assert webhook.state == "active"
      assert webhook.last_delivery_status == nil
      assert webhook.last_delivery_error =~ "resolve"
      assert [%Delivery{attempts: attempts}] = Repo.all(Delivery)
      assert attempts >= 1
    end

    test "a redirect is not followed and is recorded as its status", ctx do
      target = WebhookReceiver.start!()
      WebhookReceiver.script(ctx.receiver, [{302, [{"location", target.url}]}])
      hook = register!(ctx, %{"url" => ctx.receiver.url})
      _ = record!(ctx, 1)
      _ = next_request!(ctx.receiver)
      eventually(fn -> webhook(hook["id"]).last_delivery_status == 302 end)
      refute_receive {:webhook_request, _ref, _request}, 300
      assert Repo.aggregate(Delivery, :count) == 0
    end
  end

  describe "delivery outcomes follow the response" do
    test "503 retries with growing gaps and last_delivery shows the waiting retry", ctx do
      WebhookReceiver.script(ctx.receiver, [{503, []}, {503, []}, {200, []}])
      hook = register!(ctx, %{"url" => ctx.receiver.url})
      event = record!(ctx, 1)

      first = next_request!(ctx.receiver)
      w = eventually(fn -> (w = webhook(hook["id"])).last_delivery_status == 503 && w end)
      assert w.last_delivery_event_id == event.id
      assert w.last_delivery_error =~ "503"
      second = next_request!(ctx.receiver)
      third = next_request!(ctx.receiver)
      assert Enum.map([first, second, third], &event_id/1) == List.duplicate(event.id, 3)
      assert third.at - second.at > second.at - first.at
      w = eventually(fn -> (w = webhook(hook["id"])).last_delivery_status == 200 && w end)
      assert w.last_delivery_error == nil
      assert Repo.aggregate(Delivery, :count) == 0
    end

    test "429 pauses the whole webhook until Retry-After, oldest event first", ctx do
      WebhookReceiver.script(ctx.receiver, [{429, [{"retry-after", "1"}]}, {429, []}])
      _ = register!(ctx, %{"url" => ctx.receiver.url})
      e1 = record!(ctx, 1)
      e2 = record!(ctx, 1)
      requests = for _n <- 1..4, do: next_request!(ctx.receiver, 4_000)
      assert Enum.map(requests, &event_id/1) == [e1.id, e1.id, e1.id, e2.id]
      [first, second | _rest] = requests
      assert second.at - first.at >= 1_000
    end

    for value <- [
          "-1",
          "",
          "1.5",
          "Mon, 30 Nov 2026 25:00:30 GMT",
          "9999999999999",
          "99999999999999999999",
          "Fri, 31 Dec 9999 23:59:59 GMT"
        ] do
      test "429 with an invalid Retry-After #{inspect(value)} retries after the next backoff step",
           ctx do
        WebhookReceiver.script(ctx.receiver, [{429, [{"retry-after", unquote(value)}]}])
        hook = register!(ctx, %{"url" => ctx.receiver.url})
        event = record!(ctx, 1)
        first = next_request!(ctx.receiver)
        w = eventually(fn -> (w = webhook(hook["id"])).last_delivery_status == 429 && w end)
        assert w.last_delivery_event_id == event.id
        second = next_request!(ctx.receiver, 2_000)
        assert event_id(second) == event.id
        assert second.at - first.at >= 100
      end
    end

    test "429 with Retry-After as an HTTP date waits until that time", ctx do
      at = DateTime.utc_now() |> DateTime.add(2) |> DateTime.truncate(:second)
      date = Calendar.strftime(at, "%a, %d %b %Y %H:%M:%S GMT")
      WebhookReceiver.script(ctx.receiver, [{429, [{"retry-after", date}]}])
      hook = register!(ctx, %{"url" => ctx.receiver.url})
      event = record!(ctx, 1)
      first = next_request!(ctx.receiver)
      w = eventually(fn -> (w = webhook(hook["id"])).last_delivery_status == 429 && w end)
      assert DateTime.compare(w.paused_until, at) == :eq
      second = next_request!(ctx.receiver, 4_000)
      assert event_id(second) == event.id
      assert second.at - first.at >= 1_000
    end

    test "retry_after/2 reads seconds and HTTP dates and returns nil for anything else" do
      now = ~U[2026-11-30 12:00:00Z]
      assert Webhooks.retry_after(["30"], now) == ~U[2026-11-30 12:00:30Z]
      assert Webhooks.retry_after(["0000030"], now) == ~U[2026-11-30 12:00:30Z]

      assert Webhooks.retry_after(["Mon, 30 Nov 2026 12:01:00 GMT"], now) ==
               ~U[2026-11-30 12:01:00Z]

      assert Webhooks.retry_after(["Monday, 30-Nov-26 12:01:00 GMT"], now) ==
               ~U[2026-11-30 12:01:00Z]

      assert Webhooks.retry_after(["Mon Nov 30 12:01:00 2026"], now) == ~U[2026-11-30 12:01:00Z]
      assert Webhooks.retry_after(["Mon, 30 Nov 2026 11:00:00 GMT"], now) == now
      assert Webhooks.retry_after(["86400"], now) == ~U[2026-12-01 12:00:00Z]

      assert Webhooks.retry_after(["Tue, 01 Dec 2026 12:00:00 GMT"], now) ==
               ~U[2026-12-01 12:00:00Z]

      for bad <- [
            "-1",
            "",
            "1.5",
            "soon",
            "Mon, 30 Nov 2026 25:00:30 GMT",
            "Mon, 31 Feb 2026 12:00:00 GMT",
            "Mon, 30 Foo 2026 12:00:00 GMT",
            "+30",
            "86401",
            "9999999999999",
            "999999999999999999999",
            "000000000000000000086401",
            "Tue, 01 Dec 2026 12:00:01 GMT",
            "Fri, 31 Dec 9999 23:59:59 GMT"
          ] do
        assert Webhooks.retry_after([bad], now) == nil, "expected nil for #{inspect(bad)}"
      end
    end

    test "an exception inside the request is recorded and retried with backoff", ctx do
      stub(Req, :post, fn _options -> raise ArgumentError, "boom" end)
      hook = register!(ctx, %{"url" => ctx.receiver.url})
      event = record!(ctx, 1)

      w =
        eventually(fn -> (w = webhook(hook["id"])).last_delivery_event_id == event.id && w end)

      assert w.state == "active"
      assert w.last_delivery_status == nil
      assert w.last_delivery_error =~ "retrying"
      eventually(fn -> match?([%Delivery{attempts: n}] when n >= 2, Repo.all(Delivery)) end)
    end

    @tag dispatcher: [max_concurrency: 1]
    test "after a connection error the webhook's lease is released for other webhooks", ctx do
      test = self()

      stub(Address, :resolve, fn
        "dead.example.com" ->
          send(test, :dead_attempt)
          {:error, :nxdomain}

        other ->
          call_original(Address, :resolve, [other])
      end)

      _ = register!(ctx, %{"url" => "https://dead.example.com/x"})
      live = register!(ctx, %{"url" => ctx.receiver.url})

      # The dead webhook is claimed first: it has never been attempted.
      Repo.update_all(from(w in Webhook, where: w.id == ^live["id"]),
        set: [last_delivery_at: DateTime.add(DateTime.utc_now(), -3_600)]
      )

      {:ok, _events} = Repo.transaction(fn -> for _n <- 1..5, do: record!(ctx, 1) end)
      assert_receive :dead_attempt, 3_000
      ref = ctx.receiver.ref

      # With one slot, the live webhook is served before the dead one's
      # next due event.
      next =
        receive do
          :dead_attempt -> :dead_attempt
          {:webhook_request, ^ref, _request} -> :live
        after
          3_000 -> :timeout
        end

      assert next == :live
    end

    test "408 retries", ctx do
      WebhookReceiver.script(ctx.receiver, [{408, []}])
      _ = register!(ctx, %{"url" => ctx.receiver.url})
      event = record!(ctx, 1)
      assert event_id(next_request!(ctx.receiver)) == event.id
      assert event_id(next_request!(ctx.receiver)) == event.id
    end

    test "400 fails the event once, without retrying", ctx do
      WebhookReceiver.script(ctx.receiver, [{400, []}])
      hook = register!(ctx, %{"url" => ctx.receiver.url})
      _ = record!(ctx, 1)
      _ = next_request!(ctx.receiver)
      w = eventually(fn -> (w = webhook(hook["id"])).last_delivery_status == 400 && w end)
      assert w.state == "active"
      refute w.last_delivery_error =~ "receiver body"
      refute_receive {:webhook_request, _ref, _request}, 400
      assert Repo.aggregate(Delivery, :count) == 0
    end

    test "a receiver that never answers delays no other webhook", ctx do
      slow = WebhookReceiver.start!()
      WebhookReceiver.script(slow, [:hang])
      _ = register!(ctx, %{"url" => slow.url})
      _ = register!(ctx, %{"url" => ctx.receiver.url})
      event = record!(ctx, 1)
      assert_receive {:webhook_request, ref, _request}, 2_000
      assert ref == slow.ref or ref == ctx.receiver.ref

      fast = if ref == ctx.receiver.ref, do: :done, else: next_request!(ctx.receiver, 2_000)
      assert fast == :done or event_id(fast) == event.id
    end

    @tag dispatcher: [interval_ms: 600_000]
    test "a claim leases at most the free capacity", ctx do
      for n <- 1..11, do: register!(ctx, %{"url" => "https://hooks.example.com/#{n}"})
      _ = record!(ctx, 1)
      _ = Webhooks.fan_out(DateTime.utc_now())
      assert length(Webhooks.claim(2, Ecto.UUID.generate(), DateTime.utc_now())) == 2
      assert length(Webhooks.claim(20, Ecto.UUID.generate(), DateTime.utc_now())) == 9
    end

    test "ten receivers that never answer delay no other webhook", ctx do
      for _n <- 1..10 do
        slow = WebhookReceiver.start!()
        WebhookReceiver.script(slow, [:hang])
        _ = register!(ctx, %{"url" => slow.url})
      end

      _ = register!(ctx, %{"url" => ctx.receiver.url})
      started = System.monotonic_time(:millisecond)
      _ = record!(ctx, 1)

      refs =
        for _n <- 1..11 do
          assert_receive {:webhook_request, ref, _request}, 2_000
          ref
        end

      assert System.monotonic_time(:millisecond) - started < 2_000
      assert ctx.receiver.ref in refs
      assert length(Enum.uniq(refs)) == 11
    end

    @tag :slow
    @tag timeout: 60_000
    test "a request that takes over 10 seconds times out and retries", ctx do
      WebhookReceiver.script(ctx.receiver, [:hang])
      hook = register!(ctx, %{"url" => ctx.receiver.url})
      event = record!(ctx, 1)
      first = next_request!(ctx.receiver)
      second = next_request!(ctx.receiver, 15_000)
      assert event_id(second) == event.id
      assert second.at - first.at >= 10_000
      w = eventually(fn -> (w = webhook(hook["id"])).last_delivery_status == 200 && w end)
      assert w.state == "active"
    end

    test "410 disables the webhook and drops its pending deliveries", ctx do
      WebhookReceiver.script(ctx.receiver, [{503, []}, {410, []}])
      Application.put_env(:good_flows, :webhook_backoff_base_ms, 2_000)

      try do
        hook = register!(ctx, %{"url" => ctx.receiver.url})
        e1 = record!(ctx, 1)
        assert event_id(next_request!(ctx.receiver)) == e1.id
        e2 = record!(ctx, 1)
        assert event_id(next_request!(ctx.receiver)) == e2.id
        w = eventually(fn -> (w = webhook(hook["id"])).state == "disabled" && w end)
        assert w.disabled_reason =~ "410"
        assert w.disabled_at
        assert Repo.aggregate(Delivery, :count) == 0
        _ = record!(ctx, 1)
        refute_receive {:webhook_request, _ref, _request}, 300
      after
        Application.put_env(:good_flows, :webhook_backoff_base_ms, 100)
      end
    end

    test "404 disables the webhook", ctx do
      WebhookReceiver.script(ctx.receiver, [{404, []}])
      hook = register!(ctx, %{"url" => ctx.receiver.url})
      _ = record!(ctx, 1)
      _ = next_request!(ctx.receiver)
      eventually(fn -> webhook(hook["id"]).state == "disabled" end)
    end

    test "revoking the registering key disables the webhook; registering again activates it",
         ctx do
      owner = Repo.preload(ctx.sk_key, :account_user).account_user
      {key, token} = GoodFlows.AccountsFixtures.api_key_fixture(owner, %{type: :private})

      hook =
        api_conn(token)
        |> post_json(path(ctx), %{"url" => ctx.receiver.url})
        |> json_response(201)
        |> Map.fetch!("data")

      {:ok, _key} = Accounts.revoke_api_key(key)
      w = webhook(hook["id"])
      assert w.state == "disabled"
      assert w.disabled_reason =~ "revoked"
      _ = record!(ctx, 1)
      refute_receive {:webhook_request, _ref, _request}, 300

      assert register!(ctx, %{"url" => ctx.receiver.url}, 200)["state"] == "active"
      event = record!(ctx, 1)
      assert event_id(next_request!(ctx.receiver)) == event.id
    end

    test "a registering key that expired disables the webhook before anything is sent", ctx do
      hook = register!(ctx, %{"url" => ctx.receiver.url})

      Repo.update_all(from(k in GoodFlows.Accounts.ApiKey, where: k.id == ^ctx.sk_key.id),
        set: [expires_at: DateTime.add(DateTime.utc_now(:second), -60)]
      )

      _ = record!(ctx, 1)
      w = eventually(fn -> (w = webhook(hook["id"])).state == "disabled" && w end)
      assert w.disabled_reason =~ "expired"
      refute_receive {:webhook_request, _ref, _request}, 100
    end

    test "an event past 24 hours is dropped instead of retried", ctx do
      WebhookReceiver.script(ctx.receiver, [{503, []}])
      hook = register!(ctx, %{"url" => ctx.receiver.url})
      event = record!(ctx, 1)
      _ = next_request!(ctx.receiver)
      eventually(fn -> webhook(hook["id"]).last_delivery_status == 503 end)

      Repo.update_all(from(d in Delivery, where: d.event_id == ^event.id),
        set: [expires_at: DateTime.add(DateTime.utc_now(), -1)]
      )

      eventually(fn -> Repo.aggregate(Delivery, :count) == 0 end)
      refute_receive {:webhook_request, _ref, _request}, 300
    end
  end

  describe "list and delete" do
    test "a deleted webhook receives nothing more, including queued retries", ctx do
      WebhookReceiver.script(ctx.receiver, [{503, []}])
      hook = register!(ctx, %{"url" => ctx.receiver.url, "change_request" => 1})
      _ = record!(ctx, 1)
      _ = next_request!(ctx.receiver)
      assert ctx.sk_conn |> delete("#{path(ctx)}/#{hook["id"]}") |> response(204)
      _ = record!(ctx, 1)
      refute_receive {:webhook_request, _ref, _request}, 500
      assert Repo.aggregate(Delivery, :count) == 0
    end
  end

  describe "deleting a project" do
    test "deletes its webhooks and pending deliveries and sends nothing more", ctx do
      other = project_fixture(ctx.account)
      WebhookReceiver.script(ctx.receiver, [{503, []}])

      hook =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{other.slug}/webhooks", %{"url" => ctx.receiver.url})
        |> json_response(201)
        |> Map.fetch!("data")

      _ = policy!(ctx.sk_conn, other.slug, %{})
      _ = next_request!(ctx.receiver)
      eventually(fn -> Repo.aggregate(Delivery, :count) == 1 end)

      assert ctx.sk_conn |> delete("/api/v1/projects/#{other.slug}") |> response(204)
      assert Repo.get(Webhook, hook["id"]) == nil
      assert Repo.aggregate(Delivery, :count) == 0
      refute_receive {:webhook_request, _ref, _request}, 500
    end
  end

  test "merged change requests still deliver until cleanup", ctx do
    _ = register!(ctx, %{"url" => ctx.receiver.url, "change_request" => 1})
    _ = ctx.sk_conn |> merged(ctx.project.slug, 1, sha(9)) |> json_response(200)
    assert event_id(next_request!(ctx.receiver)) > 0
  end
end
