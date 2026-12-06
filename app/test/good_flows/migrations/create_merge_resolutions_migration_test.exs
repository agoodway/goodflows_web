defmodule GoodFlows.Migrations.CreateMergeResolutionsMigrationTest do
  # Migrates inside the sandbox transaction, like the other migration tests:
  # not alongside async tests, and the sandbox rollback restores the
  # migrated state even when an assertion fails midway.
  use GoodFlows.DataCase, async: false

  import GoodFlows.AccountsFixtures
  import GoodFlows.SpryFixtures

  alias Ecto.Migrator

  @version 20_261_204_111_334
  @migration GoodFlows.Repo.Migrations.CreateMergeResolutions

  setup_all do
    unless Code.ensure_loaded?(@migration) do
      Code.require_file(
        "#{@version}_create_merge_resolutions.exs",
        Migrator.migrations_path(Repo)
      )
    end

    :ok
  end

  # `migration_lock: false`: the lock would hold the shared sandbox
  # connection in this process while the migrator's task waits for it.
  defp migrate(direction) do
    Migrator.run(Repo, [{@version, @migration}], direction,
      to: @version,
      log: false,
      migration_lock: false
    )
  end

  defp insert_cr(project, number) do
    id = Ecto.UUID.generate()
    now = DateTime.utc_now()

    {1, _} =
      Repo.insert_all("change_requests", [
        %{
          id: Ecto.UUID.dump!(id),
          account_id: Ecto.UUID.dump!(project.account_id),
          project_id: Ecto.UUID.dump!(project.id),
          number: number,
          title: "t",
          source_branch: "b#{number}",
          target_branch: "main",
          state: "open",
          inserted_at: now,
          updated_at: now
        }
      ])

    id
  end

  defp insert_lease(project, change_request_id, release_reason) do
    id = Ecto.UUID.generate()
    now = DateTime.utc_now()

    {1, _} =
      Repo.insert_all("merge_leases", [
        %{
          id: Ecto.UUID.dump!(id),
          project_id: Ecto.UUID.dump!(project.id),
          change_request_id: Ecto.UUID.dump!(change_request_id),
          target_branch: "main",
          head: String.duplicate("a", 40),
          base: String.duplicate("b", 40),
          ttl_seconds: 600,
          state: "released",
          release_reason: release_reason,
          acquired_at: now,
          expires_at: now
        }
      ])

    id
  end

  defp reason(id) do
    %{rows: [[reason]]} =
      Repo.query!("SELECT release_reason FROM merge_leases WHERE id = $1", [Ecto.UUID.dump!(id)])

    reason
  end

  defp table?,
    do: Repo.query!("SELECT to_regclass('merge_resolutions')").rows != [[nil]]

  test "down turns needs_review into released, keeps other reasons and drops the table; up allows needs_review again" do
    project = project_fixture(account_fixture())
    review = insert_lease(project, insert_cr(project, 1), "needs_review")
    merged = insert_lease(project, insert_cr(project, 2), "merged")

    assert migrate(:down) == [@version]
    assert reason(review) == "released"
    assert reason(merged) == "merged"
    refute table?()

    assert migrate(:up) == [@version]
    assert table?()
    later = insert_lease(project, insert_cr(project, 3), "needs_review")
    assert reason(later) == "needs_review"
  end
end
