---
format: goodflows-change/2
id: store-test-report-summaries
size: small
door: two_way
capabilities: [ci-health, test-report-storage]
depends_on: []
goals:
  - {id: G1, text: "An orchestrator gets the CI health of a busy workflow in 3 seconds, with the same answer as before"}
  - {id: G2, text: "Uploading a test report stays about as fast as it is"}
non_goals:
  - {id: N1, text: "Using summaries for the tests of one run, in list_run_tests, its route or the dashboard"}
  - {id: N2, text: "Changing the route, the MCP tool, their answers, or how many reads may run at once"}
anti_goals:
  - {id: A1, text: "A CI health answer that is wrong or incomplete because a summary is missing"}
links:
  threads: ["https://ampcode.com/threads/T-9d3d0376-2522-44ba-a8e9-22a88257e164"]
decisions:
  - id: D1
    question: Where do the summaries live, and does one depend on another?
    answer: Each report has its own summary, which holds everything CI health needs from that report, test names included. Test names and file paths are stored a second time
    by: user
    why: "Accepted recommendation, by number: with a simple shared list of test names, two uploads with the same new tests raced, and one of them ended without a summary in 3 of 3 tries. Summaries took 11 MB beside 47 MB of reports"
    rejected: [a shared list of test names, a background job after the upload]
  - id: D2
    question: How fast is a read?
    answer: At most 3 seconds in an orb for 100 runs in each window with one report each of the same 4,000 tests, when every report has a summary. The limit of 10 seconds stays for reads where summaries are missing
    by: user
    why: "Accepted recommendation: a prototype took 1.7 s with every summary and 3.6 s with 60 of 200 missing"
    rejected: []
  - id: D3
    question: How much slower may an upload get?
    answer: At most 150 ms for a report of 4,000 tests in an orb
    by: user
    why: "Accepted recommendation: prototypes added 56 to 74 ms to an upload of about 760 ms"
    rejected: []
  - id: D4
    question: What happens when the summary cannot be stored?
    answer: The report is not stored either, and the upload answers as it does today when a report cannot be stored, which is 503 with Retry-After for a database that is unavailable or too slow
    by: user
    why: "Accepted recommendation, by number: publishers already retry the same body after a 503"
    rejected: [store the report without its summary]
  - id: D5
    question: How do reports that are already stored get a summary?
    answer: An operator runs a command once after the deploy. It is safe to run again
    by: user
    why: "Accepted recommendation, by number: bin/backfill_workflow_runs works the same way"
    rejected: [fill them in the migration, have the server fill them on its own]
  - id: D6
    question: What does CI health do with a report that has no summary?
    answer: It reads the report itself, so the answer is the same
    by: user
    why: "tbrewer chose approach A \"with the fallback for missing summaries\""
    rejected: [leave the report out, refuse the read until every report has one]
  - id: D7
    question: What is the command called?
    answer: backfill_report_summaries, beside backfill_workflow_runs in the release
    by: agent
    why: It follows the name of the command operators already have
    rejected: []
  - id: D8
    question: What does the command do with a report it cannot summarize?
    answer: It names the report, goes on with the others, and exits non-zero at the end
    by: agent
    why: One damaged report must not keep the rest slow, and the operator must learn of it
    rejected: [stop at the first one, skip it without an error]
  - id: D9
    question: Does an exact retry of an upload add a summary the stored report lacks?
    answer: No. Only the command does
    by: agent
    why: A retry stores nothing today, and CI health does not need it to
    rejected: [add it on a retry]
  - id: D10
    question: What does CI health do with a damaged report that has no summary?
    answer: The read fails, as it does today
    by: agent
    why: An answer that silently leaves a report out would be wrong, and the command tells the operator which report it is
    rejected: [skip the report]
  - id: D11
    question: How is a summary replaced that is wrong, or that a later release can no longer use?
    answer: It is deleted. A read then uses the report, and the command stores a new summary. A later change to what summaries hold deletes the old ones
    by: agent
    why: It needs nothing beyond the fallback and the command. Reports never change, so no other cause makes a summary outdated
    rejected: [a version on each summary, a command option that rebuilds all of them]
  - id: D12
    question: Does storing the summary share the report's time limit?
    answer: No. It has its own limit of the same length, 15 seconds by default
    by: agent
    why: With one shared limit, a large report that is only just stored in time today would get 503 on every retry. The cost is that a slow upload can hold its slot and connection for up to twice as long
    rejected: [one limit for both]
left_to_builder:
  - How summaries are laid out in the database, and whether Postgres or the application computes them
  - The size of the command's batches
  - The wording of the command's output and errors, as long as each error names the report or state at fault and what to do next, and the output never holds a test name or file path
  - How each requirement is tested, as long as breaking the behavior of any Must scenario fails an automated test. The time targets are the exception, and scenarios 1 and 5 check them
---

## Why

CI health takes 4 to 6 seconds for a workflow with 100 runs of 4,000 tests in each window, and holds a database connection for all of it. tbrewer asked for the endpoint to stop being that heavy.

## Context

Every read unpacks the full JSON of every test report of up to 200 runs inside Postgres. A query that still unpacks them cannot go below 1.5 to 2 seconds, and more memory for the query did not help.

The archived change add-ci-health decided to store no summary, because it would need a backfill and could disagree with the reports. This change reverses that. Reports are immutable, so a summary stored with its report stays right.

Reports have no update, delete or retention API. They go away only with their account.

Migrations run while the previous version still serves, so that version stores reports without a summary until the deploy is done. After a rollback, the older version does the same, so the command needs another run once the new version is back.

## Approaches

Times are from an orb with synthetic data: 200 reports of 4,000 tests for a read, and one report of 4,000 tests for an upload.

- A self-contained summary with each report, picked. A read took 1.7 s and an upload 56 to 74 ms more. Uploads stay independent of each other.
- A summary that points to a shared list of test names. A read took 1.0 s and an upload about 94 ms more. Uploads of the same new tests need locks or retries to be safe.
- A background job that writes the summary after the upload. Uploads stay as fast as they are, but the newest reports are the slowest to read, and the job can lag or fail.
