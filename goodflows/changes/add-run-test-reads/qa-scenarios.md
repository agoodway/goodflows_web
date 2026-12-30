---
format: qa-scenarios/2
source: intent
change: "add-run-test-reads"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Find the slowest tests across a run's reports"
    priority: must
    covers:
      - capability: "test-report-storage"
        requirement: "A run's tests are readable over the API and MCP"
        implied: true
      - capability: "test-report-storage"
        requirement: "Each test of a report is one row"
        implied: true
      - capability: "test-report-storage"
        requirement: "Tests can be filtered and sorted"
        implied: true
  - id: 2
    name: "Find failed and retried tests"
    priority: must
    covers:
      - capability: "test-report-storage"
        requirement: "Each test of a report is one row"
        implied: true
      - capability: "test-report-storage"
        requirement: "Tests can be filtered and sorted"
        implied: true
      - capability: "test-report-storage"
        requirement: "Totals and report status come with every page"
        implied: true
  - id: 3
    name: "Page through a run's tests"
    priority: must
    covers:
      - capability: "test-report-storage"
        requirement: "Tests are paged"
        implied: true
  - id: 4
    name: "Refuse other callers and unknown runs"
    priority: must
    covers:
      - capability: "test-report-storage"
        requirement: "A run's tests are readable over the API and MCP"
        implied: true
  - id: 5
    name: "Tell parameter sets apart"
    priority: must
    covers:
      - capability: "test-report-storage"
        requirement: "Each test of a report is one row"
        implied: true
  - id: 6
    name: "A large read is quick and a blocked one gives up"
    priority: must
    covers:
      - capability: "test-report-storage"
        requirement: "A read of tests ends within 15 seconds"
        implied: true
---

# QA: add-run-test-reads

Run against the isolated server the verify skill launches, with a project `web` of Acme Corp and the run's private key. Upload one workflow run with a passed job `unit` and a failed job `browser`, then these test reports for it:

- `unit`, partition `1`, complete: `alpha` passed in 100 ms, `beta` passed in 900 ms, `gamma` skipped with no duration.
- `unit`, partition `2`, complete: `delta` failed in 50 ms and then passed in 300 ms.
- `browser`, incomplete: `epsilon` errored in 2,000 ms, and `alpha`, in the same group as above, passed in 400 ms.

Get an MCP token through the server's OAuth flow in the run's browser, and call tools with `curl` at Acme Corp's MCP endpoint.

## Scenarios

### 1. Find the slowest tests across a run's reports (Must)

1. Read the run's tests with `sort=slowest`.
   - Expect: `200`. `data` lists `epsilon`, `beta`, `alpha` of `browser`, `delta`, `alpha` of `unit`, then `gamma` with `duration_us` null. Each row names its job, partition and report.
2. Call `list_run_tests` over MCP with the same run and `sort`.
   - Expect: The same `data`, `counts`, `reports` and `next_cursor` as step 1.
3. Read with `sort=slowest&job=unit&search=ALPHA`.
   - Expect: One row, `alpha` of `unit`, with `duration_us` `100000`.
4. Read the tests of a stored run that has no test reports.
   - Expect: `200` with `data` and `reports` empty and every count `0`.

### 2. Find failed and retried tests (Must)

1. Read the run's tests with `outcome=failed`.
   - Expect: One row, `epsilon`. `counts` has `all` 6, `failed` 1, `passed` 4, `skipped` 1 and `retried` 1. `reports` lists all three reports, with `browser` `incomplete`.
2. Read with `outcome=retried`.
   - Expect: One row, `delta`, with `outcome` `passed`, `duration_us` `300000`, `retried` true, and two attempts: `failed` with `50000`, then `passed` with `300000`.
3. Read with `outcome=flaky`, with `sort=fastest`, and with `search` empty.
   - Expect: `422` on `outcome`, on `sort` and on `search`.

### 3. Page through a run's tests (Must)

1. Read with `sort=slowest&limit=2`.
   - Expect: `epsilon` and `beta`, and a `next_cursor`.
2. Upload a fourth complete report for the run, in which `zeta` passed in 5,000 ms. Then follow `next_cursor` to the last page with the same `sort` and `limit`.
   - Expect: The remaining four tests of the first three reports, each once and in order, then `next_cursor` null. `epsilon` and `beta` do not come back.
3. Send the first page's cursor with `sort=order`, then for another stored run with `sort=slowest`, then read with `limit=0` and `limit=201`.
   - Expect: `422` on `cursor` twice, then `422` on `limit` twice.

### 4. Refuse other callers and unknown runs (Must)

1. Read the run's tests with a `pk_` key, then with no key.
   - Expect: `403`, then `401`, neither with a test name.
2. With the private key, read the tests of the run under another project of the account, of the run id in upper case, and of a run id that only a test report names.
   - Expect: `404` each time.
3. Call `list_run_tests` with that last run id.
   - Expect: A tool error, with no test names.
4. Upload a run with a report of 200 tests whose names are 4,096 bytes long. Call `list_run_tests` for it with `limit` 200, then with `limit` 10.
   - Expect: A tool error that says to lower `limit`, then 10 tests.

### 5. Tell parameter sets apart (Must)

1. Upload another run with one complete report in which a test runs twice under the same group, path and name: first `failed` with `parameter_id` `111` in its `meta`, then `passed` with `222`. Read its tests.
   - Expect: Two rows, one `failed` with `parameter_id` `111` and one `passed` with `222`. Both have `retried` false and one attempt, and `counts` has `failed` 1 and `retried` 0.

### 6. A large read is quick and a blocked one gives up (Must)

1. Store a run with 25 reports of 4,000 tests each, writing them with `psql`, recorded as setup and not as proof, if uploads are too slow. Read its tests with `sort=slowest`.
   - Expect: `200` within 5 seconds, with `counts` `all` 100,000.
2. In a database session, lock the table that holds test reports so that reads wait. Then read the run's tests over the API, and call `list_run_tests` for the run.
   - Expect: The API answers `503` with `Retry-After`, no sooner than 14 and no later than 20 seconds after the request. The tool call ends in the same time with a tool error that says to try again.
3. Release the lock and read again.
   - Expect: `200` with the run's tests.
