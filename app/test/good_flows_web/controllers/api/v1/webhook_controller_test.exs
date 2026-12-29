defmodule GoodFlowsWeb.Api.V1.WebhookControllerTest do
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.MergeFixtures
  import GoodFlows.SpryFixtures
  import OpenApiSpex.TestAssertions

  alias GoodFlows.Caches.Keys
  alias GoodFlows.Repo
  alias GoodFlows.Webhooks.Webhook
  alias GoodFlowsWeb.ApiSpec

  setup :api_setup

  setup ctx do
    project = project_fixture(ctx.account)
    for _n <- 1..2, do: create_cr(ctx.sk_conn, project.slug)
    %{project: project}
  end

  defp path(ctx), do: "/api/v1/projects/#{ctx.project.slug}/webhooks"

  defp register(conn, ctx, body), do: post_json(conn, path(ctx), body)

  defp hook_url(n \\ System.unique_integer([:positive])),
    do: "https://hooks.example.com/amp/#{n}?capability=cap-#{n}"

  defp count, do: Repo.aggregate(Webhook, :count)

  describe "register" do
    test "a new registration is 201, the same project, URL and change request is 200", ctx do
      url = hook_url()

      created =
        ctx.sk_conn
        |> register(ctx, %{"url" => url, "change_request" => 1, "types" => ["answer_recorded"]})
        |> json_response(201)

      assert_schema(created, "WebhookSecretResponse", ApiSpec.spec())
      data = created["data"]
      assert {:ok, _uuid} = Ecto.UUID.cast(data["id"])
      assert data["state"] == "active"
      assert data["change_request"] == 1
      assert data["types"] == ["answer_recorded"]
      assert data["disabled_reason"] == nil
      assert data["last_delivery"] == nil
      assert {:ok, _at, 0} = DateTime.from_iso8601(data["inserted_at"])

      again =
        ctx.sk_conn
        |> register(ctx, %{"url" => url, "change_request" => 1, "types" => []})
        |> json_response(200)

      assert again["data"]["id"] == data["id"]
      assert again["data"]["types"] == []
      assert count() == 1

      # Another change request, or no change request, is another webhook.
      other = ctx.sk_conn |> register(ctx, %{"url" => url}) |> json_response(201)
      assert other["data"]["change_request"] == nil
      assert other["data"]["types"] == []
      refute other["data"]["id"] == data["id"]
      assert ctx.sk_conn |> register(ctx, %{"url" => url}) |> json_response(200)
      assert count() == 2

      # URLs are compared byte for byte, with no normalization.
      assert ctx.sk_conn
             |> register(ctx, %{"url" => String.replace(url, "https://", "HTTPS://")})
             |> json_response(201)

      assert count() == 3
    end

    test "re-registering a disabled webhook makes it active and clears the reason", ctx do
      url = hook_url()

      %{"data" => %{"id" => id}} =
        ctx.sk_conn |> register(ctx, %{"url" => url}) |> json_response(201)

      Repo.update_all(Webhook,
        set: [state: "disabled", disabled_reason: "gone", disabled_at: DateTime.utc_now()]
      )

      body = ctx.sk_conn |> register(ctx, %{"url" => url}) |> json_response(200)
      assert %{"id" => ^id, "state" => "active", "disabled_reason" => nil} = body["data"]
    end

    test "pk_ and ck_ keys are 403; no key is 401; another account is 404", ctx do
      body = %{"url" => hook_url()}
      assert ctx.pk_conn |> register(ctx, body) |> json_response(403)

      owner = Repo.preload(ctx.sk_key, :account_user).account_user
      {:ok, {_key, ck}} = Keys.mint(owner, ctx.project, %{"access" => "read_write"})
      assert api_conn(ck) |> register(ctx, body) |> json_response(403)
      assert build_conn() |> register(ctx, body) |> json_response(401)
      assert ctx.other_conn |> register(ctx, body) |> json_response(404)

      assert ctx.sk_conn
             |> post_json("/api/v1/projects/nope/webhooks", body)
             |> json_response(404)

      assert count() == 0
    end

    test "unknown types, change requests and bad URLs are 422 on the field", ctx do
      for {body, field} <- [
            {%{"url" => hook_url(), "types" => ["nope"]}, "types"},
            {%{"url" => hook_url(), "types" => "answer_recorded"}, "types"},
            {%{"url" => hook_url(), "types" => [1]}, "types"},
            {%{"url" => hook_url(), "change_request" => 999}, "change_request"},
            {%{"url" => hook_url(), "change_request" => 0}, "change_request"},
            {%{"url" => hook_url(), "change_request" => "abc"}, "change_request"},
            {%{"url" => "https://10.0.0.5/hook"}, "url"},
            {%{"url" => "https://[::ffff:10.0.0.5]/hook"}, "url"},
            {%{"url" => "https://169.254.169.254/latest"}, "url"},
            {%{"url" => "https://[fd00::1]/hook"}, "url"},
            {%{"url" => "https://100.64.0.1/hook"}, "url"},
            {%{"url" => "https://224.0.0.1/hook"}, "url"},
            {%{"url" => "https://0.0.0.0/hook"}, "url"},
            {%{"url" => "https://127.0.0.1/hook"}, "url"},
            {%{"url" => "https://127.1/hook"}, "url"},
            {%{"url" => "https://2130706433/hook"}, "url"},
            {%{"url" => "https://0177.0.0.1/hook"}, "url"},
            {%{"url" => "https://0x7f.1/hook"}, "url"},
            {%{"url" => "https://10.1/hook"}, "url"},
            {%{"url" => "https://127.0.0.1./hook"}, "url"},
            {%{"url" => "https://10.0.0.5./hook"}, "url"},
            {%{"url" => "http://hooks.example.com/hook"}, "url"},
            {%{"url" => "ftp://hooks.example.com/hook"}, "url"},
            {%{"url" => "not a url"}, "url"},
            {%{"url" => "https:///path"}, "url"},
            {%{"url" => "https://user:pass@hooks.example.com/hook"}, "url"},
            {%{"url" => "https://user@hooks.example.com/hook"}, "url"},
            {%{"url" => "https://@hooks.example.com/hook"}, "url"},
            {%{"url" => "https://hooks.example.com/" <> String.duplicate("a", 2030)}, "url"},
            {%{"url" => 5}, "url"},
            {%{}, "url"}
          ] do
        errors = ctx.sk_conn |> register(ctx, body) |> json_response(422) |> Map.fetch!("errors")
        assert Map.keys(errors) == [field], "#{inspect(body)}: #{inspect(errors)}"
      end

      assert count() == 0

      unknown =
        ctx.sk_conn
        |> register(ctx, %{"url" => hook_url(), "change_request" => 999})
        |> json_response(422)

      assert ["names no change request of this project; send the number of one of its " <> _] =
               unknown["errors"]["change_request"]

      # A numeric form of a public address registers.
      assert ctx.sk_conn
             |> register(ctx, %{"url" => "https://134744072/hook"})
             |> json_response(201)
    end

    test "the body follows the strict-JSON rules", ctx do
      url = hook_url()

      for {body, content_type, status} <- [
            {~s({"url":"#{url}","pad":"#{String.duplicate("a", 65_536)}"}), "application/json",
             413},
            {~s({"url":"#{url}"}), "text/plain", 415},
            {{~s({"url":"#{url}"}), "gzip"}, "application/json", 415},
            {~s({"url":"#{url}"), "application/json", 400},
            {~s({"url":"#{url}","url":"#{url}"}), "application/json", 422},
            {~s({"url":"#{url}","types":["\\u0000"]}), "application/json", 422},
            {~s({"url":"#{url}","change_request":9007199254740992}), "application/json", 422},
            {~s({"url":"#{url}","x":[[[[[[[[1]]]]]]]]}), "application/json", 422}
          ] do
        {body, encoding} = if is_tuple(body), do: body, else: {body, "identity"}

        conn =
          ctx.sk_conn
          |> put_req_header("content-type", content_type)
          |> put_req_header("content-encoding", encoding)
          |> post(path(ctx), body)

        assert conn.status == status, "#{content_type} #{status}: got #{conn.status}"

        if status == 422,
          do: assert(Map.keys(json_response(conn, 422)["errors"]) == ["body"])
      end

      assert count() == 0

      # Just under the 64 KiB limit is read, not refused: the pad key then fails as unknown.
      pad = String.duplicate("a", 65_536 - 100 - byte_size(url))
      body = ~s({"url":"#{url}","pad":"#{pad}"})
      assert byte_size(body) < 65_536

      conn =
        ctx.sk_conn |> put_req_header("content-type", "application/json") |> post(path(ctx), body)

      refute conn.status == 413
    end

    test "a URL of exactly 2048 bytes is accepted", ctx do
      prefix = "https://hooks.example.com/"
      url = prefix <> String.duplicate("a", 2048 - byte_size(prefix))
      assert ctx.sk_conn |> register(ctx, %{"url" => url}) |> json_response(201)
    end

    test "a change request in any state may be named", ctx do
      _ = ctx.sk_conn |> post(cr_path(ctx.project.slug, 2, "/close")) |> json_response(200)

      assert ctx.sk_conn
             |> register(ctx, %{"url" => hook_url(), "change_request" => 2})
             |> json_response(201)
    end
  end

  describe "signing secret and auth_token" do
    defp stored(id), do: Repo.get!(Webhook, id)

    test "the signing secret is in the 201 response only, never on re-registration or list",
         ctx do
      url = hook_url()

      created =
        ctx.sk_conn |> register(ctx, %{"url" => url, "change_request" => 1}) |> json_response(201)

      assert_schema(created, "WebhookSecretResponse", ApiSpec.spec())
      %{"id" => id, "signing_secret" => "whsec_" <> encoded} = created["data"]
      assert {:ok, key} = Base.decode64(encoded)
      assert byte_size(key) == 32
      assert stored(id).signing_secret == "whsec_" <> encoded

      again =
        ctx.sk_conn |> register(ctx, %{"url" => url, "change_request" => 1}) |> json_response(200)

      refute Map.has_key?(again["data"], "signing_secret")

      Repo.update_all(Webhook,
        set: [state: "disabled", disabled_reason: "gone", disabled_at: DateTime.utc_now()]
      )

      revived =
        ctx.sk_conn |> register(ctx, %{"url" => url, "change_request" => 1}) |> json_response(200)

      refute Map.has_key?(revived["data"], "signing_secret")

      for conn <- [ctx.sk_conn, ctx.pk_conn] do
        listed = conn |> get(path(ctx)) |> json_response(200)
        refute Enum.any?(listed["data"], &Map.has_key?(&1, "signing_secret"))
        refute Jason.encode!(listed) =~ encoded
      end

      # Two webhooks get two different secrets.
      %{"data" => %{"signing_secret" => other}} =
        ctx.sk_conn |> register(ctx, %{"url" => hook_url()}) |> json_response(201)

      refute other == "whsec_" <> encoded
    end

    test "re-registration replaces or clears the auth_token and keeps the secret", ctx do
      url = hook_url()

      %{"data" => %{"id" => id, "signing_secret" => secret, "has_auth_token" => true}} =
        ctx.sk_conn
        |> register(ctx, %{"url" => url, "auth_token" => "tok-A"})
        |> json_response(201)

      assert stored(id).auth_token == "tok-A"

      body =
        ctx.sk_conn
        |> register(ctx, %{"url" => url, "auth_token" => "tok-B"})
        |> json_response(200)

      assert_schema(body, "WebhookResponse", ApiSpec.spec())
      assert body["data"]["has_auth_token"] == true
      assert %Webhook{auth_token: "tok-B", signing_secret: ^secret} = stored(id)

      body = ctx.sk_conn |> register(ctx, %{"url" => url}) |> json_response(200)
      assert body["data"]["has_auth_token"] == false
      assert %Webhook{auth_token: nil, signing_secret: ^secret} = stored(id)

      _ =
        ctx.sk_conn
        |> register(ctx, %{"url" => url, "auth_token" => "tok-C"})
        |> json_response(200)

      body =
        ctx.sk_conn |> register(ctx, %{"url" => url, "auth_token" => nil}) |> json_response(200)

      assert body["data"]["has_auth_token"] == false
      assert %Webhook{auth_token: nil, signing_secret: ^secret} = stored(id)
    end

    test "an invalid auth_token is 422 on auth_token without echoing it", ctx do
      for token <- [
            "",
            "tok with-space",
            String.duplicate("a", 4097),
            "tök-#{System.unique_integer([:positive])}",
            "tab\there",
            "del\x7Fhere",
            "soh\x01here",
            "esc\x1Bhere",
            12_345_678,
            ["tok-list"],
            %{"tok" => "map"}
          ] do
        conn = ctx.sk_conn |> register(ctx, %{"url" => hook_url(), "auth_token" => token})
        body = json_response(conn, 422)
        assert Map.keys(body["errors"]) == ["auth_token"], inspect(token)

        if is_binary(token) and token != "",
          do: refute(conn.resp_body =~ token, "echoed #{inspect(token)}")

        refute conn.resp_body =~ "12345678"
        refute conn.resp_body =~ "tok-list"
      end

      assert count() == 0

      token = String.duplicate("!~", 2048)

      %{"data" => %{"id" => id, "has_auth_token" => true}} =
        ctx.sk_conn
        |> register(ctx, %{"url" => hook_url(), "auth_token" => token})
        |> json_response(201)

      assert stored(id).auth_token == token
    end

    test "the token and secrets are stored encrypted and redacted from inspect", ctx do
      token = "tok-#{System.unique_integer([:positive])}"

      %{"data" => %{"id" => id, "signing_secret" => secret}} =
        ctx.sk_conn
        |> register(ctx, %{"url" => hook_url(), "auth_token" => token})
        |> json_response(201)

      %{"data" => %{"signing_secret" => rotated}} =
        ctx.sk_conn |> post("#{path(ctx)}/#{id}/rotate_secret") |> json_response(200)

      %{rows: [[stored_token, current, previous]]} =
        Repo.query!(
          "SELECT auth_token, signing_secret, previous_signing_secret FROM project_webhooks"
        )

      for {raw, plain} <- [{stored_token, token}, {current, rotated}, {previous, secret}] do
        assert is_binary(raw)
        refute raw =~ plain
        refute raw =~ "whsec_"
      end

      webhook = stored(id)
      assert webhook.previous_signing_secret == secret
      inspected = inspect(webhook)
      for plain <- [token, secret, rotated], do: refute(inspected =~ plain)
    end
  end

  describe "rotate_secret" do
    defp rotate(conn, ctx, id), do: post(conn, "#{path(ctx)}/#{id}/rotate_secret")

    test "returns a new secret once and keeps state, deliveries and the registering key", ctx do
      %{"data" => %{"id" => id, "signing_secret" => s1}} =
        ctx.sk_conn
        |> register(ctx, %{"url" => hook_url(), "change_request" => 1})
        |> json_response(201)

      {:ok, event} =
        Repo.transaction(fn ->
          GoodFlows.ProjectEvents.record(ctx.project.id, 1, "task_completed", %{}, nil)
        end)

      now = DateTime.utc_now()

      Repo.insert!(%GoodFlows.Webhooks.Delivery{
        webhook_id: id,
        event_id: event.id,
        attempts: 2,
        next_attempt_at: DateTime.add(now, 600),
        expires_at: DateTime.add(now, 3_600),
        inserted_at: now
      })

      before = stored(id)

      # A body is ignored, whatever it holds.
      body =
        ctx.member_sk_conn
        |> post_json("#{path(ctx)}/#{id}/rotate_secret", %{"signing_secret" => "whsec_mine"})
        |> json_response(200)

      assert_schema(body, "WebhookSecretResponse", ApiSpec.spec())

      assert %{"id" => ^id, "state" => "active", "signing_secret" => "whsec_" <> encoded = s2} =
               body["data"]

      refute s2 == s1
      assert {:ok, <<_key::binary-size(32)>>} = Base.decode64(encoded)

      after_rotation = stored(id)
      assert after_rotation.signing_secret == s2
      assert after_rotation.previous_signing_secret == s1
      assert after_rotation.signing_secret_rotated_at
      assert after_rotation.api_key_id == before.api_key_id
      assert after_rotation.state == before.state
      assert after_rotation.deliver_after_event_id == before.deliver_after_event_id

      assert [%{attempts: 2, event_id: event_id}] = Repo.all(GoodFlows.Webhooks.Delivery)
      assert event_id == event.id

      listed = ctx.sk_conn |> get(path(ctx)) |> json_response(200)
      assert [%{"id" => ^id, "state" => "active"} = listed_hook] = listed["data"]
      refute Map.has_key?(listed_hook, "signing_secret")
    end

    test "a second rotation keeps only the secret it replaced as previous", ctx do
      %{"data" => %{"id" => id}} =
        ctx.sk_conn |> register(ctx, %{"url" => hook_url()}) |> json_response(201)

      %{"data" => %{"signing_secret" => s2}} =
        ctx.sk_conn |> rotate(ctx, id) |> json_response(200)

      %{"data" => %{"signing_secret" => s3}} =
        ctx.sk_conn |> rotate(ctx, id) |> json_response(200)

      assert %Webhook{signing_secret: ^s3, previous_signing_secret: ^s2} = stored(id)
    end

    test "only sk_ keys rotate, only their project's webhooks, active or disabled", ctx do
      %{"data" => %{"id" => id, "signing_secret" => s1}} =
        ctx.sk_conn |> register(ctx, %{"url" => hook_url()}) |> json_response(201)

      owner = Repo.preload(ctx.sk_key, :account_user).account_user
      {:ok, {_key, ck}} = Keys.mint(owner, ctx.project, %{"access" => "read_write"})
      assert ctx.pk_conn |> rotate(ctx, id) |> json_response(403)
      assert api_conn(ck) |> rotate(ctx, id) |> json_response(403)
      assert build_conn() |> rotate(ctx, id) |> json_response(401)
      assert ctx.other_conn |> rotate(ctx, id) |> json_response(404)
      assert %Webhook{signing_secret: ^s1, previous_signing_secret: nil} = stored(id)

      other = project_fixture(ctx.account)

      %{"data" => %{"id" => other_id, "signing_secret" => other_secret}} =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{other.slug}/webhooks", %{"url" => hook_url()})
        |> json_response(201)

      unknown = Ecto.UUID.generate()

      for {segment, shown} <- [
            {unknown, unknown},
            {other_id, other_id},
            {"not-a-uuid", "not-a-uuid"},
            {"%FF", inspect(<<0xFF>>)}
          ] do
        detail =
          "No webhook #{shown} in project #{ctx.project.slug}; list the project's " <>
            "webhooks with GET /api/v1/projects/#{ctx.project.slug}/webhooks to find its id"

        assert ctx.sk_conn |> rotate(ctx, segment) |> json_response(404) ==
                 %{"errors" => %{"detail" => detail}}

        refute detail =~ other.slug
      end

      assert %Webhook{signing_secret: ^other_secret, previous_signing_secret: nil} =
               stored(other_id)

      Repo.update_all(Webhook,
        set: [state: "disabled", disabled_reason: "gone", disabled_at: DateTime.utc_now()]
      )

      body = ctx.sk_conn |> rotate(ctx, id) |> json_response(200)

      assert %{"state" => "disabled", "disabled_reason" => "gone", "signing_secret" => s2} =
               body["data"]

      refute s2 == s1
      assert stored(id).state == "disabled"
    end
  end

  describe "limit" do
    test "the 101st webhook is 422 on detail; re-registering works",
         ctx do
      key = ctx.sk_key

      for n <- 1..100 do
        {:ok, :created, _webhook} =
          GoodFlows.Webhooks.register(ctx.project, key, %{"url" => hook_url(n)})
      end

      errors =
        ctx.sk_conn
        |> register(ctx, %{"url" => hook_url(101)})
        |> json_response(422)
        |> Map.get("errors")

      assert Map.keys(errors) == ["detail"]
      assert count() == 100

      assert ctx.sk_conn |> register(ctx, %{"url" => hook_url(7)}) |> json_response(200)
      assert count() == 100
    end

    test "a full project of open change request webhooks still refuses", ctx do
      fill(ctx, 50, 1)
      fill(ctx, 50, nil)
      before = ids()

      errors =
        ctx.sk_conn
        |> register(ctx, %{"url" => hook_url(), "change_request" => 2})
        |> json_response(422)
        |> Map.get("errors")

      assert Map.keys(errors) == ["detail"]
      assert ids() == before
    end

    test "a disabled webhook is pruned before a finished one", ctx do
      [a, b | _rest] = fill(ctx, 100, 1)
      _ = ctx.sk_conn |> merged(ctx.project.slug, 1, sha(9)) |> json_response(200)
      now = DateTime.utc_now()
      assert GoodFlows.Webhooks.disable(b.id, "the receiver answered 410", now)
      assert GoodFlows.Webhooks.disable(a.id, "the receiver answered 410", DateTime.add(now, 60))
      before = ids()

      assert ctx.sk_conn
             |> register(ctx, %{"url" => hook_url(), "change_request" => 2})
             |> json_response(201)

      after_ids = ids()
      assert count() == 100
      assert MapSet.difference(before, after_ids) == MapSet.new([b.id])
      assert MapSet.member?(after_ids, a.id)
    end

    test "the earliest finished change request's webhook is pruned with its deliveries", ctx do
      create_cr(ctx.sk_conn, ctx.project.slug)
      [for_2] = fill(ctx, 1, 2)
      [for_1] = fill(ctx, 1, 1)
      project_wide = fill(ctx, 98, nil)
      slug = ctx.project.slug
      _ = ctx.sk_conn |> post(cr_path(slug, 1, "/close")) |> json_response(200)
      _ = ctx.sk_conn |> merged(slug, 2, sha(9)) |> json_response(200)
      assert Repo.aggregate(from(w in Webhook, where: w.state == "disabled"), :count) == 0

      assert ctx.sk_conn
             |> register(ctx, %{"url" => hook_url(), "change_request" => 3})
             |> json_response(201)

      assert count() == 100
      refute MapSet.member?(ids(), for_1.id)
      assert MapSet.subset?(MapSet.new([for_2.id | Enum.map(project_wide, & &1.id)]), ids())

      event_id =
        Repo.one!(
          from e in GoodFlows.ProjectEvents.Event,
            where: e.project_id == ^ctx.project.id,
            select: max(e.id)
        )

      now = DateTime.utc_now()

      Repo.insert!(%GoodFlows.Webhooks.Delivery{
        webhook_id: for_2.id,
        event_id: event_id,
        attempts: 1,
        next_attempt_at: now,
        expires_at: DateTime.add(now, 1, :day),
        inserted_at: now
      })

      assert ctx.sk_conn |> register(ctx, %{"url" => hook_url()}) |> json_response(201)
      assert count() == 100
      refute MapSet.member?(ids(), for_2.id)
      assert Repo.aggregate(GoodFlows.Webhooks.Delivery, :count) == 0
    end

    test "reopened change requests and re-registrations prune nothing", ctx do
      [for_1] = fill(ctx, 1, 1)
      [kept | _rest] = fill(ctx, 99, nil)
      slug = ctx.project.slug
      _ = ctx.sk_conn |> post(cr_path(slug, 1, "/close")) |> json_response(200)
      _ = ctx.sk_conn |> post(cr_path(slug, 1, "/reopen")) |> json_response(200)
      before = ids()

      assert %{"errors" => %{"detail" => _}} =
               ctx.sk_conn |> register(ctx, %{"url" => hook_url()}) |> json_response(422)

      assert ids() == before

      _ = ctx.sk_conn |> post(cr_path(slug, 1, "/close")) |> json_response(200)

      assert ctx.sk_conn
             |> register(ctx, %{"url" => kept.url, "types" => ["cr_state_changed"]})
             |> json_response(200)

      assert ids() == before
      assert MapSet.member?(ids(), for_1.id)
    end

    test "ties go to the webhook registered first, then the lowest id", ctx do
      hooks = fill(ctx, 100, nil)
      now = DateTime.utc_now()
      Repo.update_all(Webhook, set: [state: "disabled", disabled_at: now, inserted_at: now])
      [lowest | _rest] = hooks |> Enum.map(& &1.id) |> Enum.sort()
      first = Enum.random(hooks -- [Enum.find(hooks, &(&1.id == lowest))])

      Repo.update_all(from(w in Webhook, where: w.id == ^first.id),
        set: [inserted_at: DateTime.add(now, -60)]
      )

      assert ctx.sk_conn |> register(ctx, %{"url" => hook_url()}) |> json_response(201)
      refute MapSet.member?(ids(), first.id)
      assert ctx.sk_conn |> register(ctx, %{"url" => hook_url()}) |> json_response(201)
      refute MapSet.member?(ids(), lowest)
      assert count() == 100
    end
  end

  defp fill(ctx, n, change_request) do
    for _n <- 1..n do
      {:ok, :created, webhook} =
        GoodFlows.Webhooks.register(ctx.project, ctx.sk_key, %{
          "url" => hook_url(),
          "change_request" => change_request
        })

      webhook
    end
  end

  defp ids, do: Webhook |> select([w], w.id) |> Repo.all() |> MapSet.new()

  describe "list and delete" do
    test "any read key lists newest first and filters by change request", ctx do
      %{"data" => %{"id" => for_42}} =
        ctx.sk_conn
        |> register(ctx, %{"url" => hook_url(), "change_request" => 1})
        |> json_response(201)

      %{"data" => %{"id" => project_wide}} =
        ctx.sk_conn |> register(ctx, %{"url" => hook_url()}) |> json_response(201)

      body = ctx.pk_conn |> get(path(ctx)) |> json_response(200)
      assert_schema(body, "WebhookListResponse", ApiSpec.spec())
      assert Enum.map(body["data"], & &1["id"]) == [project_wide, for_42]

      filtered = ctx.pk_conn |> get(path(ctx), %{"change_request" => "1"}) |> json_response(200)
      assert Enum.map(filtered["data"], & &1["id"]) == [for_42]

      for value <- ~w(abc 0 -1 999) do
        assert %{"errors" => %{"change_request" => _}} =
                 ctx.pk_conn |> get(path(ctx), %{"change_request" => value}) |> json_response(422)
      end

      assert %{"errors" => %{"change_request" => [message]}} =
               ctx.pk_conn |> get(path(ctx), %{"change_request" => "999"}) |> json_response(422)

      assert message =~ "send the number of one of its change requests"

      owner = Repo.preload(ctx.sk_key, :account_user).account_user
      {:ok, {_key, ck}} = Keys.mint(owner, ctx.project, %{"access" => "read_write"})
      assert api_conn(ck) |> get(path(ctx)) |> json_response(403)
      assert ctx.other_conn |> get(path(ctx)) |> json_response(404)
    end

    test "delete is 204, then 404; other projects' and malformed ids are 404", ctx do
      %{"data" => %{"id" => id}} =
        ctx.sk_conn
        |> register(ctx, %{"url" => hook_url(), "change_request" => 1})
        |> json_response(201)

      assert ctx.pk_conn |> delete("#{path(ctx)}/#{id}") |> json_response(403)
      assert ctx.sk_conn |> delete("#{path(ctx)}/#{id}") |> response(204)
      assert ctx.sk_conn |> delete("#{path(ctx)}/#{id}") |> json_response(404)
      assert count() == 0

      other = project_fixture(ctx.account)

      %{"data" => %{"id" => other_id}} =
        ctx.sk_conn
        |> post_json("/api/v1/projects/#{other.slug}/webhooks", %{"url" => hook_url()})
        |> json_response(201)

      assert ctx.sk_conn |> delete("#{path(ctx)}/#{other_id}") |> json_response(404)
      assert ctx.sk_conn |> delete("#{path(ctx)}/not-a-uuid") |> json_response(404)
      assert count() == 1
    end
  end
end
