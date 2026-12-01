defmodule GoodFlowsWeb.Api.V1.WebhookControllerTest do
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.ChangeRequestFixtures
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

      assert_schema(created, "WebhookResponse", ApiSpec.spec())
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

      Repo.update_all(Webhook, set: [state: "disabled", disabled_at: DateTime.utc_now()])
      assert ctx.sk_conn |> register(ctx, %{"url" => hook_url(102)}) |> json_response(422)
      assert ctx.sk_conn |> register(ctx, %{"url" => hook_url(7)}) |> json_response(200)
      assert count() == 100
    end
  end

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
