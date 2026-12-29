defmodule GoodFlowsWeb.Api.V1.WebhookSettingsTest do
  # Not async: these tests change the global log level and the
  # loopback-webhooks setting.
  use GoodFlowsWeb.ConnCase, async: false

  import ExUnit.CaptureLog
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.Repo
  alias GoodFlows.Webhooks.Webhook

  setup :api_setup

  setup ctx do
    %{project: project_fixture(ctx.account)}
  end

  defp path(ctx), do: "/api/v1/projects/#{ctx.project.slug}/webhooks"

  test "the loopback-webhooks setting is on in test and allows only http to loopback hosts",
       ctx do
    assert Application.get_env(:good_flows, :webhooks_allow_loopback) == true

    for url <- ~w(http://localhost:4100/hook http://127.0.0.1:4100/hook http://[::1]:4100/hook
                  http://agent.localhost:4100/hook) do
      assert ctx.sk_conn |> post_json(path(ctx), %{"url" => url}) |> json_response(201), url
    end

    Application.put_env(:good_flows, :webhooks_allow_loopback, false)

    try do
      for url <- ~w(http://localhost:4200/hook http://127.0.0.1:4200/hook) do
        assert %{"errors" => %{"url" => _}} =
                 ctx.sk_conn |> post_json(path(ctx), %{"url" => url}) |> json_response(422)
      end
    after
      Application.put_env(:good_flows, :webhooks_allow_loopback, true)
    end

    assert Repo.aggregate(Webhook, :count) == 4
  end

  test "the URL is in no response or log line, and is stored encrypted", ctx do
    secret = "s3cr3t-#{System.unique_integer([:positive])}"
    url = "https://hooks.example.com/amp/#{secret}?capability=#{secret}"

    log =
      capture_log([level: :debug], fn ->
        Logger.configure(level: :debug)

        try do
          created = ctx.sk_conn |> post_json(path(ctx), %{"url" => url}) |> json_response(201)
          again = ctx.sk_conn |> post_json(path(ctx), %{"url" => url}) |> json_response(200)
          listed = ctx.sk_conn |> get(path(ctx)) |> json_response(200)

          errors =
            ctx.sk_conn
            |> post_json(path(ctx), %{"url" => url, "types" => ["nope"]})
            |> json_response(422)

          for body <- [created, again, listed, errors] do
            encoded = Jason.encode!(body)
            refute encoded =~ secret
            refute encoded =~ "\"url\":"
          end

          data = created["data"]
          assert data["url_host"] == "hooks.example.com"
          assert data["url_sha256"] == :sha256 |> :crypto.hash(url) |> Base.encode16(case: :lower)
          refute Map.has_key?(data, "url")
        after
          Logger.configure(level: :warning)
        end
      end)

    assert log =~ "/webhooks"
    refute log =~ secret

    %{rows: [[stored]]} = Repo.query!("SELECT url FROM project_webhooks")
    refute stored =~ secret
    refute stored =~ "hooks.example.com"
    assert %Webhook{url: ^url} = webhook = Repo.one!(Webhook)
    refute inspect(webhook) =~ secret
  end

  test "a webhook pruned at the limit is logged by project and id, never URL or token", ctx do
    secret = "s3cr3t-#{System.unique_integer([:positive])}"
    token = "tok-#{secret}"

    [pruned | _rest] =
      for n <- 1..100 do
        {:ok, :created, webhook} =
          GoodFlows.Webhooks.register(ctx.project, ctx.sk_key, %{
            "url" => "https://hooks.example.com/#{secret}/#{n}",
            "auth_token" => token
          })

        webhook
      end

    assert GoodFlows.Webhooks.disable(pruned.id, "the receiver answered 410", DateTime.utc_now())

    log =
      capture_log([level: :debug], fn ->
        Logger.configure(level: :debug)

        try do
          ctx.sk_conn
          |> post_json(path(ctx), %{"url" => "https://hooks.example.com/new"})
          |> json_response(201)
        after
          Logger.configure(level: :warning)
        end
      end)

    refute Repo.get(Webhook, pruned.id)
    assert log |> String.split("\n") |> Enum.any?(&(&1 =~ pruned.id and &1 =~ ctx.project.slug))
    refute log =~ secret
  end
end
