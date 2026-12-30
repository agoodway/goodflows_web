## ADDED Requirements

### Requirement: CI health is readable over the API and MCP
Refs: D1, D2, G1
`GET /api/v1/projects/:project/ci-health` SHALL return the CI health of one workflow in `data` to an `sk_` key of the account, and SHALL answer a `pk_` or `ck_` key with `403`. It SHALL take `workflow` (required), `environment` and `branch` (exact matches, as on the run list), `days` (1 to 30, default 7) and `limit` (1 to 100, default 20). A missing `workflow` or a value that breaks its rule SHALL be `422` on that parameter, and unknown parameters SHALL be ignored. An unknown project SHALL be `404`. The MCP tool `get_ci_health` SHALL take `project` and the same parameters, need the scope `mcp:read`, and return what the route returns to an `sk_` key, with a tool error for an unknown project or an invalid parameter, and one that says to lower `limit` when the result is too large for one MCP message. The OpenAPI document SHALL describe the route.

### Requirement: Two windows of full runs are compared
Refs: D3, D8, D13, G2
The current window SHALL be the `days` days up to the request, and the previous window the same length of time right before it, by a run's `started_at`. Only runs of the workflow that match the filters and whose `execution.scope` is `full` SHALL count, whatever their outcome and including runs called by another workflow, and in each window at most the 100 newest, across all matching environments. `data` SHALL have `current` and `previous`, each with `from`, `to`, `runs` (the number that count) and `capped` (whether the cap left any out).

### Requirement: Results are split by environment
Refs: D1, D3, A1
`data.environments` SHALL have one entry for each environment with a counted run in the current window, ordered by name, with runs that have no environment under `environment` null, last. Each entry SHALL have `environment`, `current` and `previous`, each with its number of `runs` and `runs_with_test_reports`, and the lists `slow_tests`, `flaky_tests` and `jobs`, computed only from that environment's counted runs. With no counted run in the current window, `environments` SHALL be empty and the answer `200`.

### Requirement: Slow tests are ranked by median passing duration
Refs: D4, D7, D9, G1, G2
`slow_tests` SHALL list at most `limit` tests, highest `median_duration_us` first. A test SHALL be identified by `job`, `group`, `path`, `name` and `parameter_id` (the value under that key in the test's `meta`, or null), and each row SHALL have all five. Its median SHALL be taken over its last execution in each test report of the current window, counting only executions that passed and have a duration, and including those of incomplete reports. The median of an even number of values SHALL be the mean of the middle two, rounded to an integer. Each row SHALL also have `file` and `line` from the newest run counted for it, `runs` (the distinct runs with a duration in the median), and `previous_median_duration_us` and `previous_runs`, computed the same way over the previous window, null and `0` when the test has none there.

### Requirement: Flaky tests are found within a commit or a run
Refs: D5, D9, D15, G1
`flaky_tests` SHALL list at most `limit` tests of the current window that, in the same job, either failed in one run and passed in another on the same commit, or have a last execution in a report that `passed` after an earlier one in it `failed` or `errored`. A test failed in a run when its last execution in any of the run's reports for that job `failed` or `errored`, and passed in it when none did and at least one `passed`. A run whose source is dirty or that has no commit SHALL NOT count for the first check and SHALL count for the second. Each row SHALL have the test's `job`, `group`, `path`, `name` and `parameter_id`, its `file` and `line` in the run `last_run_id` names, `runs` (counted runs in which it passed or failed), `mixed_commits` (commits that meet the first check), `retried_runs` (runs that meet the second) and `last_run_id`, the newest run in which it failed or passed on retry. Rows SHALL be ordered by the sum of `mixed_commits` and `retried_runs`, highest first, then by the start of `last_run_id`, newest first.

### Requirement: Job durations are compared with the previous window
Refs: D6, D10, G2
`jobs` SHALL list every job with a duration in the current window, highest `median_duration_ms` first, whatever `limit` is. A job's duration in a run SHALL be its longest result's `duration_ms`, counted only when every result of that job in the run passed and executed and none of its partitions is missing. Each row SHALL have `name`, `median_duration_ms`, `runs`, `previous_median_duration_ms` and `previous_runs`, with the median and missing values as for slow tests. No row SHALL say whether a change in duration is a regression.

### Requirement: A CI health read is bounded in time
Refs: D11, D12
With 100 counted runs in each window, each with one test report of 4,000 tests, a read SHALL finish within 10 seconds in an orb. A read that is not done after 15 seconds, or that the database cannot answer, SHALL stop and answer `503` with `Retry-After`, and over MCP a tool error that says to try again. A run in a window, and its reports, SHALL count in the first read after they are stored.

### Requirement: Concurrent CI health reads are capped
Refs: D14
Each server node SHALL run at most one CI health read per account and two in all, counting the API and MCP together. A read over either cap SHALL be refused at once, without waiting, with `503` and `Retry-After`, and over MCP with a tool error that says to try again. A read SHALL stop counting when it ends, however it ends.
