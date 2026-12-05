---
paths:
  - "app/lib/good_flows/calibration.ex"
  - "app/lib/good_flows/calibration/**"
  - "app/lib/good_flows_web/controllers/api/v1/defect_*.ex"
  - "app/lib/good_flows_web/controllers/api/v1/calibration_controller.ex"
  - "app/lib/good_flows_web/schemas/defect*.ex"
  - "app/lib/good_flows_web/schemas/calibration_*.ex"
  - "app/priv/repo/migrations/*_create_defects.exs"
  - "app/test/good_flows/calibration_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/calibration_controller_test.exs"
  - "app/lib/good_flows_web/router.ex"
  - "app/lib/good_flows_web/controllers/fallback_controller.ex"
  - "app/lib/good_flows_web/plugs/json_body.ex"
  - "goodflows/specs/review-calibration/**"
  - ".agents/skills/verify-goodflows/features/defects-calibration-api.md"
---

# Defects and calibration API

An agent records a defect found after a merge, naming either the change request that shipped it or a commit, with `goodflows cr defect` or `POST /api/v1/projects/<slug>/defects`. A commit is attributed once, when it is recorded, to the earliest merged change request whose merged commit is that SHA or whose merged head's Git facts list it, else it is stored unattributed. Anyone with a project key lists the defects newest first and reads the calibration report: the change requests merged in a window, by lane (`auto`, `reviewed`, `bypass`), policy version, rule and policy path glob, with the defects attributed to them. Recording a defect and reading the report never change the review policy or a verdict.

## Sub-features

- `defects-record-cr` records a defect by change request number with `201`, `attribution` `change_request` and `commit` null; `severity` and `ticket` are optional and come back null when left out.
- `defects-record-commit` records a defect by a 40- or 64-hex commit: `attribution` `commit` with the change request number when a merged change request shipped it, else `attribution` `unattributed` with `change_request` null.
- `defects-invalid` refuses a body with `422` on the field at fault and stores nothing: neither or both of `change_request` and `commit`, an unknown number, a commit that is not a full SHA, an unknown `severity`, a `ticket` that is empty or over 200 characters, or an extra field.
- `defects-keys` gives `403` to a `pk_` key that records, `401` with no key, and `404` for a project slug the key's account does not have.
- `defects-list` lists the project's defects newest first, `limit` 1 to 200 (default 50) with a `next_cursor`; a `pk_` key sees every `ticket` as null.
- `calibration-report` reports the merged change requests of the window (default the 90 days before now) by lane with `merged_count`, `defect_count`, `defective_count` and `defect_rate`, plus `policy_versions`, `rules`, `gaps`, `globs`, `unmatched_defect_count`, the `defects` list and `unattributed_defect_count`; a reversed window is `422` on `from`.
- `calibration-after-defect` moves the merged change request's lane from `defect_rate` `0.0` to `1.0` once a defect is attributed to it, lists that defect with its lane, and counts an unattributed defect only in `unattributed_defect_count`.

## How to get to it (user POV)

- Run `goodflows cr defect -n <number>` or `goodflows cr defect --commit <rev>`, with optional `--severity low|medium|high|critical` and `--ticket <ID>`, from a checkout whose `goodflows.toml` `[reporting]` block names the project, with an `sk_` key in `GOODFLOWS_API_KEY`.
- Run `goodflows policy calibration`, optionally with `--from` and `--to` (ISO 8601), or `--json` for the report as JSON.
- `POST $GF_URL/api/v1/projects/<slug>/defects`, `GET …/defects?limit=&cursor=`, and `GET …/calibration?from=&to=`, also under "Review calibration" in Swagger UI at `$GF_URL/api/v1/docs`.

## Driving it with control-goodflows

Preconditions:

- Everything [Change requests API](./change-requests-api.md) sets up, driven through its **Merge** step: project `verify-cr` with change request `<n>` in state `merged`, merged with a lease and a `mergeable` verdict after its review items were answered at the merged head. `GF_API_KEY` holds the Acme Corp `sk_` key, and `$GF` has `GOODFLOWS_URL` and `GOODFLOWS_API_KEY` exported.
- A second key, `Read only (public key)`, created in the dashboard while it showed Acme Corp as in [API keys](./api-keys.md), saved as `PK`.

- **Calibration before.** Run `$C api cal-before GET /api/v1/projects/verify-cr/calibration`. It returns 200 with `lanes.reviewed` `{"merged_count":1,"defect_count":0,"defective_count":0,"defect_rate":0.0}`, `lanes.auto` and `lanes.bypass` with `merged_count` 0 and `defect_rate` null, `defects` `[]`, `defects_truncated` false, and `unattributed_defect_count` 0.
- **Record by number.** Run `$C api defect-cr POST /api/v1/projects/verify-cr/defects '{"change_request":<n>,"severity":"high","ticket":"GOO-512"}'`. It returns 201 with `data.change_request` `<n>`, `commit` null, `attribution` `change_request`, `severity` `high`, `ticket` `GOO-512`, an `id` and a `recorded_at`. `$GF cr defect -n <n>` from `$W/checkout` records a second one with `severity` and `ticket` null.
- **Record by commit.** From `$W/checkout`, run `$GF cr defect --commit <feat/hello commit> --severity low`. Read it back with `$C api defects GET /api/v1/projects/verify-cr/defects`: the newest entry has the full SHA as `commit`, `attribution` `commit` and `change_request` `<n>`. Then run `$C api defect-unattr POST /api/v1/projects/verify-cr/defects '{"commit":"0123456789abcdef0123456789abcdef01234567"}'`: 201 with `attribution` `unattributed` and `change_request` null.
- **Invalid bodies.** Each returns 422 and the defect list does not grow:
  - `'{"severity":"low"}'` and `'{"change_request":<n>,"commit":"0123456789abcdef0123456789abcdef01234567"}'` give `{"errors":{"body":["must have exactly one of change_request or commit"]}}`.
  - `'{"change_request":999}'` gives `{"errors":{"change_request":["must be a change request number of the project"]}}`.
  - `'{"commit":"HEAD~1"}'` gives `{"errors":{"commit":["has invalid format"]}}`.
  - `'{"change_request":<n>,"severity":"blocker"}'` gives `{"errors":{"severity":["is invalid"]}}`.
  - `'{"change_request":<n>,"ticket":""}'` gives `{"errors":{"ticket":["must be 1 to 200 characters"]}}`.
  - `'{"change_request":<n>,"extra":1}'` gives `{"errors":{"body":["has an unknown field"]}}`.
- **Key refusals.** `GF_API_KEY=$PK $C api defect-pk POST /api/v1/projects/verify-cr/defects '{"change_request":<n>}'` returns 403 `{"errors":{"detail":"Forbidden - insufficient permissions"}}`. `$C api defect-404 POST /api/v1/projects/nope/defects '{"change_request":1}'` returns 404 `{"errors":{"detail":"Not Found"}}`.
- **List.** `$C api defects-page GET '/api/v1/projects/verify-cr/defects?limit=2'` returns 200 with the two newest defects and a `next_cursor`; the same path with `&cursor=<next_cursor>` returns the rest with `next_cursor` null. `GF_API_KEY=$PK $C api defects-pk GET /api/v1/projects/verify-cr/defects` returns the same defects with every `ticket` null. `?limit=201` and `?cursor=garbage` return 422.
- **Calibration after.** `$C api cal-after GET /api/v1/projects/verify-cr/calibration` returns `lanes.reviewed` with `merged_count` 1, `defect_count` 3, `defective_count` 1 and `defect_rate` 1.0; `defects` lists the three attributed defects newest first, each with `change_request` `<n>`, `lane` `reviewed`, its `policy_version`, `rules` and `globs`; `unattributed_defect_count` is 1. `GF_API_KEY=$PK` reads the same report with each listed `ticket` null. `$GF policy calibration --json` from `$W/checkout` prints the report as a JSON event.
- **Window.** `$C api cal-reversed GET '/api/v1/projects/verify-cr/calibration?from=2026-11-10T00:00:00Z&to=2026-11-01T00:00:00Z'` returns 422 with an error on `from`. A `to` before the merge returns every lane at `merged_count` 0.
- **Proof.** Keep the `api/defect*` and `api/cal-*` files and the `$GF` output under `defects/`, and run `$C db "select attribution, severity, ticket from defects order by recorded_at" defects/db-rows.txt` (four rows: two `change_request`, one `commit`, one `unattributed`). Check that `$C api policy GET /api/v1/projects/verify-cr/review-policy` reads the same before and after.

## Gotchas

- There is no `409` and no duplicate check: every accepted `POST` stores a new defect, so a retried request is counted twice in the report.
- A defect can be recorded against a change request number in any state, but calibration counts only change requests in state `merged` whose merge time is in `[from, to)`. Against a draft or open change request the defect is stored and the report does not change.
- A commit is attributed only when it is recorded; a change request merged later does not pick up an earlier unattributed defect. Only merged change requests are matched, so a commit of an open change request is `unattributed`.
- `--commit` takes any revision the checkout resolves, but the API takes only a full lowercase 40- or 64-hex SHA.
- The lane depends on how the change request merged: `bypass` when it merged without a `mergeable` verdict or without a lease, `reviewed` when a review item was answered at the merged head, else `auto`. A recipe that merges with no answers puts the change request in `auto`.
- Unattributed defects count by when they were recorded, not by a merge time, and appear in no lane, rule, glob or `defects` entry.
- Without a review policy no glob applies, so `globs` is `[]` and each attributed defect counts in `unmatched_defect_count`. Per-glob counts need `$GF policy set` with `paths` before the merge.
- Listing has no filters beyond `limit` and `cursor`; filter by severity, attribution or change request on the client.
- A key made while the dashboard showed Globex Industries gets 404 for `verify-cr`, on writes and reads alike.
