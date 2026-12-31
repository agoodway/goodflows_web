defmodule GoodFlowsWeb.Components.AccountSwitcherTest do
  @moduledoc """
  The sidebar account switcher lists the accounts the page loaded when it
  opened the account, and runs no query of its own.
  """
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.AccountsFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.Accounts

  setup :register_and_log_in_user

  setup %{user: user} do
    acme = account_fixture(%{name: "Acme Corp"})
    globex = account_fixture(%{name: "Globex Industries"})
    account_user_fixture(acme, user, :owner)
    globex_membership = account_user_fixture(globex, user, :member)

    [{own, :owner}] =
      Accounts.list_user_accounts(user) |> Enum.reject(&(elem(&1, 0).id in [acme.id, globex.id]))

    %{acme: acme, globex: globex, own: own, globex_membership: globex_membership}
  end

  defp switcher(html), do: html |> LazyHTML.from_fragment() |> LazyHTML.query("#account-switcher")

  # The name and role the switcher shows for the current account.
  defp current(switcher) do
    for selector <- ["div.font-medium", "div.min-w-0 > div.font-mono"] do
      switcher |> LazyHTML.query(selector) |> LazyHTML.text() |> squish()
    end
  end

  defp links(switcher) do
    for a <- LazyHTML.query(switcher, "a.menu-item") do
      spans = for span <- LazyHTML.query(a, "span"), do: span |> LazyHTML.text() |> squish()
      {a |> LazyHTML.attribute("href") |> List.first(), spans}
    end
  end

  defp squish(text), do: text |> String.split() |> Enum.join(" ")

  defp assert_switcher(html, ctx) do
    switcher = switcher(html)
    assert current(switcher) == ["Acme Corp", "Owner"]
    assert switcher |> LazyHTML.query("[aria-current=true]") |> LazyHTML.text() =~ "Acme Corp"

    assert Enum.sort(links(switcher)) ==
             Enum.sort([
               {"/dashboard/accounts/#{ctx.globex.slug}", ["Globex Industries", "Member"]},
               {"/dashboard/accounts/#{ctx.own.slug}", [ctx.own.name, "Owner"]}
             ])
  end

  test "the static render and the connected page list every account with its role", ctx do
    path = ~p"/dashboard/accounts/#{ctx.acme.slug}"
    static = ctx.conn |> get(path) |> html_response(200)
    assert_switcher(static, ctx)

    {:ok, _view, connected} = live(ctx.conn, path)
    assert_switcher(connected, ctx)

    {:ok, view, _html} = live(ctx.conn, path <> "/projects")
    assert_switcher(render(view), ctx)
  end

  test "a role change shows on the next page load", ctx do
    path = ~p"/dashboard/accounts/#{ctx.globex.slug}"
    {:ok, view, _html} = live(ctx.conn, path)

    assert view |> render() |> switcher() |> current() == ["Globex Industries", "Member"]

    {:ok, _} = Accounts.update_account_user_role(ctx.globex_membership, :admin)

    {:ok, view, _html} = live(ctx.conn, path)

    assert view |> render() |> switcher() |> current() == ["Globex Industries", "Admin"]
  end

  describe "queries" do
    # Every repo query run by this test's processes, as who ran it: the
    # switcher, the `AccountContext` lookup in the on_mount that opens the
    # account, or :other.
    setup do
      test = self()
      handler = "account-switcher-queries-#{inspect(test)}"

      :telemetry.attach(
        handler,
        [:good_flows, :repo, :query],
        fn _event, _measurements, _metadata, _config ->
          if self() == test or test in Process.get(:"$callers", []) do
            send(test, {:query, query_owner()})
          end
        end,
        nil
      )

      on_exit(fn -> :telemetry.detach(handler) end)
    end

    defp query_owner do
      {:current_stacktrace, frames} = Process.info(self(), :current_stacktrace)

      cond do
        Enum.any?(frames, &match?({GoodFlowsWeb.Components.AccountSwitcher, _, _, _}, &1)) ->
          :switcher

        Enum.any?(frames, &match?({GoodFlowsWeb.UserAuth, :on_mount, _, _}, &1)) and
            Enum.any?(frames, &match?({GoodFlows.AccountContext, _, _, _}, &1)) ->
          :open_account

        true ->
          :other
      end
    end

    defp drain(acc \\ []) do
      receive do
        {:query, owner} -> drain([owner | acc])
      after
        0 -> Enum.frequencies(acc)
      end
    end

    test "a dashboard page load runs no switcher query and at most two to open the account",
         ctx do
      path = ~p"/dashboard/accounts/#{ctx.acme.slug}"
      drain()

      conn = get(ctx.conn, path)
      assert html_response(conn, 200) =~ "account-switcher"
      static = drain()

      # Connects to the page `get/2` rendered: one more mount.
      {:ok, view, _html} = live(conn)
      render(view)
      connected = drain()

      for counts <- [static, connected] do
        assert Map.get(counts, :switcher, 0) == 0
        # Today: the account by slug and the user's memberships.
        assert Map.get(counts, :open_account, 0) in 1..2
      end
    end
  end
end
