defmodule GoodFlows.WebhooksCleanupTest do
  use GoodFlowsWeb.ConnCase, async: true

  import Ecto.Query
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.MergeFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.ChangeRequests.{ChangeRequest, Event}
  alias GoodFlows.Repo
  alias GoodFlows.Webhooks
  alias GoodFlows.Webhooks.Webhook

  setup :api_setup

  setup ctx do
    project = project_fixture(ctx.account)
    for _n <- 1..3, do: create_cr(ctx.sk_conn, project.slug)
    %{project: project}
  end

  defp register!(ctx, body) do
    ctx.sk_conn
    |> post_json("/api/v1/projects/#{ctx.project.slug}/webhooks", body)
    |> json_response(201)
    |> get_in(["data", "id"])
  end

  defp hook_url, do: "https://hooks.example.com/#{System.unique_integer([:positive])}"

  defp ago(days), do: DateTime.add(DateTime.utc_now(), -days, :day)

  defp exists?(id), do: Repo.get(Webhook, id) != nil

  defp cr_id(ctx, number),
    do:
      Repo.one!(
        from c in ChangeRequest,
          where: c.project_id == ^ctx.project.id and c.number == ^number,
          select: c.id
      )

  defp backdate_registrations(days),
    do: Repo.update_all(Webhook, set: [inserted_at: ago(days)])

  test "a merged change request's webhook goes 7 days after the merge; project-wide stays", ctx do
    for_1 = register!(ctx, %{"url" => hook_url(), "change_request" => 1})
    project_wide = register!(ctx, %{"url" => hook_url()})
    _ = ctx.sk_conn |> merged(ctx.project.slug, 1, sha(9)) |> json_response(200)
    backdate_registrations(20)

    Repo.update_all(from(c in ChangeRequest, where: c.id == ^cr_id(ctx, 1)),
      set: [merged_at: ago(6)]
    )

    Webhooks.cleanup()
    assert exists?(for_1) and exists?(project_wide)

    Repo.update_all(from(c in ChangeRequest, where: c.id == ^cr_id(ctx, 1)),
      set: [merged_at: ago(9)]
    )

    Webhooks.cleanup()
    refute exists?(for_1)
    assert exists?(project_wide)
  end

  test "a reopened change request keeps its webhook; the latest close starts the clock", ctx do
    hook = register!(ctx, %{"url" => hook_url(), "change_request" => 2})
    slug = ctx.project.slug
    _ = ctx.sk_conn |> post(cr_path(slug, 2, "/close")) |> json_response(200)
    _ = ctx.sk_conn |> post(cr_path(slug, 2, "/reopen")) |> json_response(200)
    backdate_registrations(20)
    id = cr_id(ctx, 2)

    Repo.update_all(
      from(e in Event, where: e.change_request_id == ^id and e.to_state == "closed"),
      set: [inserted_at: ago(10)]
    )

    Repo.update_all(
      from(e in Event, where: e.change_request_id == ^id and e.to_state != "closed"),
      set: [inserted_at: ago(7)]
    )

    Webhooks.cleanup()
    assert exists?(hook)

    # Closed again: the latest close counts, not the first.
    _ = ctx.sk_conn |> post(cr_path(slug, 2, "/close")) |> json_response(200)
    Webhooks.cleanup()
    assert exists?(hook)

    Repo.update_all(from(e in Event, where: e.change_request_id == ^id),
      set: [inserted_at: ago(8)]
    )

    Webhooks.cleanup()
    refute exists?(hook)
  end

  test "a webhook for a long-merged change request stays 7 days after its registration", ctx do
    _ = ctx.sk_conn |> merged(ctx.project.slug, 3, sha(8)) |> json_response(200)

    Repo.update_all(from(c in ChangeRequest, where: c.id == ^cr_id(ctx, 3)),
      set: [merged_at: ago(30)]
    )

    hook = register!(ctx, %{"url" => hook_url(), "change_request" => 3})
    Webhooks.cleanup()
    assert exists?(hook)

    # Re-registering does not restart the clock.
    backdate_registrations(8)

    _ =
      ctx.sk_conn
      |> post_json("/api/v1/projects/#{ctx.project.slug}/webhooks", %{
        "url" => Repo.get!(Webhook, hook).url,
        "change_request" => 3
      })
      |> json_response(200)

    Webhooks.cleanup()
    refute exists?(hook)
  end

  test "a disabled webhook goes 7 days after it was disabled unless registered again", ctx do
    gone = register!(ctx, %{"url" => hook_url()})
    kept = register!(ctx, %{"url" => hook_url()})
    recent = register!(ctx, %{"url" => hook_url()})

    Repo.update_all(from(w in Webhook, where: w.id in [^gone, ^kept]),
      set: [state: "disabled", disabled_reason: "the receiver answered 410", disabled_at: ago(9)]
    )

    Repo.update_all(from(w in Webhook, where: w.id == ^recent),
      set: [state: "disabled", disabled_reason: "x", disabled_at: ago(6)]
    )

    _ =
      ctx.sk_conn
      |> post_json("/api/v1/projects/#{ctx.project.slug}/webhooks", %{
        "url" => Repo.get!(Webhook, kept).url
      })
      |> json_response(200)

    Webhooks.cleanup()
    refute exists?(gone)
    assert exists?(kept)
    assert exists?(recent)
  end

  test "the cleanup disables webhooks whose registering key expired", ctx do
    hook = register!(ctx, %{"url" => hook_url()})

    Repo.update_all(from(k in GoodFlows.Accounts.ApiKey, where: k.id == ^ctx.sk_key.id),
      set: [expires_at: DateTime.add(DateTime.utc_now(:second), -1)]
    )

    Webhooks.cleanup()
    webhook = Repo.get!(Webhook, hook)
    assert webhook.state == "disabled"
    assert webhook.disabled_reason =~ "expired"
  end

  test "the cleanup disables webhooks whose registering key was deleted", ctx do
    owner = Repo.preload(ctx.sk_key, :account_user).account_user
    {key, token} = GoodFlows.AccountsFixtures.api_key_fixture(owner, %{type: :private})

    hook =
      api_conn(token)
      |> post_json("/api/v1/projects/#{ctx.project.slug}/webhooks", %{"url" => hook_url()})
      |> json_response(201)
      |> get_in(["data", "id"])

    Repo.delete!(key)
    Webhooks.cleanup()
    webhook = Repo.get!(Webhook, hook)
    assert webhook.state == "disabled"
    assert webhook.disabled_reason =~ "no longer exists"
  end
end
