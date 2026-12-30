---
format: goodflows-change/2
id: add-ci-health
size: small
door: one_way
capabilities: [ci-health]
depends_on: []
goals:
  - {id: G1, text: "An orchestrator finds a workflow's slow and flaky tests across recent runs in one call"}
  - {id: G2, text: "An orchestrator sees how test and job durations changed from the previous window"}
non_goals:
  - {id: N1, text: "A dashboard page for CI health"}
  - {id: N2, text: "Deciding what counts as a regression, or alerting on one"}
anti_goals:
  - {id: A1, text: "Durations from different environments mixed into one number"}
links:
  threads: ["https://ampcode.com/threads/T-9d3d0376-2522-44ba-a8e9-22a88257e164"]
decisions:
  - id: D1
    question: Which route and MCP tool, and what do they take?
    answer: "GET /api/v1/projects/:project/ci-health and the MCP tool get_ci_health, with workflow required and environment and branch optional. Results are split by environment"
    by: user
    why: "Accepted recommendation: timings from different workflows and machines are not comparable"
    rejected: []
  - id: D2
    question: May public keys read CI health?
    answer: No. A pk_ key gets 403
    by: user
    why: "Accepted recommendation: test names and file paths describe private code"
    rejected: [allow pk_ keys]
  - id: D3
    question: Which runs count?
    answer: Full runs from the last 7 days (days, up to 30), at most the newest 100, saying how many were used and whether the cap applied
    by: user
    why: "Accepted recommendation: goodflows-web had 59 full ci runs in 7 days, so the cap leaves room"
    rejected: []
  - id: D4
    question: How are slow tests ranked?
    answer: By median passing duration, with the number of runs beside each. 20 by default, up to 100
    by: user
    why: "Accepted recommendation: a median keeps one bad run from topping the list"
    rejected: []
  - id: D5
    question: When is a test flaky?
    answer: When it both failed and passed on the same commit, or passed on retry within a run. Runs with uncommitted changes do not count for the same-commit check
    by: user
    why: "Accepted recommendation: ExUnit does not retry tests by default, so retries alone would miss most flaky tests"
    rejected: [only tests that passed on retry]
  - id: D6
    question: How are slower jobs shown?
    answer: Each job's median duration for this window and the one before it, with no regressed label
    by: user
    why: "Accepted recommendation: the client sets its own threshold"
    rejected: [a regressed label with a server threshold]
  - id: D7
    question: Are test durations compared with the previous window too?
    answer: Yes. Each slow test also has its median and number of runs in the previous window
    by: user
    why: "tbrewer: \"compare test durations with the previous window too\""
    rejected: [test durations for the current window only]
  - id: D8
    question: How does the 100-run cap apply?
    answer: To each window on its own, across the environments that match
    by: agent
    why: One cap over both windows would let a busy week leave the previous window empty
    rejected: [one cap over both windows, one cap per environment]
  - id: D9
    question: What makes a test the same test in two runs?
    answer: "The same job, group, path, name and parameter_id, which the ExUnit reporter puts in the meta of a parameterized test. The partition does not count"
    by: agent
    why: "Tests move between partitions as a suite changes. ExUnit gives every parameter set the same name, so without parameter_id one set that always fails and one that always passes would look flaky"
    rejected: [include the partition, leave out parameter_id]
  - id: D10
    question: What is the duration of a job split into partitions?
    answer: In each run, its longest partition, when every partition is there and passed
    by: agent
    why: The slowest partition decides when the job is done
    rejected: [the sum of the partitions, one row per partition]
  - id: D11
    question: Is a summary of test durations stored?
    answer: No. Each read computes its answer from the stored runs and reports
    by: agent
    why: "In an orb, a query like it took 5.1 seconds over 200 synthetic reports of 4,000 tests, which is both windows at the cap. A stored summary would need a backfill and could disagree with the reports"
    rejected: [a table with one row per test and run]
  - id: D12
    question: How long may a read take?
    answer: At most 10 seconds at that size in an orb, where CI runs. Any read stops after 15 seconds with 503 and Retry-After, and so does one the database cannot answer
    by: agent
    why: 10 seconds is twice what the query took, and 15 is the default limit test report queries already have
    rejected: [no limit]
  - id: D14
    question: How many of these reads may run at once?
    answer: One per account and two in all on each server node. Another read gets 503 with Retry-After at once
    by: agent
    why: Each read can hold one of a node's 10 database connections for up to 15 seconds. Test report uploads have the same caps for the same reason
    rejected: [no cap, make the read wait]
  - id: D15
    question: Did a test pass or fail in a run that holds several results for it?
    answer: It failed when any of its reports ends in a failure, and passed otherwise. The same-commit check compares runs, not reports
    by: agent
    why: A job can run the same tests twice under different settings. A test that always fails in one and passes in the other is broken, not flaky
    rejected: [compare reports]
  - id: D13
    question: Do runs called by another workflow count?
    answer: Yes, for the workflow they ran
    by: agent
    why: Their durations are real, and a workflow that is only ever called would otherwise have no health
    rejected: [count only runs that no workflow called]
  - id: D16
    question: How large may an answer be?
    answer: "4 MiB of JSON for the rows of all lists together. A larger answer is 422 on limit, and over MCP the tool error for a result that is too large. Both say to lower limit or name one environment"
    by: user
    why: "Found while building: limit applies to each environment and a test's path can hold 128 KB, so one read of 100 environments returned 205 MB and used over 500 MB of the server's memory. 100 slow tests and 10 flaky ones with names of ordinary length take 37 KB. Asked whether such an answer may be refused this way, tbrewer answered \"1 yes\" on 2026-12-30"
    rejected: [no limit, cut the lists without saying so, one limit across all environments]
  - id: D17
    question: What do a bad key and a malformed project slug get?
    answer: 401 for a missing, expired or revoked key, and 422 on project for a slug that breaks the slug rule
    by: agent
    why: "Found while building: every other project route answers this way, and the requirement did not say so"
    rejected: []
  - id: D18
    question: What do the 15 seconds cover?
    answer: Reading CI health, not the key, token and project lookups before it. When the database cannot answer the MCP endpoint's token check, the request fails as it does for every tool
    by: agent
    why: "Found while building: the lookups run before the read starts and keep their own timeouts, as they do for a run's tests"
    rejected: [one deadline for the whole request]
  - id: D19
    question: What happens when these reads and other work could hold every database connection of a node?
    answer: "A production node refuses to boot unless its connection pool is larger than its caps on test report uploads, reads of a run's tests and CI health reads added together. The pool's size is the pool_size in DATABASE_URL, or POOL_SIZE when the URL has none"
    by: agent
    why: "Found while building: with a pool of 7 and the default caps, 2 uploads, 3 reads of a run's tests and 2 CI health reads leave no connection for any other request. Ecto uses the pool_size in the URL over POOL_SIZE"
    rejected: [boot and log a warning, check POOL_SIZE only]
left_to_builder:
  - How the numbers are computed, as long as whole reports are not loaded into the application and test names and file paths are not logged
  - The wording of errors, as long as each names the input or state at fault and what to do next. When a read ran out of time, that includes asking for fewer days, one environment or one branch
  - The MCP tool's description, as long as an agent can tell from it that the durations of tests are in microseconds and those of jobs in milliseconds, and that a window with few runs is weak evidence
  - How each requirement is tested, as long as breaking the behavior of any Must scenario fails an automated test. The 10-second target is the exception, and scenario 5 checks it
  - The order of slow tests that tie, and of flaky tests that tie on every key the requirement names, as long as two reads of the same data agree
  - Which end of a window is inclusive, as long as a run that starts on the boundary between the two windows counts in exactly one of them
---

## Why

tbrewer wants an orchestrator to find CI problems such as slow tests by itself. One run shows what was slow once. Finding a test that is always slow, sometimes fails, or is getting slower takes many runs.

## Context

GoodFlows stores each workflow run with a duration per job, and each test report with a duration and outcome per test. No query looks at more than one run's tests, and run lists leave out job durations, so today a client has to fetch every run to compare job durations, and cannot read test durations over the API at all.

`add-run-test-reads` lists the tests of one run, which is where a client goes next with the run id a flaky test names.

## Approaches

- One read that returns slow tests, flaky tests and jobs together, picked. A client asks one question about a workflow and gets the same set of runs behind every list.
- A read for each list. Each answer is smaller, but the lists could cover different runs, and the server reads the same reports more than once.
