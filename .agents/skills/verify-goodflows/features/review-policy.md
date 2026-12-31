---
paths:
  - "app/lib/good_flows/review_policies.ex"
  - "app/lib/good_flows/review_policies/**"
  - "app/lib/good_flows_web/controllers/api/v1/review_policy_*.ex"
  - "app/lib/good_flows_web/schemas/review_policy_*.ex"
  - "app/lib/good_flows_web/live/review_policy_live/**"
  - "app/test/good_flows/review_policies*.exs"
  - "app/test/good_flows/review_policies/**"
  - "app/test/good_flows_web/controllers/api/v1/review_policy_controller_test.exs"
  - "app/test/good_flows_web/live/review_policy_live_test.exs"
  - ".agents/skills/verify-goodflows/features/review-policy.md"
  - "goodflows/changes/archive/*-add-coverage-ignore-paths/**"
  - "goodflows/changes/archive/*-ignore-goodflows-change-files/**"
  - "goodflows/changes/archive/*-widen-default-coverage-ignore-paths/**"
  - "goodflows/specs/review-policy/**"
---

# Review policy

An owner or admin writes a project's review policy, the `review-policy/1` document that decides change request verdicts, as numbered versions with `goodflows policy set` or `PUT /api/v1/projects/<slug>/review-policy`. Any member reads the current version, its effective settings, and its history with `goodflows policy get`, the API, or the project's Review policy page in the dashboard. A project that never wrote one uses the default, version 0.

## Sub-features

- `policy-default` reads version 0 for a project that never wrote a policy, with `written_by`, `note` and `inserted_at` null and the default `effective` document. Its `code_review` section is `required` false, `failed_outcome` `ignore`, `max_failed` `3` and `cover_head` false, so code reviews change no verdict's state or reasons until a version turns one of the first two on; [Code reviews](./code-reviews.md) drives what they do then.
- `policy-write` stores version `previous_version + 1` (201) from an owner or admin `sk_` key, returns 200 for an exact retry, and 409 for a stale `previous_version`.
- `policy-invalid` refuses a policy the server cannot accept with 422 on the offending key, such as `policy.coverage.ignore_paths` or `policy.code_review.max_failed` (an integer from 1 to 10), and stores nothing.
- `policy-history` lists stored versions newest first at `/versions` (version 0 is never listed) and reads one at `/versions/<n>` (404 for an unknown one).
- `policy-public-key` lets a `pk_` key read with `note` and `written_by` null and refuses its write with 403.
- `policy-page` shows the current version on the dashboard's Review policy page, with each setting of the effective document, `default` beside settings the version leaves unset, the document as written, and the History panel; `?version=N`, the `Older`/`Newer` buttons (`#older-version`, `#newer-version`) and the header picker (`#version-select`) show an older version with `#old-version-notice` linking back to the current one.
- `policy-not-found` sends a `?version=N` the project does not have back to the current version with the flash `Policy version N not found`.

## How to get to it (user POV)

- Run `goodflows policy set <file> --previous-version <n>`, `goodflows policy get [--effective]`, and `goodflows policy history` from a checkout whose `goodflows.toml` has a `[reporting]` block naming the project.
- Call `GET`/`PUT $GF_URL/api/v1/projects/<slug>/review-policy`, `GET …/review-policy/versions`, and `GET …/review-policy/versions/<n>`, or use Swagger UI at `$GF_URL/api/v1/docs`.
- In the dashboard, open a project from `Projects` and choose `Review policy` (`#review-policy-link`) in its header, or open `/dashboard/accounts/<account-slug>/projects/<slug>/review-policy`. The breadcrumb reads `Dashboard / Projects / <slug> / Review policy`.
- On a change request page, the `Policy version N` link in the verdict reasons opens that version of the page.

## Driving it with control-goodflows

Preconditions:

- Baseline state, `$C login` succeeded, and an admin's private key in Acme Corp exported as `GF_API_KEY`: the run's `verify-cli` key from `$GF_RUN_DIR/cli.env` (the teammate is an admin), or one created in the dashboard while it showed Acme Corp, as in [API keys](./api-keys.md).
- A project: `$C api project POST /api/v1/projects '{"slug":"verify-policy"}'` returns 201.

- **Default.** Run `$C api policy-v0 GET /api/v1/projects/verify-policy/review-policy`. It returns 200 with `data.version` `0`, `data.written_by` null, `data.effective.coverage.unmapped_areas` `ignore`, and `data.effective.coverage.ignore_paths` exactly `["**/*.md", "**/*.txt", "**/*.toml", "**/*.yaml", "**/*.yml", "**/*.ini", "**/*.cfg", "**/*.conf", "goodflows/changes/**"]`. `$C api policy-list-empty GET /api/v1/projects/verify-policy/review-policy/versions` returns `{"data":[],"next_cursor":null}`.
- **Page, default.** Run `$C browser open "$GF_URL/dashboard"`, choose `Projects`, open `verify-policy`, then `$C browser click '#review-policy-link'` and `$C browser wait '#policy-settings'`. `#policy-version` reads `Version 0`, `#default-policy-notice` is shown, and `#policy-history-0` reads `The default`.
- **Write.** Run `$C api policy-v1 PUT /api/v1/projects/verify-policy/review-policy '{"previous_version":0,"policy":{"format":"review-policy/1","evidence":{"required_workflows":["ci"]},"coverage":{"ignore_paths":["app/config/**"]}},"note":"Require ci"}'`. It returns 201 with `data.version` `1`, `data.previous_version` `0`, `data.note` `Require ci`, and `data.active_settings` including `coverage.ignore_paths`. The same request again returns 200 with `data.version` `1`.
- **Stale write.** Send the same body with `"note":"other"`. It returns 409 and no version is stored.
- **Invalid.** Send `previous_version` `1` with `"coverage":{"ignore_paths":"app/config/**"}`. It returns 422 with `{"errors":{"policy.coverage.ignore_paths":[…]}}`, and `$C db "select version from review_policy_versions order by version" review-policy/db-versions.txt` still lists only `1`.
- **History.** Run `$C api policy-list GET /api/v1/projects/verify-policy/review-policy/versions` (one version, `1`), `$C api policy-show-1 GET /api/v1/projects/verify-policy/review-policy/versions/1` (200), and `$C api policy-show-9 GET /api/v1/projects/verify-policy/review-policy/versions/9` (404).
- **Page, written.** The open page reloads by itself: `$C browser wait --text "Version 1"`. `#policy-version` reads `Version 1`, `#setting-coverage-ignore_paths` shows `app/config/**` without `default`, `#setting-coverage-unmapped_areas` shows `default`, `#policy-note` reads `Require ci`, and `#policy-history-1` and `#policy-history-0` are listed. `$C browser open "$GF_URL/dashboard/accounts/<account-slug>/projects/verify-policy/review-policy?version=0"` shows `Version 0` with `#old-version-notice`.
- **Not found.** Open `…/review-policy?version=9`: it shows the current version and `$C browser get text '#flash-error'` reads `Policy version 9 not found`.
- **From a change request.** On a change request page of the project, the verdict reasons' `Policy version N` link (`#verdict-policy-link`) goes to `…/review-policy?version=N` under `/dashboard/accounts/<account-slug>/`.
- **Public key.** Create a public key in the dashboard and export it as `GF_API_KEY`. `$C api policy-pk GET /api/v1/projects/verify-policy/review-policy` returns 200 with `data.note` and `data.written_by` null, and a `PUT` returns 403.
- **Proof.** Keep the `api/policy-*` files, the `db` output, a screenshot and an ARIA snapshot of `#policy-settings` for version 0 and version 1, and a screenshot of the old-version notice, in `review-policy/`.

## Gotchas

- `$C api` sends the body as given; the server reads strict JSON of at most 256 KiB with `Content-Type: application/json`.
- Only an owner or admin `sk_` key writes. The seeded user is a plain member of Globex Industries, so a key made while the dashboard showed Globex gets 403 for writes, before the body is read.
- A fresh project has only version 0, so `#older-version` and `#newer-version` are both disabled until a version 1 is written.
- The page has no edit controls for anyone; every write goes through the API or `goodflows policy set`.
- `goodflows policy set` needs a checkout whose `goodflows.toml` names the project, as in [Change requests API](./change-requests-api.md); the API steps above need none.
