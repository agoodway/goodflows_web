defmodule GoodFlows.ReleasesConcurrencyTest do
  # Not async and outside the SQL sandbox: each racer needs its own
  # connection. Rows are committed and deleted in on_exit.
  use ExUnit.Case, async: false

  import Ecto.Query
  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures

  alias Ecto.Adapters.SQL.Sandbox
  alias GoodFlows.Accounts
  alias GoodFlows.Accounts.{Account, User}
  alias GoodFlows.Deployments
  alias GoodFlows.Deployments.Deployment
  alias GoodFlows.ProjectEvents.Event
  alias GoodFlows.Releases
  alias GoodFlows.Releases.Release
  alias GoodFlows.Repo

  @commit String.duplicate("a", 40)

  defp unboxed(fun), do: Sandbox.unboxed_run(Repo, fun)

  setup do
    ctx =
      unboxed(fn ->
        user = user_fixture()

        {:ok, account} =
          Accounts.create_account(user, %{name: "RRace #{System.unique_integer()}"})

        owner = Accounts.get_account_user(user, account)
        {key, _} = api_key_fixture(owner, %{type: :private})
        project = project_fixture(account)
        %{account: account, user: user, key: key, project: project}
      end)

    on_exit(fn ->
      unboxed(fn ->
        Repo.delete_all(from d in Deployment, where: d.project_id == ^ctx.project.id)
        Repo.delete_all(from r in Release, where: r.project_id == ^ctx.project.id)
        Repo.delete_all(from a in Account, where: a.id == ^ctx.account.id)
        Repo.delete_all(from u in User, where: u.id == ^ctx.user.id)
      end)
    end)

    ctx
  end

  # Runs each function in its own connection, released together.
  defp race(funs) do
    parent = self()

    tasks = for fun <- funs, do: Task.async(fn -> racer(parent, fun) end)
    pids = for _ <- tasks, do: receive(do: ({:ready, pid} -> pid))
    Enum.each(pids, &send(&1, :go))
    Task.await_many(tasks, 15_000)
  end

  defp racer(parent, fun) do
    unboxed(fn ->
      send(parent, {:ready, self()})
      receive do: (:go -> fun.())
    end)
  end

  defp body(version, notes),
    do: %{"version" => version, "commit" => @commit, "notes" => notes, "files" => []}

  defp count(query), do: unboxed(fn -> Repo.aggregate(query, :count) end)

  defp published(ctx, version) do
    unboxed(fn ->
      {:ok, %{created: true}} = Releases.create(ctx.project, ctx.key, body(version, ""))
      {:ok, _release} = Releases.publish(ctx.project, ctx.key, version)
    end)
  end

  test "concurrent creates of one version with the same body store one release", ctx do
    results =
      race(for _ <- 1..6, do: fn -> Releases.create(ctx.project, ctx.key, body("1.0.0", "n")) end)

    assert Enum.all?(results, &match?({:ok, _}, &1))
    assert Enum.count(results, fn {:ok, r} -> r.created end) == 1
    assert results |> Enum.map(fn {:ok, r} -> r.release.id end) |> Enum.uniq() |> length() == 1

    assert count(from r in Release, where: r.project_id == ^ctx.project.id) == 1
  end

  test "concurrent creates of one version with different bodies: one wins, the rest 409",
       ctx do
    results =
      race(
        for i <- 1..6,
            do: fn -> Releases.create(ctx.project, ctx.key, body("1.0.0", "notes #{i}")) end
      )

    assert Enum.count(results, &match?({:ok, %{created: true}}, &1)) == 1
    assert Enum.count(results, &(&1 == {:error, :release_conflict})) == 5
    assert count(from r in Release, where: r.project_id == ^ctx.project.id) == 1
  end

  test "racing finishes of one deployment: one sets it, the other is 409, one event", ctx do
    published(ctx, "1.0.0")

    {:ok, %{deployment: deployment}} =
      unboxed(fn ->
        Deployments.start(ctx.project, ctx.key, %{
          "version" => "1.0.0",
          "environment" => "production"
        })
      end)

    results =
      race(
        for status <- ["succeeded", "failed"],
            do: fn ->
              Deployments.finish(ctx.project, ctx.key, deployment.id, %{"status" => status})
            end
      )

    assert Enum.count(results, &match?({:ok, _}, &1)) == 1
    assert Enum.count(results, &match?({:error, {:deployment_finished, _}}, &1)) == 1

    assert count(
             from e in Event,
               where:
                 e.project_id == ^ctx.project.id and e.type == "deployment_status_changed" and
                   fragment("?->>'from' = 'in_progress'", e.data)
           ) == 1
  end

  test "a deployment start racing a delete of its release: one of them wins cleanly", ctx do
    for i <- 1..10 do
      version = "2.0.#{i}"
      published(ctx, version)

      [started, deleted] =
        race([
          fn ->
            Deployments.start(ctx.project, ctx.key, %{
              "version" => version,
              "environment" => "production"
            })
          end,
          fn -> Releases.delete(ctx.project, version) end
        ])

      remaining =
        count(from r in Release, where: r.project_id == ^ctx.project.id and r.version == ^version)

      case started do
        {:ok, %{deployment: %Deployment{}}} ->
          assert deleted == {:error, :release_deployed}
          assert remaining == 1

        {:error, {:invalid_body, %{"version" => _}}} ->
          assert deleted == :ok
          assert remaining == 0
      end
    end
  end
end
