---
format: qa-scenarios/2
source: intent
change: "add-ci-health"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Slow tests and jobs against the previous window"
    priority: must
    covers:
      - capability: "ci-health"
        requirement: "CI health is readable over the API and MCP"
        implied: true
      - capability: "ci-health"
        requirement: "Slow tests are ranked by median passing duration"
        implied: true
      - capability: "ci-health"
        requirement: "Job durations are compared with the previous window"
        implied: true
  - id: 2
    name: "Flaky tests, and failures that are not flaky"
    priority: must
    covers:
      - capability: "ci-health"
        requirement: "Flaky tests are found within a commit or a run"
        implied: true
  - id: 3
    name: "Only matching full runs count, by environment"
    priority: must
    covers:
      - capability: "ci-health"
        requirement: "Two windows of full runs are compared"
        implied: true
      - capability: "ci-health"
        requirement: "Results are split by environment"
        implied: true
  - id: 4
    name: "Refuse other callers and bad inputs"
    priority: must
    covers:
      - capability: "ci-health"
        requirement: "CI health is readable over the API and MCP"
        implied: true
  - id: 5
    name: "A large read is quick and a blocked one gives up"
    priority: must
    covers:
      - capability: "ci-health"
        requirement: "A CI health read is bounded in time"
        implied: true
      - capability: "ci-health"
        requirement: "Concurrent CI health reads are capped"
        implied: true
---

# QA: add-ci-health

Run against the isolated server the verify skill launches, with the run's private key and a new project of Acme Corp for each scenario. Upload runs and test reports through the API, with start times set relative to now. Unless a step says otherwise, a run is a full, clean run of workflow `ci` in environment `orb` with a passed job `test`. Get an MCP token through the server's OAuth flow in the run's browser, and call tools with `curl` at Acme Corp's MCP endpoint.

## Scenarios

### 1. Slow tests and jobs against the previous window (Must)

1. Upload four runs from the last 7 days, each with one report for job `test`. Test `alpha` passes in 100, 200, 400 and 9,000 ms. Test `beta` passes in 500 ms in three of them and fails in 60,000 ms in the fourth, whose job `test` failed. The job takes 10, 20 and 60 seconds in the three runs where it passed, and 90 seconds where it failed.
2. Upload two runs from 10 days ago, in which `alpha` passes in 100 and 200 ms, `beta` is missing, and the job passes in 10 and 20 seconds.
3. Read CI health with `workflow=ci`.
   - Expect: `slow_tests` lists `beta` and then `alpha`. `beta` has median `500000` over 3 runs, a null previous median and 0 previous runs. `alpha` has median `300000` over 4 runs and previous median `150000` over 2.
   - Expect: `jobs` has `test` with median `20000` over 3 runs and previous median `15000` over 2.
4. Read with `limit=1`, then call `get_ci_health` over MCP with the same inputs.
   - Expect: `slow_tests` holds only `beta`, and `jobs` still holds `test`. The MCP result has the same `environments`.

### 2. Flaky tests, and failures that are not flaky (Must)

1. Upload runs from the last 7 days in which:
   - `mixed` fails in one run and passes in another, on the same commit
   - `retried` fails and then passes within one report
   - `fixed` fails on one commit and passes on the next
   - `local` fails in a run with uncommitted changes and passes in a clean run on the same commit
   - `elsewhere` fails in environment `orb` and passes in environment `mac`, on the same commit
   - `each` runs twice in every report under the same name: `failed` with `parameter_id` `111` in its `meta`, then `passed` with `222`
   - `suites` runs in two reports of every run, and always fails in one and passes in the other, in two runs on the same commit
2. Read CI health with `workflow=ci`.
   - Expect: For `orb`, `flaky_tests` holds exactly `mixed`, with `mixed_commits` 1 and `retried_runs` 0, and `retried`, with `mixed_commits` 0 and `retried_runs` 1. Each `last_run_id` is the run with the failure. For `mac` it is empty.

### 3. Only matching full runs count, by environment (Must)

1. Upload runs from the last 7 days: two in `orb` on branch `main`, one of them without a test report, one with no environment on branch `topic`, one in `orb` with scope `selected`, one in `orb` with no `execution`, and one of workflow `tooling`.
2. Read CI health with `workflow=ci`.
   - Expect: `current` has 3 runs and `capped` false. `environments` has `orb`, with 2 runs and 1 with test reports, and then null, with 1 run.
3. Read with `workflow=ci&branch=topic`, then with `workflow=ci&environment=orb`, then with `workflow=missing`.
   - Expect: Only the null environment, then only `orb`, then `200` with 0 runs and no environments.
4. Upload 101 more `ci` runs from the last 7 days and one from 10 days ago, then read with `workflow=ci`.
   - Expect: `current` has 100 runs and `capped` true. `previous` has 1 run and `capped` false.

### 4. Refuse other callers and bad inputs (Must)

1. Read CI health with a `pk_` key, then with no key.
   - Expect: `403`, then `401`.
2. With the private key, read without `workflow`, with `days=0`, with `days=31` and with `limit=101`.
   - Expect: `422` on `workflow`, `days`, `days` and `limit`.
3. Read a project the account does not have, then call `get_ci_health` for it.
   - Expect: `404`, then a tool error.

### 5. A large read is quick and a blocked one gives up (Must)

1. Store 100 full runs in each window, each with one report of 4,000 tests, writing them to the isolated database with `psql`, recorded as setup and not as proof, if uploads are too slow. Then read CI health.
   - Expect: `200` within 10 seconds, with 100 runs in each window.
2. Upload one more run in the current window that started after all the others, with a report in which a new test passes in 1 hour. Read again.
   - Expect: The new test is first in `slow_tests`, and `current.capped` is true.
3. In a database session, lock the table that holds test reports so that reads wait. Then read again, and send a second read while the first one waits.
   - Expect: The second read answers `503` with `Retry-After` within 1 second. The first answers `503` with `Retry-After`, no sooner than 14 and no later than 20 seconds after the request.
4. With the lock still held, call `get_ci_health` with the same inputs.
   - Expect: A tool error that says to try again, no sooner than 14 and no later than 20 seconds after the call.
5. Release the lock and read again.
   - Expect: `200`.
