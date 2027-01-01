Mimic.copy(Sprites)
Mimic.copy(GoodFlows.Spry.Sprites)
Mimic.copy(PgFlow)
Mimic.copy(GoodFlows.Spry)
Mimic.copy(GoodFlows.Spry.Executions)
Mimic.copy(GoodFlows.Spry.Run)
Mimic.copy(GoodFlows.TestReports.Store)
Mimic.copy(GoodFlows.WorkflowRuns.Store)
Mimic.copy(PgFlow.Runs)
Mimic.copy(GoodFlows.Webhooks.Address)
Mimic.copy(Req)
Mimic.copy(GoodFlows.FeatureIndex)
Mimic.copy(GoodFlowsWeb.ScenarioMarkdown)

{:ok, _pid} = GoodFlows.Caches.ObjectStore.Fake.start_link()

# :slow tests run in `mix precommit` (`mix test --include slow`).
# :performance runs separately, even when :slow is included.
# LiveView's assert_patch and render_async wait this long too; the default
# 100 ms is too short when CI runs other jobs beside the tests.
ExUnit.start(exclude: [:slow, :performance], assert_receive_timeout: 5_000)
Goodflows.ExUnitReporter.configure()
Ecto.Adapters.SQL.Sandbox.mode(GoodFlows.Repo, :manual)
