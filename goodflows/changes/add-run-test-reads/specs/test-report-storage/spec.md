## ADDED Requirements

### Requirement: A run's tests are readable over the API and MCP
Refs: D1, D4, D7, D12, G1
`GET /api/v1/projects/:project/workflow-runs/:run_id/tests` SHALL return the tests of every test report stored for that run in that project to an `sk_` key of the account, and SHALL answer a `pk_` or `ck_` key with `403`. The MCP tool `list_run_tests` SHALL take `project`, `run_id` and the route's query parameters, need the scope `mcp:read`, and return what the route returns to an `sk_` key, or, when that is too large for one MCP message, a tool error that says to lower `limit`. An unknown project or run, a run of another project or account, a run that is not stored even though reports name it, and a `run_id` that is not a lowercase canonical UUID SHALL be `404`, and a tool error over MCP. A stored run without test reports SHALL return empty `data` and `reports`. A project slug that breaks the slug rule SHALL be `422` on `project`, as on other project routes. The OpenAPI document SHALL describe the route and SHALL NOT say that stored reports cannot be read.

### Requirement: Each test of a report is one row
Refs: D3, D5, D9, G1
`data` SHALL hold one row per distinct `group`, `path`, `name` and `parameter_id` in each report that has at least one `test_finished`. A row SHALL have `job`, `partition`, `report_id`, `group`, `path`, `name`, `parameter_id`, `file`, `line`, `outcome`, `duration_us`, `retried` and `attempts`. `outcome`, `duration_us`, `file` and `line` SHALL be those of the test's last `test_finished` in the report. `retried` SHALL be true when that outcome is `passed` and an earlier one was `failed` or `errored`. `attempts` SHALL list the `outcome` and `duration_us` of every `test_finished` of the test, oldest first. `parameter_id` SHALL be the value under that key in the `meta` of the test's `test_finished`, or null when there is none. Values SHALL be as stored, including nulls.

### Requirement: Tests can be filtered and sorted
Refs: D2, D10, G1
The read SHALL accept `outcome`, `job`, `search` and `sort`, combining filters with AND. `outcome` SHALL be `all` (the default), `failed` (a last outcome of `failed` or `errored`), `passed`, `skipped` or `retried`. `job` SHALL be a valid job name and match exactly. `search` SHALL be 1 to 1,024 bytes without U+0000 and keep tests whose group, path and name, joined in that order with ` › `, contain it, ignoring case. `sort` SHALL be `order` (the default: by `job`, then `report_id`, then the test's first `test_finished` in the report) or `slowest` (by `duration_us`, longest first and nulls last, with ties in `order`). A value that breaks its rule, or that is empty or only whitespace, SHALL be `422` on that parameter, and unknown parameters SHALL be ignored.

### Requirement: Tests are paged
Refs: D2, D5, D11
A page SHALL hold at most `limit` tests (1 to 200, default 50), with `next_cursor` beside `data`, null on the last page. Following `next_cursor` with the same filters and sort SHALL return every matching test once, and a report stored between two pages SHALL NOT make a later page repeat or skip a test of the reports stored before it. A `limit` that is not an integer in its range, and a `cursor` that is malformed or came from another run, SHALL be `422` on that parameter. A cursor sent with other filters SHALL go on from its position under them. A cursor sent with another `sort` than the one it came from SHALL be `422` on `cursor`.

### Requirement: Totals and report status come with every page
Refs: D3, D5, D6, A1
Beside `data`, every page SHALL have `counts` and `reports`. `counts` SHALL have the number of tests under each `outcome` value (`all`, `failed`, `passed`, `skipped`, `retried`) that match `job` and `search`, whatever `outcome` asks for. `reports` SHALL list every report of the run, whatever the filters, with the fields and order of `test_reports` in the run's show response, including its `complete` or `incomplete` `status`.

### Requirement: A read of tests ends within 15 seconds
Refs: D8
A read of a run whose reports hold 100,000 tests in all SHALL finish within 5 seconds. A read that is not done after 15 seconds, or that the database cannot answer, SHALL stop and answer `503` with `Retry-After`, and over MCP a tool error that says to try again.
