defmodule GoodFlows.AccountRenameConcurrencyTest do
  # Outside the SQL sandbox so the transactions run on separate connections
  # and really overlap. Accounts are deleted in on_exit.
  use ExUnit.Case, async: false

  import Ecto.Query
  import GoodFlows.AccountsFixtures

  alias Ecto.Adapters.SQL.Sandbox
  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.Account
  alias GoodFlows.Repo

  setup do
    slug = "race-#{System.unique_integer([:positive])}"
    account = unboxed(fn -> account_fixture(%{slug: slug}) end)

    on_exit(fn ->
      unboxed(fn -> Repo.delete_all(from a in Account, where: like(a.slug, ^"#{slug}%")) end)
    end)

    %{account: account, slug: slug}
  end

  defp unboxed(fun), do: Sandbox.unboxed_run(Repo, fun)

  defp await_blocked_backend(attempts \\ 500)
  defp await_blocked_backend(0), do: flunk("the claim never waited for the rename")

  defp await_blocked_backend(attempts) do
    %{rows: [[blocked]]} =
      Repo.query!(
        "SELECT count(*) FROM pg_stat_activity WHERE pg_backend_pid() = ANY(pg_blocking_pids(pid))"
      )

    if blocked == 0 do
      Repo.query!("SELECT pg_sleep(0.01)")
      await_blocked_backend(attempts - 1)
    end
  end

  test "a signup waiting on a slug that a rename gives up does not get it", ctx do
    claim =
      unboxed(fn ->
        {:ok, claim} =
          Repo.transaction(fn ->
            {:ok, _} = Accounts.rename_account(ctx.account, ctx.slug <> "-new")

            claim =
              Task.async(fn ->
                unboxed(fn -> Accounts.create_account(%{name: "X", slug: ctx.slug}) end)
              end)

            await_blocked_backend()
            claim
          end)

        claim
      end)

    assert {:error, %{errors: [slug: {"has already been taken", _}]}} = Task.await(claim)
  end

  test "concurrent renames never hold more than the limit", ctx do
    results =
      1..8
      |> Enum.map(fn n ->
        Task.async(fn ->
          unboxed(fn -> Accounts.rename_account(ctx.account, "#{ctx.slug}-#{n}") end)
        end)
      end)
      |> Task.await_many(30_000)

    assert Enum.count(results, &match?({:ok, _}, &1)) == 3
    assert length(unboxed(fn -> Accounts.list_former_slugs(ctx.account) end)) == 3
  end
end
