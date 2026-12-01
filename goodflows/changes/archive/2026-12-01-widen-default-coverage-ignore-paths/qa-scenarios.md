---
format: qa-scenarios/2
source: intent
change: "widen-default-coverage-ignore-paths"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Version 0 lists the new coverage ignore globs"
    priority: must
    covers:
      - capability: "review-policy"
        requirement: "A project without a policy uses version 0"
        implied: true
  - id: 2
    name: "A policy that omits coverage.ignore_paths gets the default and skips those files"
    priority: must
    covers:
      - capability: "review-policy"
        requirement: "The policy accepts coverage.ignore_paths"
        implied: true
  - id: 3
    name: "An explicit coverage.ignore_paths replaces the default"
    priority: should
    covers:
      - capability: "review-policy"
        requirement: "The policy accepts coverage.ignore_paths"
        implied: true
---

# QA: widen-default-coverage-ignore-paths

Run against a local server with a seeded project, an owner `sk_` key, and a synced feature index whose globs match only `lib/**`.

## Scenarios

### 1. Version 0 lists the new coverage ignore globs (Must)

1. Read the review policy of a project that never wrote one.
   - Expect: version `0`, and `effective.coverage.ignore_paths` is exactly `["**/*.md", "**/*.txt", "**/*.toml", "**/*.yaml", "**/*.yml", "**/*.ini", "**/*.cfg", "**/*.conf", "goodflows/changes/**"]`; `coverage.unmapped_areas` is still `ignore`.

### 2. A policy that omits coverage.ignore_paths gets the default and skips those files (Must)

1. Write a policy with `[coverage] unmapped_areas = "needs_review"` and no `ignore_paths`.
   - Expect: the write is stored, and the effective `coverage.ignore_paths` equals version 0's list.
2. Open a change request whose head changes `README.md`, `config/app.yaml`, `setup.cfg`, `goodflows/changes/x/verification.json`, `data/fixture.json` and `src/new.ex`.
   - Expect: the verdict has `unmapped_area` reasons for `data/fixture.json` and `src/new.ex` only.

### 3. An explicit coverage.ignore_paths replaces the default (Should)

1. Write a policy with `[coverage] unmapped_areas = "needs_review"` and `ignore_paths = ["config/**"]`, then open a change request whose head changes `notes.txt` and `config/app.yaml`.
   - Expect: the verdict has an `unmapped_area` reason for `notes.txt` (which the default would have ignored) and none for `config/app.yaml`.
