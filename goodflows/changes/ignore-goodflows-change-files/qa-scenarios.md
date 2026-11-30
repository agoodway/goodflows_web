---
format: qa-scenarios/2
source: intent
change: "ignore-goodflows-change-files"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "A change-files-only commit keeps earlier runs counting"
    priority: must
    covers:
      - capability: "review-policy"
        requirement: "Goodflows change files are always ignored for evidence and coverage"
        implied: true
  - id: 2
    name: "A code commit still makes earlier runs stale"
    priority: must
    covers:
      - capability: "review-policy"
        requirement: "Goodflows change files are always ignored for evidence and coverage"
        implied: true
  - id: 3
    name: "Spec files raise no unmapped-file items, sensitive paths still match"
    priority: must
    covers:
      - capability: "review-policy"
        requirement: "Goodflows change files are always ignored for evidence and coverage"
        implied: true
  - id: 4
    name: "Policy responses and the policy page show the built-in paths"
    priority: must
    covers:
      - capability: "review-policy"
        requirement: "Policy responses list the built-in ignored paths"
        implied: true
      - capability: "review-policy"
        requirement: "Policy responses show the effective settings"
        implied: true
---

# QA: ignore-goodflows-change-files

Run against a seeded GoodFlows server with a project whose review policy sets `scenarios.require_approved_intent` true and `evidence.ignore_paths` to `["docs/**"]` and requires no workflows, and a change request with an approved intent set whose head `H1` has a final clean verify run grading the approved digest.

## Scenarios

### 1. A change-files-only commit keeps earlier runs counting (Must)

1. Report head `H2`, whose only commit after `H1` changes `goodflows/changes/add-login/change.md` and `goodflows/specs/login/spec.md`, with no run on `H2`.
   - Expect: the verify run on `H1` is in the verdict's `counted_runs` at `H2`, and the verdict has no reason for a missing verify run.
2. Report head `H3`, whose only new commit renames `goodflows/changes/add-login/change.md` to `goodflows/changes/archive/2026-11-29-add-login/change.md`.
   - Expect: the verify run on `H1` is still in `counted_runs` at `H3`.
3. Read the project's policy version.
   - Expect: its `version` number is unchanged and `data.policy.evidence.ignore_paths` is still `["docs/**"]`.

### 2. A code commit still makes earlier runs stale (Must)

1. Report a head whose only new commit changes `goodflows/fixtures/data.json`.
   - Expect: the verify run on `H1` is not in `counted_runs`.
2. Report a head whose only new commit renames `app/lib/x.ex` to `goodflows/changes/x.md`.
   - Expect: the verify run on `H1` is not in `counted_runs`.

### 3. Spec files raise no unmapped-file items, sensitive paths still match (Must)

1. With `coverage.unmapped_areas` `needs_review` and a synced feature index that maps no `goodflows/` path, report a head that changes `goodflows/specs/login/spec.md` and one unmapped app file.
   - Expect: the review packet has one `unmapped_area` item, for the app file, and none for the spec file.
2. Write a policy with a `paths` entry `goodflows/**` with outcome `needs_review` and `ignore_paths` listing `goodflows/specs/**/*.md` too, and report the same head.
   - Expect: the write is accepted, and the verdict has a `path_match` reason for the spec file.

### 4. Policy responses and the policy page show the built-in paths (Must)

1. `GET` the current policy version of the project, and of a project with no written policy.
   - Expect: both have `data.builtin_ignore_paths` with `goodflows/specs/**/*.md` and `goodflows/changes/**/*.md`, and neither glob appears in `data.policy` or `data.effective`.
2. `GET` the project's version list.
   - Expect: each listed version carries `builtin_ignore_paths`.
3. Open the project's review policy page in the dashboard.
   - Expect: both globs are listed with the ignored paths and marked as built in.
