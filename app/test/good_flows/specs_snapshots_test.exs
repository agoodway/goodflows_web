defmodule GoodFlows.SpecsSnapshotsTest do
  use GoodFlows.DataCase, async: true

  import Ecto.Query
  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures

  alias GoodFlows.Projects
  alias GoodFlows.Repo
  alias GoodFlows.SpecsSnapshots
  alias GoodFlows.SpecsSnapshots.Snapshot

  setup do
    account = account_fixture()
    au = account_user_fixture(account, user_fixture(), :owner)
    {key, _token} = api_key_fixture(au, %{type: :private})
    %{project: project_fixture(account), key: key, account: account}
  end

  defp body(commit),
    do: %{
      "commit" => commit,
      "files" => %{"goodflows/specs/a/spec.md" => "## Requirements\n"},
      "archived" => []
    }

  defp upload!(ctx, commit) do
    {:ok, _status, snapshot} = SpecsSnapshots.upload(ctx.project, ctx.key, body(commit))
    snapshot
  end

  defp age!(snapshot, days) do
    at = DateTime.add(DateTime.utc_now(), -days * 86_400, :second)
    Repo.update_all(from(s in Snapshot, where: s.id == ^snapshot.id), set: [superseded_at: at])
  end

  test "the sweep deletes snapshots 90 days after they stopped being current", ctx do
    old = upload!(ctx, "aaaaaaa")
    recent = upload!(ctx, "bbbbbbb")
    current = upload!(ctx, "ccccccc")

    age!(old, 91)
    age!(recent, 89)

    Repo.update_all(from(s in Snapshot, where: s.id == ^current.id),
      set: [inserted_at: ~U[2000-01-01 00:00:00.000000Z]]
    )

    assert %{specs_snapshots_deleted: 1} = SpecsSnapshots.sweep()

    assert Repo.all(from s in Snapshot, select: s.commit, order_by: s.commit) ==
             ~w(bbbbbbb ccccccc)

    assert {:ok, %Snapshot{commit: "ccccccc"}} = SpecsSnapshots.current(ctx.project)
  end

  test "snapshots never block a project delete and go with it", ctx do
    upload!(ctx, "aaaaaaa")
    upload!(ctx, "bbbbbbb")
    assert :ok = Projects.delete_project(ctx.account, ctx.project)
    assert Repo.aggregate(Snapshot, :count) == 0
  end
end
