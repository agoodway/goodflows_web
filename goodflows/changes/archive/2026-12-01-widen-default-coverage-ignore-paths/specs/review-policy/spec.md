## MODIFIED Requirements

### Requirement: A project without a policy uses version 0
Refs: D1, D2, D5, G1, A1
A project with no written version SHALL have current version `0`: a default that is never stored, with `written_by`, `note` and `inserted_at` null, and that appears in no history list. Version 0 MUST NOT need a linked change, CI workflows, scenario sets or a feature index: a change request with no linked change becomes `mergeable` with Git facts for its head and a `change-claims/2` file whose claims meet the claims and size settings. Its settings are:

- `scenarios`: `require_approved_intent` false, `should_failures` `needs_review`, `spec_gaps` `ignore`, `approver` `any`, `diff_only` `needs_review`.
- `evidence`: `required_workflows` `[]`, `ignore_paths` `["docs/**", "**/*.md"]`.
- `claims`: `one_way_door` `needs_review`, `min_proof_level` `ran`, `open_items` `needs_review`.
- `paths` `[]`, because sensitive paths depend on the project's language and layout.
- `size`: `max_changed_files` `40`, `max_changed_lines` `1500`.
- `coverage`: `unmapped_areas` and `undriven_features` `ignore`, `ignore_paths` `["**/*.md", "**/*.txt", "**/*.toml", "**/*.yaml", "**/*.yml", "**/*.ini", "**/*.cfg", "**/*.conf", "goodflows/changes/**"]`.
- `merge`: `lease_ttl` `10m`, `regrade_merge_result` true. The merge-result check applies only to a change request whose verdict grades a scenario set, so version 0 needs no merge-result run either.

#### Scenario: New project
- **WHEN** a client reads the review policy of a project that never wrote one
- **THEN** the API responds `200` with `version` `0`, `claims.min_proof_level` `ran`, `size.max_changed_files` `40`, `evidence.required_workflows` `[]`, `paths` `[]`, `scenarios.require_approved_intent` false, and `scenarios.spec_gaps`, `coverage.unmapped_areas` and `coverage.undriven_features` `ignore`

#### Scenario: Change request without a linked change
- **WHEN** a project that never wrote a policy has a change request with no `change_id`, Git facts for its head changing 3 files, and claims for that head that call it `two_way`, leave nothing open, and prove every fact `ran`
- **THEN** its verdict is `mergeable` with `policy_version` `0` and no reasons

#### Scenario: Empty history
- **WHEN** a client lists the versions of a project that never wrote a policy
- **THEN** the API responds `200` with `data` `[]`

### Requirement: The policy accepts coverage.ignore_paths
Refs: D1, D3, D4, G1
A `review-policy/1` document SHALL accept the optional key `coverage.ignore_paths`: a list of at most 100 globs under the same glob rules as `evidence.ignore_paths`. When it is omitted the effective value SHALL be version 0's value, also for a version stored before that value changed, and no stored version is rewritten. A value that is not such a list MUST be refused with `422` on that key. `active_settings` SHALL list `coverage.ignore_paths`.
