---
format: qa-scenarios/2
source: intent
change: "store-test-report-summaries"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "A large read is fast once old reports are summarized"
    priority: must
    covers:
      - capability: "ci-health"
        requirement: "A CI health read is bounded in time"
        implied: true
      - capability: "ci-health"
        requirement: "A missing summary does not change CI health"
        implied: true
      - capability: "test-report-storage"
        requirement: "Reports without a summary can be summarized later"
        implied: true
  - id: 2
    name: "The same answer with and without summaries"
    priority: must
    covers:
      - capability: "ci-health"
        requirement: "A missing summary does not change CI health"
        implied: true
  - id: 3
    name: "The command survives a stop, a rerun and a damaged report"
    priority: must
    covers:
      - capability: "test-report-storage"
        requirement: "Reports without a summary can be summarized later"
        implied: true
  - id: 4
    name: "A report and its summary are stored together or not at all"
    priority: must
    covers:
      - capability: "test-report-storage"
        requirement: "A report is stored together with its summary"
        implied: true
  - id: 5
    name: "Uploads stay about as fast"
    priority: must
    covers:
      - capability: "test-report-storage"
        requirement: "A summary adds little to an upload"
        implied: true
  - id: 6
    name: "The largest reports get a summary too"
    priority: must
    covers:
      - capability: "test-report-storage"
        requirement: "A report is stored together with its summary"
        implied: true
      - capability: "test-report-storage"
        requirement: "Reports without a summary can be summarized later"
        implied: true
---

# QA: store-test-report-summaries

Run against the isolated servers the verify skill launches, with the run's private key and a new project of Acme Corp for each scenario. "Old code" is the merge base with main, launched with the skill's `--at`. "New code" is this change, launched on the old code's database with `--on-db` where a step says so. Upload runs and test reports through the API, with start times set relative to now. A run is a full, clean run of workflow `ci` in environment `orb` unless a step says otherwise. Run `backfill_report_summaries` against the isolated database, through its script in a built release or through the release task the script calls. Changing rows in the isolated database is setup, not proof. For the timed steps, run nothing else on the machine and record its load.

## Scenarios

### 1. A large read is fast once old reports are summarized (Must)

1. On old code, upload 100 runs in each window, each with one report of the same 4,000 tests, with names of ordinary length. Launch new code on that database and read CI health with `workflow=ci`.
   - Expect: `200` within 10 seconds, with 100 runs in each window. The database holds no summary.
2. Run the command.
   - Expect: Exit code `0`, and the database holds one summary for each of the 200 reports.
3. Read CI health again.
   - Expect: `200` within 3 seconds. `environments` equals the answer in step 1.

### 2. The same answer with and without summaries (Must)

1. On new code, upload runs in both windows whose reports hold: a test that passes in different times; one that fails and then passes within a report; one that fails in one run and passes in another on the same commit; one that runs twice under the same name with `parameter_id` `111` and `222`; a skipped test without a duration; a test whose file and line change between runs; and a test with quotes, a backslash and non-ASCII characters in its name, group and path. Give one run two reports for the same job, leave one report incomplete, and put one run in environment `mac`.
2. Read CI health with `workflow=ci`.
   - Expect: `slow_tests` and `flaky_tests` hold the values worked out by hand from the uploads.
3. Delete the summaries of half of the reports from the database and read again. Then delete the rest and read again.
   - Expect: Both answers have the same `environments` as step 2.
4. Upload one more run with a report and read again.
   - Expect: The new run counts, and the values are those worked out by hand.

### 3. The command survives a stop, a rerun and a damaged report (Must)

1. On old code, upload enough runs with reports of 4,000 tests that the command takes several seconds. Launch new code on that database, start the command and stop it part way. If it finishes first, delete the summaries and stop it sooner.
   - Expect: Some reports have a summary and some have none.
2. Start the command again, and upload a new report while it runs.
   - Expect: The upload answers `201`. The command exits `0`. Every report has exactly one summary, and those from step 1 are unchanged.
3. Run it once more.
   - Expect: Exit code `0`, and the summaries are unchanged.
4. Delete all summaries, then start the command twice at the same time.
   - Expect: Both exit `0`, and every report has exactly one summary.
5. Delete all summaries, and change one stored report in the database so that its list of records is a string. Run the command.
   - Expect: A non-zero exit code, and output with the id of that report. Every other report has a summary.
6. Read CI health for the window that holds that report.
   - Expect: An error answer, not `200`.
7. Search the command's output and the server's log for the name of an uploaded test.
   - Expect: Neither holds it.

### 4. A report and its summary are stored together or not at all (Must)

1. On new code, upload a run and its report.
   - Expect: `201`, and the database holds the report and one summary for it.
2. In a database session, lock the table that holds the summaries so that writes to it wait. Upload a second report.
   - Expect: `503` with `Retry-After`. The database does not hold the second report.
3. Release the lock and send the same report again, twice.
   - Expect: `201`, then `200` with `duplicate` true. The database holds the report once, with one summary.
4. Delete that summary from the database and send the same report again.
   - Expect: `200` with `duplicate` true, and the report still has no summary.
5. Delete the first report from the database.
   - Expect: Its summary is gone too.

### 5. Uploads stay about as fast (Must)

1. On old code and on new code, upload the same body with a report of 4,000 tests 20 times, with a new run id each time. Alternate between the two servers, and leave out the first upload to each.
   - Expect: Every upload answers `201`. The median time on new code is at most 150 ms above the median on old code.

### 6. The largest reports get a summary too (Must)

1. On new code, upload a report of 49,999 tests in 100,000 records and close to 32 MiB. Then upload one of about 100 tests whose names, groups and path entries have the greatest length the API accepts, with 32 path entries each.
   - Expect: `201` for both, and one summary for each.
2. Delete both summaries and run the command.
   - Expect: Exit code `0`, and one summary for each.
