defmodule GoodFlowsWeb.AccountLive.SettingsTest do
  use GoodFlowsWeb.ConnCase, async: true

  import GoodFlows.AccountsFixtures
  import Phoenix.LiveViewTest

  alias GoodFlows.Accounts

  setup do
    user = user_fixture()
    account = account_fixture(%{slug: "start-#{System.unique_integer([:positive])}"})
    membership = account_user_fixture(account, user, :owner)

    %{
      conn: log_in_user(build_conn(), user),
      account: account,
      membership: membership,
      path: "/dashboard/accounts/#{account.slug}/settings"
    }
  end

  defp submit(view, slug),
    do: view |> form("#account-slug-form", account: %{slug: slug}) |> render_submit()

  test "an owner renames the account and lands on its new URL", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    new = ctx.account.slug <> "-new"
    submit(view, new)

    assert_redirect(view, "/dashboard/accounts/#{new}/settings")
    {:ok, view, _html} = live(ctx.conn, "/dashboard/accounts/#{new}/settings")
    assert has_element?(view, "#former-slugs li", ctx.account.slug)
  end

  test "an owner sees why a rename is refused", ctx do
    account_fixture(%{slug: "someone-elses"})
    {:ok, view, _html} = live(ctx.conn, ctx.path)

    submit(view, "someone-elses")
    assert has_element?(view, "#account-slug-form", "has already been taken")

    for n <- 1..3, do: {:ok, _} = Accounts.rename_account(ctx.account, "#{ctx.account.slug}-#{n}")
    submit(view, ctx.account.slug <> "-4")
    assert has_element?(view, "#account-slug-form", "already holds 3 old slugs")
  end

  test "admins and members cannot rename", ctx do
    for role <- [:admin, :member] do
      {:ok, _} = Accounts.update_account_user_role(ctx.membership, role)
      {:ok, view, _html} = live(ctx.conn, ctx.path)
      refute has_element?(view, "#account-slug-form")
      assert has_element?(view, "#account-slug-read-only", ctx.account.slug)
    end
  end

  test "an owner demoted while the page is open cannot rename", ctx do
    {:ok, view, _html} = live(ctx.conn, ctx.path)
    {:ok, _} = Accounts.update_account_user_role(ctx.membership, :admin)
    submit(view, ctx.account.slug <> "-new")

    refute has_element?(view, "#account-slug-form")
    assert Accounts.get_account(ctx.account.id).slug == ctx.account.slug
  end
end
