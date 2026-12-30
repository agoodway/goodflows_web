---
paths:
  - "app/lib/good_flows_web/controllers/api/v1/workflow_run_*.ex"
  - "app/lib/good_flows_web/controllers/api/v1/test_report_*.ex"
  - "app/lib/good_flows_web/plugs/workflow_run_body.ex"
  - "app/lib/good_flows_web/plugs/test_report_body.ex"
  - "app/lib/good_flows_web/plugs/body_parsers.ex"
  - "app/lib/good_flows_web/raw_body.ex"
  - "app/lib/good_flows_web/raw_body_headers.ex"
  - "app/lib/good_flows_web/test_report_admission.ex"
  - "app/lib/good_flows_web/schemas/workflow_run*.ex"
  - "app/lib/good_flows_web/schemas/test_report*.ex"
  - "app/lib/good_flows_web/schemas/run_test_list_response.ex"
  - "app/lib/good_flows_web/plugs/run_tests_read.ex"
  - "app/lib/good_flows_web/plugs/sentry_context.ex"
  - "app/lib/good_flows_web/endpoint.ex"
  - "app/lib/good_flows/admission.ex"
  - "app/lib/good_flows/json_document.ex"
  - "app/lib/good_flows/workflow_runs.ex"
  - "app/lib/good_flows/workflow_runs/**"
  - "app/lib/good_flows/test_reports.ex"
  - "app/lib/good_flows/test_reports/**"
  - "app/test/good_flows_web/controllers/api/v1/workflow_run_*_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/test_report_controller_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/run_tests_test.exs"
  - "app/test/good_flows_web/plugs/sentry_context_test.exs"
  - "app/test/good_flows/admission_test.exs"
  - "app/test/good_flows_web/plugs/workflow_run_body_test.exs"
  - "app/test/good_flows_web/plugs/test_report_body_test.exs"
  - "app/test/good_flows_web/workflow_run_*_test.exs"
  - "app/test/good_flows_web/test_report_*_test.exs"
  - "app/test/good_flows/workflow_runs*.exs"
  - "app/test/good_flows/workflow_runs/**"
  - "app/test/good_flows/test_reports*.exs"
  - "app/test/good_flows/test_reports/**"
  - "app/test/support/fixtures/workflow_runs/**"
  - "app/test/support/fixtures/goodflows_workflow_runs/**"
  - "app/test/support/fixtures/test_reports/**"
  - "app/test/support/fixtures/workflow_run_fixtures.ex"
  - "app/test/support/fixtures/test_report_fixtures.ex"
  - "goodflows/specs/workflow-run-storage/**"
  - "goodflows/specs/test-report-storage/**"
  - "goodflows/specs/test-timing-contract/**"
  - "scripts/e2e-cli-smoke.sh"
  - ".agents/skills/verify-goodflows/features/workflow-runs-api.md"
---

# Workflow runs API

An API client stores a project's workflow runs and test reports and reads the runs back through `/api/v1/projects/<slug>/workflow-runs` and `/api/v1/projects/<slug>/test-reports`: upload a run-history document, retry it safely, list runs newest first with filters and pages, read one run with its test reports, upload `test-timings/1` reports for a run's jobs, and list the tests in all of a run's reports to find slow, failed or retried ones. Uploads and the list of tests need a private key; a public key can read the runs, but does not see command text, errors or thread URLs. The MCP tool `list_run_tests` returns the same tests, see [Account MCP server](./mcp-server.md). `goodflows run` uploads each run itself when `goodflows.toml` has `[reporting]` with `history = true`. The same runs and reports are shown in the dashboard, see [Run history dashboard](./run-history-dashboard.md).

## Sub-features

- `workflow-runs-upload` stores a run-history document with `POST …/workflow-runs`: 201 with `data` holding only `id`, `run_id` and `duplicate: false`.
- `workflow-runs-retry` answers an exact retry (the same JSON, key order aside) with 200, the same `id` and `duplicate: true`, and any other body under a stored `run_id` with 409 `A different workflow run is already stored under this run identity`, without the stored id or document. The same `run_id` in another project is a separate run.
- `workflow-runs-validation` rejects a document that breaks the contract with 422 keyed by JSON path, such as `outcome: is invalid`, `body: has a duplicate key` or `body: is nested too deeply`, and never echoes the submitted value.
- `workflow-runs-body-limits` answers 415 `Content-Type must be application/json (charset utf-8)` or `Content-Encoding must be absent or identity`, 413 `Workflow run body exceeds the size limit` above 4 MiB (4,194,304 bytes), and 400 `Workflow run body is not valid JSON`, storing nothing.
- `workflow-runs-list` lists runs at `GET …/workflow-runs`, newest `started_at` first (ties by `run_id` descending), with `limit` (1 to 200, default 50) and `cursor` set to the previous page's `next_cursor`, which is null on the last page. Summaries carry `failed_jobs` but no `results` or `links`.
- `workflow-runs-filters` narrows the list by exact `workflow`, `environment`, `outcome`, `commit`, `branch`, `event` and `graph_sha256`, by `ticket` ignoring case, and by `thread_url`. An invalid filter, `limit` or `cursor` is 422 `is invalid` (or the `limit` range message) on that parameter.
- `workflow-runs-show` reads one run at `GET …/workflow-runs/<run_id>`: `run_id`, `inserted_at`, the stored `document`, and `test_reports` (the run's reports by `job` then `report_id`, without their contents). An unknown run, a run of another project, or an upper-case `run_id` is 404 `Not Found`.
- `workflow-runs-public-key` lets a `pk_` key list and show, with each result's `command` and `error`, each graph job's and step's `command` and condition `text`, and `links.threads` as null, while a `pk_` upload to either route is 403 `Forbidden - insufficient permissions`.
- `test-reports-upload` stores a `test-timings/1` report with `POST …/test-reports`: 201 with `id`, `report_id`, `status` (`complete` or `incomplete`) and `duplicate: false`; an exact retry is 200 with `duplicate: true`; another body under the same `workflow_run_id`, `job` and `report.report_id` is 409 `A different test report is already stored under this report identity`. A report may arrive before its run.
- `test-reports-validation` rejects an invalid report with 422 keyed by JSON path (`report.records[3].duration_us: must be a nonnegative integer`), a retired or unknown `format` with exactly `format: is invalid`, and a body `project` with `body: has an unknown field`.
- `test-reports-body-limits` answers the same 415 messages, 413 `Test report body exceeds the size limit` above 32 MiB (33,554,432 bytes), 400 `Test report body is not valid JSON`, and 422 `body: is nested too deeply` beyond 16 levels.
- `test-reports-admission` refuses an upload when too many test report uploads are in progress on the server or for the account: 503 `Too many test report uploads in progress; retry later` with `Retry-After: 1`, before the body is read.
- `run-tests-list` lists the tests of every report of a run at `GET …/workflow-runs/<run_id>/tests`: `data` with one row per `group`, `path`, `name` and `parameter_id` in each report (its last attempt, with every attempt in `attempts`), `next_cursor`, `counts` (`all`, `failed`, `passed`, `skipped`, `retried`) and `reports` (every report of the run, as in `test_reports`). A run without reports has empty `data` and `reports` and all counts `0`.
- `run-tests-filters` narrows the tests by `outcome` (`all`, `failed`, `passed`, `skipped` or `retried`; `failed` includes `errored`), exact `job`, and `search`, which ignores case and matches the group, path and name joined with ` › `. `sort` is `order` (default: job, report, run order) or `slowest` (longest first, null durations last). `counts` follow `job` and `search` but not `outcome`; `reports` follow no filter. An invalid value is 422 on that parameter with a message saying what is allowed.
- `run-tests-pages` pages the tests with `limit` (1 to 200, default 50) and `cursor`. A cursor of another run or another `sort` is 422 on `cursor`, and a report stored between two pages neither repeats nor skips a test of the earlier reports.
- `run-tests-access` answers a `pk_` or `ck_` key with 403 `This API key may not read tests; send a private key, which starts with sk_`, no key with 401, and an unknown run, a run of another project, an upper-case `run_id`, or a run that only a test report names with 404 `The project stores no workflow run with this run_id; list its runs with GET /api/v1/projects/<slug>/workflow-runs`.
- `run-tests-limits` answers 503 with `Retry-After: 1` (`Too many reads of tests are running, or the database did not answer in time; …`) to a read that is not done after 15 seconds, and at once to a third read of tests by one account or a fourth on the server while the others run.
- `workflow-runs-cli-upload` covers `goodflows run` with `[reporting]` `history = true` uploading the run, `goodflows reports upload <run dir>` replaying a spooled upload, and `goodflows history list` reading the list with `--branch` and `--event`.

## How to get to it (user POV)

- Send HTTP requests to `$GF_URL/api/v1/projects/<slug>/workflow-runs…` and `…/test-reports` with `Authorization: Bearer <key>` and, on uploads, `content-type: application/json`.
- Run `goodflows run` in a Git checkout whose `goodflows.toml` has `[reporting]` with `project` and `history = true`, with `GOODFLOWS_URL` and `GOODFLOWS_API_KEY` set.
- Browse the `Workflow runs` and `Test reports` endpoints in Swagger UI at `$GF_URL/api/v1/docs`.

## Driving it with control-goodflows

Preconditions:

- Baseline state.
- A private key created in the dashboard while it showed Acme Corp, as in [API keys](./api-keys.md), exported as `GF_API_KEY`, and a project made with `$C api runs-project POST /api/v1/projects '{"slug":"verify-runs"}'` (201). `F=app/test/support/fixtures` and `R=/api/v1/projects/verify-runs`.

- **Upload.** Run `$C api run-create POST $R/workflow-runs "$(cat $F/workflow_runs/full.json)"`. The result is HTTP 201 with `data` `{"id":…,"run_id":"44444444-4444-4444-8444-444444444444","duplicate":false}` and no document.
- **Exact retry.** Run the same request as `run-retry`. The result is HTTP 200 with the same `id` and `duplicate` `true`. `$C db "select count(*) from workflow_runs" workflow-runs-api/db-count.txt` prints `1`.
- **Conflict.** Run `$C api run-conflict POST $R/workflow-runs "$(jq -c '.outcome = "cancelled"' $F/workflow_runs/full.json)"`. The result is HTTP 409 `A different workflow run is already stored under this run identity`, and the body holds neither the stored `id` nor any `results`.
- **Validation.** `$C api run-invalid POST $R/workflow-runs "$(jq -c '.outcome = "failed"' $F/workflow_runs/minimal.json)"` returns 422 with `outcome: ["is invalid"]`. `$C api run-dup-key POST $R/workflow-runs '{"outcome":"passed","outcome":"failed"}'` returns 422 with `body: ["has a duplicate key"]`. `$C api run-deep POST $R/workflow-runs '[[[[[[[[[]]]]]]]]]'` returns 422 with exactly `{"errors":{"body":["is nested too deeply"]}}`. `$C api run-malformed POST $R/workflow-runs '{"workflow":'` returns 400 `Workflow run body is not valid JSON`. The run count stays `1`.
- **Body limits.** With curl, `curl -sS -H "authorization: Bearer $GF_API_KEY" -H 'content-type: text/plain' --data-binary @$F/workflow_runs/minimal.json $GF_URL$R/workflow-runs` returns 415 `Content-Type must be application/json (charset utf-8)`, and the same with `content-type: application/json` plus `content-encoding: gzip` returns 415 `Content-Encoding must be absent or identity`. Write 4,194,305 spaces to a file under `$GF_RUN_DIR` (`head -c 4194305 /dev/zero | tr '\0' ' '`) and post it as `application/json`: 413 `Workflow run body exceeds the size limit`.
- **More runs.** Upload `minimal.json`, `failed.json` and `cancelled-by-signal.json` the same way, each 201.
- **List and page.** `$C api runs-page1 GET "$R/workflow-runs?limit=2"` returns 200 with the run ids `44444444-…` then `33333333-…` (newest `started_at` first), a `next_cursor`, and `failed_jobs` `["test"]` on the failed run. Pass that cursor URL-encoded: `$C api runs-page2 GET "$R/workflow-runs?limit=2&cursor=<next_cursor>"` returns `22222222-…` then `11111111-…` and `next_cursor` null.
- **Filters.** `$C api runs-failed GET "$R/workflow-runs?outcome=failed"` returns only `33333333-3333-4333-8333-333333333333`. `?outcome=green`, `?commit=ABC`, `?limit=0` and `?cursor=nope` each return 422 with an error on that parameter.
- **Links filter.** Upload `jq -c '.run_id = "55555555-5555-4555-8555-555555555555" | .links = {"tickets":["GOO-291"]}' $F/workflow_runs/minimal.json` (201). `$C api runs-ticket GET "$R/workflow-runs?ticket=goo-291"` returns only that run, and its summary has no `links`.
- **Show.** `$C api run-show GET $R/workflow-runs/44444444-4444-4444-8444-444444444444` returns 200 whose `data.document` equals `full.json` and `data.test_reports` is `[]`. Upload `minimal.json` with `.run_id = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"`, then `$C api run-upper GET $R/workflow-runs/AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA` returns 404 `Not Found` (the `44444444-…` id has no hex letters, so upper-casing it changes nothing). `$C api run-missing GET $R/workflow-runs/00000000-0000-4000-8000-000000000000` also returns 404 `Not Found`.
- **Test report.** Run `$C api report-create POST $R/test-reports "$(jq -c '.workflow_run_id = "44444444-4444-4444-8444-444444444444"' $F/test_reports/complete.json)"`: 201 with `report_id` `report-1`, `status` `complete`, `duplicate` `false`. The same request as `report-retry` is 200 with the same `id` and `duplicate` `true`. With `.job_status = "failed"` added to the filter it is 409 `A different test report is already stored under this report identity`. Show the run again: `data.test_reports` has one entry for job `test` and `report-1`. Posting `incomplete.json` the same way returns 201 with `status` `incomplete`.
- **Report validation.** `jq -c '.format = "exunit-timings"' $F/test_reports/complete.json` returns 422 with exactly `{"errors":{"format":["is invalid"]}}`. `jq -c '.report.records[3].duration_us = -1'` returns 422 with `report.records[3].duration_us: ["must be a nonnegative integer"]`. `jq -c '.project = "verify-runs"'` returns 422 with `{"errors":{"body":["has an unknown field"]}}`. A `text/plain` content type returns 415, and malformed JSON returns 400 `Test report body is not valid JSON`.
- **Run tests.** Set `W=44444444-4444-4444-8444-444444444444 T=$R/workflow-runs/$W/tests`. The run already has `complete.json` and `incomplete.json`; post `failed.json` the same way (201, `report-2`). `$C api tests-slowest GET "$T?sort=slowest"` returns 200 with the names `handles input` (6300), `divides` (2000), `adds numbers` (1500), `adds` (1000), `first` (700), then `pending feature` and `chrome only` with `duration_us` null, `counts` `{"all":7,"failed":2,"passed":3,"retried":1,"skipped":2}`, and `reports` `report-1` and `report-2` `complete` and `report-3` `incomplete`. `$C api tests-empty GET $R/workflow-runs/11111111-1111-4111-8111-111111111111/tests` returns 200 with `data` and `reports` `[]` and every count `0`.
- **Test filters.** `$C api tests-failed GET "$T?outcome=failed"` returns `divides` and `first` with the same `counts`. `$C api tests-retried GET "$T?outcome=retried"` returns only `adds`, with `outcome` `passed`, `retried` true and `attempts` `failed` then `passed`. `$C api tests-search GET "$T?job=test&search=BETATEST%20%E2%80%BA%20parsing"` returns only `handles input`, with `counts.all` `1` and still three `reports`. `?outcome=flaky`, `?sort=fastest`, `?search=`, `?job=`, `?limit=0` and `?limit=201` each return 422 with an error on that parameter only.
- **Test pages.** `$C api tests-page1 GET "$T?sort=slowest&limit=2"` returns `handles input` and `divides` with a `next_cursor`. `$C api tests-page2 GET "$T?sort=slowest&limit=2&cursor=<next_cursor>"` returns `adds numbers` and `adds`. The same cursor without `sort=slowest`, or on the `11111111-…` run with it, returns 422 with `cursor: ["must be the next_cursor of a page of this run with this sort"]`.
- **Parameter sets.** Post a report whose `adds numbers` ran with two parameter ids to the `aaaaaaaa-…` run: `$C api report-params POST $R/test-reports "$(jq -c '.workflow_run_id = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa" | (.report.records[] | select(.name == "handles input")) |= (.group = "GC.AlphaTest" | .path = [] | .name = "adds numbers" | .meta.parameter_id = 2) | (.report.records[] | select(.name == "adds numbers" and .meta.parameter_id == null)) |= (.meta.parameter_id = 1)' $F/test_reports/complete.json)"` (201). `$C api tests-params GET "$R/workflow-runs/aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/tests?search=adds"` returns two rows, `parameter_id` `1` and `2`, each with one attempt and `retried` false.
- **Tests of no stored run.** Post `complete.json` unchanged (201; its run `67f7946d-136b-4608-ab01-e1f251a09754` is not stored). Reading `/tests` of that run, of `00000000-0000-4000-8000-000000000000` and of `AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA` each returns the 404 of `run-tests-access`. `curl -sS -w '\nHTTP %{http_code}\n' "$GF_URL$T"` without a key returns 401.
- **Blocked reads.** Lock the run's own database for 20 seconds in the background: `PGUSER=${PGUSER:-postgres} PGPASSWORD=${PGPASSWORD:-postgres} PGHOST=${PGHOST:-localhost} psql -d "$(. "$GF_RUN_DIR/instance.env"; echo "$GF_DB")" -c begin -c 'lock table test_reports in access exclusive mode' -c 'select pg_sleep(20)' &`. A second later start two reads in the background with `curl -sS -D - -o /dev/null -w '%{time_total}s\n' -H "authorization: Bearer $GF_API_KEY" "$GF_URL$T"`, and one more a second after them. The third returns 503 with `retry-after: 1` in well under a second, the first two the same after about 15 seconds. Once the lock ends, the same read returns 200. Save each output under `$GF_RUN_DIR/workflow-runs-api/`.
- **Public key.** Create a public key in the dashboard and export it as `GF_API_KEY`. `$C api pk-run-create POST $R/workflow-runs "$(cat $F/workflow_runs/minimal.json)"` and `$C api pk-report-create POST $R/test-reports "$(cat $F/test_reports/complete.json)"` each return 403 `Forbidden - insufficient permissions`. `$C api pk-list GET $R/workflow-runs` returns 200. `$C api pk-show GET $R/workflow-runs/33333333-3333-4333-8333-333333333333` returns the document with `results[0].command` and `results[0].error` null, while the private key's show of the same run has `mix test` and `exited with 1`. `$C api pk-tests GET $T` returns 403 `This API key may not read tests; send a private key, which starts with sk_`.
- **CLI upload.** Follow the scratch-checkout recipe in [Run history dashboard](./run-history-dashboard.md): `goodflows run` with `[reporting]` `project = "verify-runs"` and `history = true`, `GOODFLOWS_URL=$GF_URL` and the private `GOODFLOWS_API_KEY`. Its output ends with `run history for default uploaded`, and `$C api runs-after-cli GET "$R/workflow-runs?workflow=default"` lists the new run. `goodflows history list --branch <branch>` in that checkout lists the same run id.
- **Proof.** Keep every `api/run-*`, `api/runs-*`, `api/report-*`, `api/tests-*` and `api/pk-*` file, the curl status lines for 413 and 415 and for the blocked reads, and `$C db "select run_id, outcome from workflow_runs order by started_at desc" workflow-runs-api/db-runs.txt` plus `$C db "select report_id, job from test_reports" workflow-runs-api/db-reports.txt` at the end.

## Gotchas

- `$C api` always sends `content-type: application/json` and cannot send another content type, a `content-encoding` or a large file, so drive 413 and 415 with `curl` and record its status and body yourself.
- The `run_id` in the URL must be the lower-case canonical UUID. An upper-case id is 404, not a lookup, and the row id from `workflow_runs.id` is not a run id. Check it with a run id that has hex letters, such as `aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa`.
- A test report does not need its run to exist. It shows up under the run's `test_reports` once a run with that `run_id` is stored in the same project, whichever came first. Until then its tests are 404 on `…/tests`. That route is the only API read of a report's contents, and it leaves out a test that never finished; no route returns the stored report itself.
- `…/tests` rows are per report, so the same test in two reports is two rows. A name that ran several times in one report is one row unless its `parameter_id` differs.
- Unknown query parameters on `…/tests` are ignored, so a misspelled filter returns the unfiltered list, not a 422.
- The `test-reports-admission` 503 needs a second upload of the same account still in progress, and the default per-account cap is one upload at a time. Uploads of the fixtures finish too fast to overlap reliably, so report it as unreachable unless two large uploads were really in flight together. A storage failure is a different 503 (`The workflow run could not be stored; retry the same request`, or the test report equivalent), also with `Retry-After: 1`.
- A `pk_` upload is refused with 403 before the project slug is checked, and a missing key is 401 before the body is read, so a refused upload never reports body errors.
- Filters must match exactly, except `ticket` (any case) and `thread_url` (scheme and host lower-cased, an empty or 443 port dropped). Runs without a branch, CI event, tickets or threads never match those filters. An empty `?branch=` is 422, not an unfiltered list.
- A project holding workflow runs or test reports cannot be deleted (409), so use a dedicated project such as `verify-runs` and expect it to remain. See [Projects API](./projects-api.md).
- `goodflows run` keeps an upload it could not send under `.goodflows/reports/<run id>`; `goodflows reports upload .goodflows/reports/<run id>` resends it and prints `Run history: acknowledged`.
