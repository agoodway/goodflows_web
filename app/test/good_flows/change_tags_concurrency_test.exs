defmodule GoodFlows.ChangeTagsConcurrencyTest do
  # Outside the SQL sandbox so tag creates run on separate connections and
  # really race. The account (cascading to its project and tags) is deleted
  # in on_exit.
  use ExUnit.Case, async: false

  import Ecto.Query
  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures

  alias Ecto.Adapters.SQL.Sandbox
  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.{Account, User}
  alias GoodFlows.ChangeTags
  alias GoodFlows.ChangeTags.Tag
  alias GoodFlows.Repo

  setup do
    ctx =
      unboxed(fn ->
        user = user_fixture()
        {:ok, account} = Accounts.create_account(user, %{name: "Tags #{System.unique_integer()}"})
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

  defp unboxed_call(fun, i), do: unboxed(fn -> fun.(i) end)

  defp race(fun, n) do
    1..n
    |> Enum.map(fn i -> Task.async(fn -> unboxed_call(fun, i) end) end)
    |> Task.await_many(30_000)
  end

  defp count(ctx),
    do:
      unboxed(fn ->
        Repo.aggregate(from(t in Tag, where: t.project_id == ^ctx.project.id), :count)
      end)

  test "concurrent creates never take a project past 500 tags", ctx do
    unboxed(fn ->
      for n <- 1..499,
          do: {:ok, _} = ChangeTags.create(ctx.project, ctx.key, %{"name" => "t#{n}"})
    end)

    results =
      race(fn i -> ChangeTags.create(ctx.project, ctx.key, %{"name" => "new-#{i}"}) end, 5)

    assert Enum.count(results, &match?({:ok, %Tag{}}, &1)) == 1
    assert Enum.count(results, &(&1 == {:error, :tag_limit})) == 4
    assert count(ctx) == 500
  end

  test "concurrent creates of one name ignoring case leave one tag", ctx do
    name = fn i -> if rem(i, 2) == 0, do: "RACE", else: "race" end
    results = race(fn i -> ChangeTags.create(ctx.project, ctx.key, %{"name" => name.(i)}) end, 6)

    assert Enum.count(results, &match?({:ok, %Tag{}}, &1)) == 1
    assert Enum.count(results, &match?({:error, {:tag_exists, %Tag{}}}, &1)) == 5
    assert count(ctx) == 1
  end
end
