---
format: goodflows-change/2
id: add-run-test-reads
size: small
door: one_way
capabilities: [test-report-storage]
depends_on: []
goals:
  - {id: G1, text: "An orchestrator finds the slow, failed and retried tests of one workflow run over the API or MCP"}
non_goals:
  - {id: N1, text: "Failure messages, which test reports do not hold"}
  - {id: N2, text: "Comparing tests between runs, which add-ci-health covers"}
  - {id: N3, text: "Changing how the dashboard groups the runs of a parameterized test"}
anti_goals:
  - {id: A1, text: "A cut-off test report read as the full result"}
links:
  threads: ["https://ampcode.com/threads/T-9d3d0376-2522-44ba-a8e9-22a88257e164"]
decisions:
  - id: D1
    question: Which route and MCP tool read the tests?
    answer: GET /api/v1/projects/:project/workflow-runs/:run_id/tests and the MCP tool list_run_tests, each covering every test report of the run
    by: user
    why: "Accepted recommendation: a client needs one call per run instead of one per report"
    rejected: []
  - id: D2
    question: Which inputs do they take?
    answer: "outcome (all, failed, passed, skipped, retried), job, search, sort (order, slowest), limit (1 to 200, default 50) and cursor"
    by: user
    why: "Accepted recommendation: these are the dashboard's options plus a job filter"
    rejected: []
  - id: D3
    question: What do they return?
    answer: Each test's job, partition, report id, group, path, name, file, line, outcome, duration and every attempt, plus totals per outcome and each report's complete or incomplete status
    by: user
    why: "Accepted recommendation: the status stops a client from treating a cut-off report as the full result"
    rejected: []
  - id: D4
    question: May public keys read tests?
    answer: No. A pk_ key gets 403
    by: user
    why: "Accepted recommendation: test names and file paths describe private code"
    rejected: [allow pk_ keys]
  - id: D5
    question: What is the shape of the response?
    answer: "data is the list of tests, next to next_cursor as on the other paged lists, with counts and reports beside them"
    by: agent
    why: Clients already page data and next_cursor on the other paged lists
    rejected: [nest tests, counts and reports under data]
  - id: D6
    question: What do the totals count?
    answer: Tests that match job and search, whatever outcome is asked for. A test that passed on retry counts under both passed and retried
    by: agent
    why: The dashboard counts this way, and a client sees from one page how many tests every other outcome has
    rejected: [count only the tests that match every filter]
  - id: D7
    question: What happens when reports are stored but their run is not?
    answer: 404, as when showing that run
    by: agent
    why: Reports can arrive before their run, and a client that got the run id from the run list never sees this
    rejected: [return the reports' tests without the run]
  - id: D8
    question: What happens when the read takes too long?
    answer: It stops after 15 seconds with 503 and Retry-After, and so does a read the database cannot answer. A run of 100,000 tests reads within 5 seconds
    by: agent
    why: "15 seconds is the default limit test report queries already have. In an orb, a query like it read 160,000 synthetic tests in 1.6 seconds"
    rejected: [no limit]
  - id: D9
    question: Is a parameterized test one test or one per parameter set?
    answer: "One per parameter set, told apart by the parameter_id that the ExUnit reporter puts in a test's meta. Rows carry it as parameter_id, null when there is none"
    by: agent
    why: "ExUnit gives every parameter set the same group, path and name. Grouped by those alone, a set that fails before another passes looks like a test that passed on retry, and the failure is hidden"
    rejected: ["group by name, as the dashboard does, and return each attempt's meta"]
  - id: D10
    question: Which job and search values are valid?
    answer: "job follows the name rule for jobs. search is 1 to 1,024 bytes without U+0000, matched as sent. A value that is empty or only whitespace is refused"
    by: agent
    why: The run list refuses blank filters too, and the server refuses a URL over 10,000 bytes, which a longer search can reach once it is percent-encoded
    rejected: [treat a blank value as no filter]
  - id: D11
    question: Where can a cursor be used?
    answer: Only with the run and sort it came from. With other filters, the list goes on from its position under them
    by: agent
    why: The run list treats its cursor as a position too, but in another run or sort the same position would skip tests without a sign
    rejected: [refuse a cursor sent with other filters]
  - id: D12
    question: What does the MCP tool do when a page is too large for one MCP message?
    answer: It returns a tool error that says to lower limit
    by: agent
    why: "MCP messages are capped at 1 MiB, and today a larger result ends the call with no answer at all"
    rejected: [shorten the page without saying so]
left_to_builder:
  - How the tests are read, as long as whole reports are not loaded into the application and test names and file paths are not logged
  - The wording of errors, as long as each names the input or state at fault and what to do next, such as naming a job when a read ran out of time
  - The MCP tool's description, as long as an agent can tell from it how to get the slowest tests and that an incomplete report may be missing tests
  - How each requirement is tested, as long as breaking the behavior of any Must scenario fails an automated test
---

## Why

tbrewer wants an orchestrator to find CI problems such as slow tests by itself. It can already find the slow job in a run, but not the tests that make the job slow.

## Context

GoodFlows stores each run's test reports with a duration and outcome per test. The dashboard lists one report's tests with filters, search and a slowest-first order. The API and MCP return only a summary of each report, and the upload route's documentation and the API overview say stored reports have no read API, which this change makes untrue.

## Approaches

- Read the tests of a whole run, picked. Partitioned jobs upload several reports, and a client asks about the run.
- Read the tests of one report, as the dashboard does. It is less work, but a client has to list the reports and merge their slowest tests itself.
