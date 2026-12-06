---
paths:
  - "app/lib/good_flows_web/live/workflow_run_live/**"
  - "app/lib/good_flows_web/live/test_report_live/**"
  - "app/lib/good_flows_web/components/workflow_run_components.ex"
  - "app/lib/good_flows_web/live/project_live/show.ex"
  - "app/test/good_flows_web/live/workflow_run_live/**"
  - "app/test/good_flows_web/live/test_report_live/**"
  - ".agents/skills/verify-goodflows/features/run-history-dashboard.md"
  - "goodflows/specs/run-history-dashboard/**"
---

# Run history dashboard

A member reads a project's workflow runs in the dashboard: the run list with its filters, one run with its summary, jobs and test reports, and one test report with its tests and groups. The pages only read; runs and reports arrive through the API.

## Sub-features

- `runs-list` lists the project's runs at `/dashboard/accounts/<account-slug>/projects/<slug>/runs` (`#runs`), with filter links for workflow, branch and commit on each row, a filter bar that also offers environment, outcome, CI event and ticket, and the matching API query (`#api-query-url`).
- `runs-detail` shows one run at `…/runs/<run_id>`: workflow (`#run-workflow`), outcome (`#run-outcome`), the summary panel (`#summary-panel`), the jobs (`#jobs`), failed tests (`#failed-tests-panel`) and test reports (`#reports-panel`).
- `runs-report` shows one test report at `…/runs/<run_id>/reports/<id>`: job and status (`#report-job`, `#report-job-status`), summary counts (`#summary-counts`), the tests (`#tests`) and groups (`#groups`).
- `runs-not-found` sends a run or report id that is not a lowercase UUID of this project back to the run list (`Run not found`) or the run (`Test report not found`).

## How to get to it (user POV)

- On a project's overview (`/dashboard/accounts/<account-slug>/projects/<slug>`), the Runs card's `All runs` link (`#runs-link`) or a row under `#recent-runs`.
- Open `/dashboard/accounts/<account-slug>/projects/<slug>/runs` directly, then a run, then a report in its `Test reports` panel.

## Driving it with control-goodflows

Preconditions:

- Baseline state, `$C login` succeeded, and the run's `verify-cli` key exported as `GF_API_KEY` from `$GF_RUN_DIR/cli.env`, or a private key created in the dashboard while it showed Acme Corp, as in [API keys](./api-keys.md).
- A project `web` and a workflow run uploaded to it by `goodflows run` with `[reporting]` `history = true` from a scratch checkout, as in [Change requests API](./change-requests-api.md) (with `$GF_RUN_DIR/cli.env` sourced). Its output ends with `run history for default uploaded`.

- **List.** Run `$C browser open "$GF_URL/dashboard/accounts/acme-corp/projects/web/runs"`. The `h1` reads `Workflow runs`, `#runs` has one row, and every row and filter link starts with `/dashboard/accounts/acme-corp/projects/web/runs`. Read the run id from the row's link.
- **Detail.** Open the row's link. The `h1` names the workflow and outcome (`default`, `PASSED`), `#run-id` shows the run id, and `#no-reports` reads `No test report was uploaded for this run.`
- **Test report.** Post a `test-timings/1` document for the run: take `app/test/support/fixtures/test_reports/failed.json`, set `workflow_run_id` to the run id with `jq`, and run `$C api report POST /api/v1/projects/web/test-reports "$(cat report.json)"`, which returns 201. Reload the run: `#reports-panel` links the report to `…/runs/<run_id>/reports/<id>`, and `#failed-tests-panel` lists the failed test. Open the link: `#report-job` reads `test`, `#report-job-status` reads failed, and `#tests` lists only the failed and errored tests (every test when none failed).
- **Not found.** Open `…/runs/<run_id in upper case>`: it lands on the run list with `$C browser get text '#flash-error'` reading `Run not found`. Open `…/runs/<run_id>/reports/00000000-0000-0000-0000-000000000000`: it lands on the run with `Test report not found`.
- **Proof.** Keep a screenshot of each page, the `api/report.*` files, and the list of `href`s on each page.

## Gotchas

- The run id on the dashboard is the run's `run_id`, not the `workflow_runs.id` row id. `$C db "select id from workflow_runs"` gives the row id, which the run page refuses with `Run not found`.
- With no filter applied, a run called by another run of the project folds under its caller in the list.
- The run list reloads on its own shortly after a new run is stored. A stored run and report never change, so the run and report pages do not refresh; reload the run to see a report posted after the page opened.
