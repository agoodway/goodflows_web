defmodule GoodFlows.WebhooksConcurrencyTest do
  # Outside the SQL sandbox so registrations run on separate connections
  # and really race. The account (cascading to its project and webhooks)
  # is deleted in on_exit.
  use ExUnit.Case, async: false

  import Ecto.Query
  import GoodFlows.AccountsFixtures
  import GoodFlows.ChangeRequestFixtures
  import GoodFlows.MergeFixtures
  import GoodFlows.SpryFixtures

  alias Ecto.Adapters.SQL.Sandbox
  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.{Account, User}
  alias GoodFlows.ProjectEvents
  alias GoodFlows.Repo
  alias GoodFlows.Webhooks
  alias GoodFlows.Webhooks.Webhook

  setup do
    ctx =
      unboxed(fn ->
        user = user_fixture()

        {:ok, account} =
          Accounts.create_account(user, %{name: "Hooks #{System.unique_integer()}"})

        account_user = Accounts.get_account_user(user, account)
        {key, _token} = api_key_fixture(account_user, %{type: :private})
        %{account: account, user: user, key: key, project: project_fixture(account)}
      end)

    on_exit(fn ->
      unboxed(fn ->
        Repo.delete_all(from a in Account, where: a.id == ^ctx.account.id)
        Repo.delete_all(from u in User, where: u.id == ^ctx.user.id)
      end)
    end)

    ctx
  end

  defp unboxed(fun), do: Sandbox.unboxed_run(Repo, fun)

  defp url(n), do: "https://hooks.example.com/#{n}"

  defp count(ctx),
    do:
      unboxed(fn ->
        Repo.aggregate(from(w in Webhook, where: w.project_id == ^ctx.project.id), :count)
      end)

  defp unboxed_call(fun, i), do: unboxed(fn -> fun.(i) end)

  defp race(fun, n) do
    1..n
    |> Enum.map(fn i -> Task.async(fn -> unboxed_call(fun, i) end) end)
    |> Task.await_many(30_000)
  end

  test "concurrent registrations never take a project past 100", ctx do
    unboxed(fn ->
      for n <- 1..97,
          do: {:ok, :created, _} = Webhooks.register(ctx.project, ctx.key, %{"url" => url(n)})
    end)

    results =
      race(fn i -> Webhooks.register(ctx.project, ctx.key, %{"url" => url(1000 + i)}) end, 10)

    assert Enum.count(results, &match?({:ok, :created, _}, &1)) == 3
    assert Enum.count(results, &match?({:error, {:unprocessable, _}}, &1)) == 7
    assert count(ctx) == 100
  end

  test "concurrent registrations at the limit prune one each and stay at 100", ctx do
    merged =
      unboxed(fn ->
        {_key, token} =
          api_key_fixture(Accounts.get_account_user(ctx.user, ctx.account), %{type: :private})

        conn = GoodFlowsWeb.ConnCase.api_conn(token)
        create_cr(conn, ctx.project.slug)

        merged =
          for n <- 1..2 do
            {:ok, :created, webhook} =
              Webhooks.register(ctx.project, ctx.key, %{"url" => url(n), "change_request" => 1})

            webhook.id
          end

        for n <- 3..100,
            do: {:ok, :created, _} = Webhooks.register(ctx.project, ctx.key, %{"url" => url(n)})

        _ = conn |> merged(ctx.project.slug, 1, sha(9)) |> Phoenix.ConnTest.json_response(200)
        merged
      end)

    results =
      race(fn i -> Webhooks.register(ctx.project, ctx.key, %{"url" => url(1000 + i)}) end, 5)

    assert Enum.count(results, &match?({:ok, :created, _}, &1)) == 2
    assert Enum.count(results, &match?({:error, {:unprocessable, _}}, &1)) == 3
    assert count(ctx) == 100
    assert unboxed(fn -> Repo.all(from w in Webhook, where: w.id in ^merged) end) == []
  end

  test "concurrent identical registrations leave one webhook", ctx do
    results = race(fn _i -> Webhooks.register(ctx.project, ctx.key, %{"url" => url(1)}) end, 10)
    assert Enum.count(results, &match?({:ok, :created, _}, &1)) == 1
    assert Enum.count(results, &match?({:ok, :updated, _}, &1)) == 9
    assert count(ctx) == 1
  end

  test "concurrent rotations each return a secret that still signs", ctx do
    {:ok, :created, webhook} =
      unboxed(fn -> Webhooks.register(ctx.project, ctx.key, %{"url" => url(1)}) end)

    for _round <- 1..5 do
      returned =
        race(fn _i -> Webhooks.rotate_secret(ctx.project, webhook.id) end, 2)
        |> Enum.map(fn {:ok, %Webhook{signing_secret: secret}} -> secret end)

      stored = unboxed(fn -> Repo.get!(Webhook, webhook.id) end)
      assert Enum.uniq(returned) == returned

      # The last to commit is current and the other its previous secret.
      assert Enum.sort(returned) ==
               Enum.sort([stored.signing_secret, stored.previous_signing_secret])
    end
  end

  test "an event committed while a webhook registers is delivered only if recorded after it",
       ctx do
    # Registration takes the project's event lock, so every event either
    # precedes the registration (no delivery) or follows it (a delivery).
    results =
      race(
        fn
          1 ->
            Webhooks.register(ctx.project, ctx.key, %{"url" => url(1)})

          _i ->
            Repo.transaction(fn ->
              ProjectEvents.record(
                ctx.project.id,
                nil,
                "change_deleted",
                %{"change_id" => "x"},
                nil
              )
            end)
        end,
        20
      )

    {:ok, :created, webhook} = hd(results)

    unboxed(fn ->
      after_registration =
        Repo.all(
          from e in GoodFlows.ProjectEvents.Event,
            where: e.project_id == ^ctx.project.id and e.id > ^webhook.deliver_after_event_id,
            select: e.id,
            order_by: e.id
        )

      # Each event recorded after the registration, and none before it,
      # was queued in its own transaction.
      assert outbox(ctx) == after_registration

      # fan_out skips outbox rows another transaction holds (such as a
      # sandboxed fan-out of a test run sharing this database) and takes
      # them on a later call, so drain until this project's rows are gone.
      drain_outbox(ctx, System.monotonic_time(:millisecond) + 30_000)

      delivered =
        Repo.all(
          from d in GoodFlows.Webhooks.Delivery,
            where: d.webhook_id == ^webhook.id,
            select: d.event_id,
            order_by: d.event_id
        )

      assert delivered == after_registration
    end)
  end

  defp outbox(ctx),
    do:
      Repo.all(
        from o in "project_webhook_outbox",
          join: e in GoodFlows.ProjectEvents.Event,
          on: e.id == o.event_id,
          where: e.project_id == ^ctx.project.id,
          select: o.event_id,
          order_by: o.event_id
      )

  defp drain_outbox(ctx, deadline) do
    Webhooks.fan_out(DateTime.utc_now())

    cond do
      outbox(ctx) == [] ->
        :ok

      System.monotonic_time(:millisecond) > deadline ->
        flunk("outbox rows #{inspect(outbox(ctx))} were not taken within 30 s")

      true ->
        Process.sleep(50)
        drain_outbox(ctx, deadline)
    end
  end
end
