---
format: qa-scenarios/2
source: intent
change: "add-coverage-ignore-paths"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Policy with coverage.ignore_paths is stored and listed as active"
    priority: must
    covers:
      - capability: "review-policy"
        requirement: "The policy accepts coverage.ignore_paths"
        implied: true
  - id: 2
    name: "Invalid coverage.ignore_paths is refused"
    priority: must
    covers:
      - capability: "review-policy"
        requirement: "The policy accepts coverage.ignore_paths"
        implied: true
  - id: 3
    name: "Config file is not an unmapped area, other new files still are"
    priority: must
    covers:
      - capability: "review-policy"
        requirement: "coverage.ignore_paths leaves files out of the feature mapping"
        implied: true
  - id: 4
    name: "Rename into a coverage-ignored path stays unmapped"
    priority: should
    covers:
      - capability: "review-policy"
        requirement: "coverage.ignore_paths leaves files out of the feature mapping"
        implied: true
  - id: 7
    name: "A coverage-ignored file no longer makes its feature undriven"
    priority: should
    covers:
      - capability: "review-policy"
        requirement: "coverage.ignore_paths leaves files out of the feature mapping"
        implied: true
  - id: 5
    name: "Config-only commit still needs a fresh CI run"
    priority: must
    covers:
      - capability: "review-policy"
        requirement: "coverage.ignore_paths does not change evidence"
        implied: true
  - id: 6
    name: "Sensitive path rule still fires on a coverage-ignored file"
    priority: should
    covers:
      - capability: "review-policy"
        requirement: "coverage.ignore_paths does not change evidence"
        implied: true
---

# QA: add-coverage-ignore-paths

Run against a local server with a seeded project, an owner `sk_` key, a synced feature index whose globs match no file under `app/config/`, and a policy with `required_workflows = ["ci"]` and `coverage.unmapped_areas = "needs_review"`, leaving `evidence.ignore_paths` at its default `["docs/**", "**/*.md"]`. Every policy a scenario writes keeps these settings and adds to them.

## Scenarios

### 1. Policy with coverage.ignore_paths is stored and listed as active (Must)

1. Write the setup policy plus `[coverage] ignore_paths = ["app/config/**"]` using `goodflows policy set <file> --previous-version <n>`.
   - Expect: the command exits 0 and a new version is stored.
2. Run `goodflows policy get --effective`.
   - Expect: `coverage.ignore_paths` is `["app/config/**"]` and `active_settings` includes `coverage.ignore_paths`.
3. Read the policy of a project that never wrote one.
   - Expect: version 0 has `coverage.ignore_paths` `[]`.

### 2. Invalid coverage.ignore_paths is refused (Must)

1. Try to write a policy whose `coverage.ignore_paths` is a string instead of a list.
   - Expect: the write is refused with 422 on `policy.coverage.ignore_paths` and no version is stored.
2. Try a list of 101 globs.
   - Expect: the write is refused with 422 on `policy.coverage.ignore_paths`.
3. Try a list whose first glob has `{` in it.
   - Expect: the write is refused with 422 on `policy.coverage.ignore_paths[0]`.

### 3. Config file is not an unmapped area, other new files still are (Must)

1. With the policy from scenario 1, open a change request whose head changes `app/config/runtime.exs` and adds a new file no feature matches outside `app/config/`.
   - Expect: the verdict has an `unmapped_area` reason for the new file only, and its coverage `unmapped_areas` does not list `app/config/runtime.exs`.
2. Open the change request page.
   - Expect: "No feature for changed files" lists the new file and not `app/config/runtime.exs`.

### 4. Rename into a coverage-ignored path stays unmapped (Should)

1. Open a change request whose head renames a file from `app/lib/x.ex` to `app/config/x.exs`, where no feature matches either path.
   - Expect: the verdict has an `unmapped_area` reason for `app/config/x.exs`.

### 7. A coverage-ignored file no longer makes its feature undriven (Should)

1. With `coverage.undriven_features = "needs_review"`, a feature whose globs include `app/config/**`, and the policy from scenario 1, open a change request that changes only `app/config/runtime.exs` and has no verify run driving that feature.
   - Expect: the verdict has no `undriven_feature` reason for that feature.
2. Change the same change request so it also changes a file under that feature's other globs.
   - Expect: the verdict has an `undriven_feature` review item for the feature, and its changed paths do not list `app/config/runtime.exs`.

### 5. Config-only commit still needs a fresh CI run (Must)

1. On a change request whose head has a passing `ci` run, push one commit that changes only `app/config/config.exs`, and upload Git facts for the new head without a new `ci` run.
   - Expect: the verdict is `pending` for the missing `ci` run at the new head, not `mergeable`.
2. Repeat with a commit that changes only `docs/usage.md`, again without a new `ci` run or verify run.
   - Expect: the earlier verify run still counts at the new head (no `scenario_results_missing` reason), and the verdict is still `pending` for the missing `ci` run, because a required workflow run counts only on the exact head.

### 6. Sensitive path rule still fires on a coverage-ignored file (Should)

1. With `[[paths]] glob = "app/config/runtime.exs"`, `outcome = "needs_review"` and the policy from scenario 1, open a change request that changes `app/config/runtime.exs`.
   - Expect: the verdict has a `sensitive_path` review reason for `app/config/runtime.exs` and no `unmapped_area` reason for it.
