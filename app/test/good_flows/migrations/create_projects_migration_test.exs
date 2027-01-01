defmodule GoodFlows.Migrations.CreateProjectsMigrationTest do
  # Migrates inside the sandbox transaction: the DDL takes exclusive locks on
  # `recipes` and `projects`, so this must not run alongside async tests, and
  # the sandbox rollback at the end restores the fully migrated schema even
  # when an assertion fails midway.
  use GoodFlows.DataCase, async: false

  import GoodFlows.AccountsFixtures
  import GoodFlows.CacheFixtures
  import GoodFlows.SpryFixtures

  alias Ecto.Migrator

  @version 20_261_101_190_000
  @migration GoodFlows.Repo.Migrations.CreateProjects

  # `test_reports` and `workflow_runs` reference `projects`, so both are
  # rolled back before `projects`. A composite foreign key makes `projects`
  # down fail while either table still exists.
  @reports_version 20_261_101_200_000
  @reports_migration GoodFlows.Repo.Migrations.CreateTestReports

  @runs_version 20_261_109_162_737
  @runs_migration GoodFlows.Repo.Migrations.CreateWorkflowRuns

  # Cache entries and cache-key columns also reference `projects`, so they
  # are rolled back (newest first) before `projects` and migrated up after.
  # Change request, review, event, merge lease, merge queue, question, code review, defect, stored change, webhook,
  # service account, release, deployment, specs snapshot and tag tables and the review policy
  # versions reference `projects` too (and the last index is on
  # `workflow_runs`), so they come first.
  @cache_migrations [
    {20_270_101_100_000, GoodFlows.Repo.Migrations.CreateServiceWebhooks,
     "create_service_webhooks"},
    {20_270_101_090_000, GoodFlows.Repo.Migrations.CreateServiceAccounts,
     "create_service_accounts"},
    {20_261_230_210_000, GoodFlows.Repo.Migrations.AddTypeToStoredChanges,
     "add_type_to_stored_changes"},
    {20_261_230_104_810, GoodFlows.Repo.Migrations.CreateCodeReviews, "create_code_reviews"},
    {20_261_229_230_000, GoodFlows.Repo.Migrations.CreateOrchestratorDecisions,
     "create_orchestrator_decisions"},
    {20_261_229_120_000, GoodFlows.Repo.Migrations.CreateMergeQueueEntries,
     "create_merge_queue_entries"},
    {20_261_227_145_947, GoodFlows.Repo.Migrations.AddExternalIdToDeployments,
     "add_external_id_to_deployments"},
    {20_261_211_214_952, GoodFlows.Repo.Migrations.IndexPublishedReleases,
     "index_published_releases"},
    {20_261_211_213_834, GoodFlows.Repo.Migrations.AddVisibilityAndMetadataToProjects,
     "add_visibility_and_metadata_to_projects"},
    {20_261_209_120_000, GoodFlows.Repo.Migrations.AddDoneAtToStoredChanges,
     "add_done_at_to_stored_changes"},
    {20_261_208_220_000, GoodFlows.Repo.Migrations.AddWorkFieldsToStoredChanges,
     "add_work_fields_to_stored_changes"},
    {20_261_208_210_434, GoodFlows.Repo.Migrations.CreateChangeTags, "create_change_tags"},
    {20_261_208_180_000, GoodFlows.Repo.Migrations.AddValidationToStoredChanges,
     "add_validation_to_stored_changes"},
    {20_261_208_170_000, GoodFlows.Repo.Migrations.CreateSpecsSnapshots,
     "create_specs_snapshots"},
    {20_261_208_160_000, GoodFlows.Repo.Migrations.CreateDeployments, "create_deployments"},
    {20_261_208_133_307, GoodFlows.Repo.Migrations.CreateReleases, "create_releases"},
    {20_261_208_100_000, GoodFlows.Repo.Migrations.AddStatesToStoredChanges,
     "add_states_to_stored_changes"},
    {20_261_204_130_000, GoodFlows.Repo.Migrations.AddMergedResolutionToChangeRequests,
     "add_merged_resolution_to_change_requests"},
    {20_261_204_111_334, GoodFlows.Repo.Migrations.CreateMergeResolutions,
     "create_merge_resolutions"},
    {20_261_130_190_000, GoodFlows.Repo.Migrations.CreateProjectWebhooks,
     "create_project_webhooks"},
    {20_261_128_095_019, GoodFlows.Repo.Migrations.CreateStoredChangeArtifacts,
     "create_stored_change_artifacts"},
    {20_261_127_175_802, GoodFlows.Repo.Migrations.CreateStoredChanges, "create_stored_changes"},
    {20_261_124_144_912, GoodFlows.Repo.Migrations.AddChangeRequestIterationHistory,
     "add_change_request_iteration_history"},
    {20_261_121_190_243, GoodFlows.Repo.Migrations.CreateDefects, "create_defects"},
    {20_261_121_190_241, GoodFlows.Repo.Migrations.AddParentToChangeRequests,
     "add_parent_to_change_requests"},
    {20_261_121_190_238, GoodFlows.Repo.Migrations.AddMergedWithoutLeaseToChangeRequests,
     "add_merged_without_lease_to_change_requests"},
    {20_261_121_190_236, GoodFlows.Repo.Migrations.CreateMergeLeases, "create_merge_leases"},
    {20_261_121_174_556, GoodFlows.Repo.Migrations.AddReviewToChangeRequestVerdicts,
     "add_review_to_change_request_verdicts"},
    {20_261_121_174_554, GoodFlows.Repo.Migrations.CreateReviewTasks, "create_review_tasks"},
    {20_261_121_174_552, GoodFlows.Repo.Migrations.CreateReviewAnswers, "create_review_answers"},
    {20_261_121_174_550, GoodFlows.Repo.Migrations.AddEventsDeletedThroughToProjects,
     "add_events_deleted_through_to_projects"},
    {20_261_121_174_548, GoodFlows.Repo.Migrations.CreateProjectEvents, "create_project_events"},
    {20_261_121_162_154, GoodFlows.Repo.Migrations.AddGradingToChangeRequestVerdicts,
     "add_grading_to_change_request_verdicts"},
    {20_261_121_162_152, GoodFlows.Repo.Migrations.CreateFeatureIndexVersions,
     "create_feature_index_versions"},
    {20_261_121_162_150, GoodFlows.Repo.Migrations.CreateVerifyRunArtifacts,
     "create_verify_run_artifacts"},
    {20_261_121_162_148, GoodFlows.Repo.Migrations.CreateVerifyRuns, "create_verify_runs"},
    {20_261_121_162_146, GoodFlows.Repo.Migrations.CreateScenarioSetDecisions,
     "create_scenario_set_decisions"},
    {20_261_121_162_145, GoodFlows.Repo.Migrations.CreateScenarioSetVersions,
     "create_scenario_set_versions"},
    {20_261_121_100_600, GoodFlows.Repo.Migrations.AddRequiredWorkflowIndexToWorkflowRuns,
     "add_required_workflow_index_to_workflow_runs"},
    {20_261_121_100_500, GoodFlows.Repo.Migrations.CreateChangeRequestVerdicts,
     "create_change_request_verdicts"},
    {20_261_121_100_400, GoodFlows.Repo.Migrations.CreateReviewPolicyVersions,
     "create_review_policy_versions"},
    {20_261_121_100_300, GoodFlows.Repo.Migrations.CreateChangeRequestClaims,
     "create_change_request_claims"},
    {20_261_121_100_200, GoodFlows.Repo.Migrations.CreateChangeRequestGitFacts,
     "create_change_request_git_facts"},
    {20_261_121_100_100, GoodFlows.Repo.Migrations.CreateChangeRequestEvents,
     "create_change_request_events"},
    {20_261_121_100_000, GoodFlows.Repo.Migrations.CreateChangeRequests,
     "create_change_requests"},
    {20_261_118_100_200, GoodFlows.Repo.Migrations.CreateCacheEntries, "create_cache_entries"},
    {20_261_118_100_100, GoodFlows.Repo.Migrations.AddCacheColumnsToApiKeys,
     "add_cache_columns_to_api_keys"},
    {20_261_118_100_000, GoodFlows.Repo.Migrations.AddDefaultBranchToProjects,
     "add_default_branch_to_projects"}
  ]

  setup_all do
    # `mix test` usually loaded them already through `ecto.migrate`;
    # compiling them again would only warn about redefining the modules.
    for {module, file} <-
          [
            {@migration, "#{@version}_create_projects.exs"},
            {@reports_migration, "#{@reports_version}_create_test_reports.exs"},
            {@runs_migration, "#{@runs_version}_create_workflow_runs.exs"}
          ] ++
            for(
              {version, module, name} <- @cache_migrations,
              do: {module, "#{version}_#{name}.exs"}
            ),
        not Code.ensure_loaded?(module) do
      Code.require_file(file, Migrator.migrations_path(Repo))
    end

    :ok
  end

  defp migrate(direction), do: migrate(@version, @migration, direction)

  # `migration_lock: false`: the lock would hold the shared sandbox
  # connection in this process while the migrator's task waits for it.
  defp migrate(version, migration, direction) do
    Migrator.run(Repo, [{version, migration}], direction,
      to: version,
      log: false,
      migration_lock: false
    )
  end

  defp migrated?, do: @version in Migrator.migrated_versions(Repo)

  defp recipe_columns do
    %{rows: rows} =
      Repo.query!(
        "SELECT column_name FROM information_schema.columns WHERE table_name = 'recipes'"
      )

    List.flatten(rows)
  end

  defp cache_key_rows do
    %{rows: [[count]]} =
      Repo.query!("SELECT count(*) FROM api_keys WHERE type IN ('cache_read','cache_write')")

    count
  end

  defp key_rows(account_user_id) do
    %{rows: [[count]]} =
      Repo.query!("SELECT count(*) FROM api_keys WHERE account_user_id = $1", [
        Ecto.UUID.dump!(account_user_id)
      ])

    count
  end

  defp table?(name) do
    %{rows: [[exists?]]} = Repo.query!("SELECT to_regclass($1) IS NOT NULL", [name])
    exists?
  end

  test "down and up round-trip; up refuses existing recipes" do
    assert migrated?()

    # `AddCacheColumnsToApiKeys` down deletes cache keys and keeps the rest.
    key_account = account_fixture()
    owner = account_user_fixture(key_account, user_fixture(), :owner)
    {_dashboard_key, _token} = api_key_fixture(owner, %{type: :private})
    cache_key_fixture(key_account, project_fixture(key_account))
    assert cache_key_rows() == 1

    for {version, module, _name} <- @cache_migrations do
      assert migrate(version, module, :down) == [version]

      if module == GoodFlows.Repo.Migrations.AddCacheColumnsToApiKeys do
        assert cache_key_rows() == 0
        assert key_rows(owner.id) == 1
      end
    end

    refute table?("cache_entries")
    refute table?("cache_object_deletions")
    assert migrate(@runs_version, @runs_migration, :down) == [@runs_version]
    refute table?("workflow_runs")
    assert migrate(@reports_version, @reports_migration, :down) == [@reports_version]
    refute table?("test_reports")
    assert migrate(:down) == [@version]
    refute migrated?()
    refute table?("projects")
    refute "project_id" in recipe_columns()

    account = account_fixture()

    Repo.query!(
      "INSERT INTO recipes (id, account_id, name, inserted_at, updated_at) " <>
        "VALUES (gen_random_uuid(), $1, 'demo', now(), now())",
      [Ecto.UUID.dump!(account.id)]
    )

    assert_raise Ecto.MigrationError, ~r/Delete or export the existing recipes/, fn ->
      migrate(:up)
    end

    refute migrated?()
    refute table?("projects")

    Repo.query!("DELETE FROM recipes")

    assert migrate(:up) == [@version]
    assert migrated?()
    assert table?("projects")
    assert "project_id" in recipe_columns()
    assert table?("recipes_account_id_index")
    refute table?("recipes_account_id_name_index")

    assert migrate(@reports_version, @reports_migration, :up) == [@reports_version]
    assert table?("test_reports")
    assert migrate(@runs_version, @runs_migration, :up) == [@runs_version]
    assert table?("workflow_runs")

    for {version, module, _name} <- Enum.reverse(@cache_migrations) do
      assert migrate(version, module, :up) == [version]
    end

    assert table?("cache_entries")
    assert table?("cache_object_deletions")
  end

  test "down refuses while two projects of an account share a recipe name" do
    account = account_fixture()
    recipe_fixture(project_fixture(account), %{"name" => "demo"})
    recipe_fixture(project_fixture(account), %{"name" => "demo"})

    assert_raise Ecto.MigrationError, ~r/Rename or delete the duplicates/, fn ->
      migrate(:down)
    end

    assert migrated?()
    assert table?("projects")
    assert "project_id" in recipe_columns()
  end
end
