## MODIFIED Requirements

### Requirement: The policy document has fixed sections
Refs: D1
`policy` MUST be a JSON object with `format` `review-policy/1` and only the sections `scenarios`, `evidence`, `claims`, `paths`, `size`, `coverage`, `merge` and `review`, each holding only the keys the next requirement lists. Every section and key other than `format` MAY be omitted and then takes its version 0 value. An unknown section or key, or a null, MUST return `422` on that key. The stored document MUST be kept as given.

#### Scenario: Partial document
- **WHEN** an admin writes `{"format": "review-policy/1", "size": {"max_changed_files": 10}}`
- **THEN** the API responds `201` and the version's effective `size.max_changed_lines` is `1500`

#### Scenario: Unknown section
- **WHEN** an admin writes a policy with a `rules` section
- **THEN** the API responds `422` with `has an unknown field` on `policy` and stores nothing

#### Scenario: Wrong format
- **WHEN** an admin writes a policy with `format` `review-policy/2`
- **THEN** the API responds `422` with an error on `policy.format` and stores nothing

### Requirement: Each section holds fixed keys
Refs: D1
The allowed keys SHALL be: `scenarios`: `require_approved_intent`, `should_failures`, `spec_gaps`, `approver`, `diff_only`; `evidence`: `required_workflows`, `ignore_paths`; `claims`: `one_way_door`, `min_proof_level`, `open_items`; `paths`: a list of `{glob, outcome}`; `size`: `max_changed_files`, `max_changed_lines`; `coverage`: `unmapped_areas`, `undriven_features`, `ignore_paths`; `merge`: `lease_ttl`, `regrade_merge_result`; `review`: `carry`. Any other key MUST return `422` on that key.

#### Scenario: Unknown key in a section
- **WHEN** an admin writes a policy with `claims.max_open_items` `3`
- **THEN** the API responds `422` with `has an unknown field` on `policy.claims` and stores nothing

#### Scenario: Unknown key in a paths entry
- **WHEN** an admin writes a `paths` entry `{"glob": "app/priv/**", "outcome": "blocked", "note": "db"}`
- **THEN** the API responds `422` on `policy.paths[<index>]` and stores nothing

#### Scenario: Diff-only key accepted
- **WHEN** an admin writes a policy with `scenarios.diff_only` `weakening`
- **THEN** the API responds `201` and the stored `policy` has `scenarios.diff_only` `weakening`

### Requirement: A project without a policy uses version 0
Refs: D1
A project with no written version SHALL have current version `0`: a default that is never stored, with `written_by`, `note` and `inserted_at` null, and that appears in no history list. Version 0 MUST NOT need a linked change, CI workflows, scenario sets or a feature index: a change request with no linked change becomes `mergeable` with Git facts for its head and a `change-claims/2` file whose claims meet the claims and size settings. Its settings are:

- `scenarios`: `require_approved_intent` false, `should_failures` `needs_review`, `spec_gaps` `ignore`, `approver` `any`, `diff_only` `needs_review`.
- `evidence`: `required_workflows` `[]`, `ignore_paths` `["docs/**", "**/*.md"]`.
- `claims`: `one_way_door` `needs_review`, `min_proof_level` `ran`, `open_items` `needs_review`.
- `paths` `[]`, because sensitive paths depend on the project's language and layout.
- `size`: `max_changed_files` `40`, `max_changed_lines` `1500`.
- `coverage`: `unmapped_areas` and `undriven_features` `ignore`, `ignore_paths` `["**/*.md", "**/*.txt", "**/*.toml", "**/*.yaml", "**/*.yml", "**/*.ini", "**/*.cfg", "**/*.conf", "goodflows/changes/**"]`.
- `merge`: `lease_ttl` `10m`, `regrade_merge_result` true. The merge-result check applies only to a change request whose verdict grades a scenario set, so version 0 needs no merge-result run either.
- `review`: `carry` `identical_diff`.

#### Scenario: New project
- **WHEN** a client reads the review policy of a project that never wrote one
- **THEN** the API responds `200` with `version` `0`, `claims.min_proof_level` `ran`, `size.max_changed_files` `40`, `evidence.required_workflows` `[]`, `paths` `[]`, `scenarios.require_approved_intent` false, and `scenarios.spec_gaps`, `coverage.unmapped_areas` and `coverage.undriven_features` `ignore`

#### Scenario: Change request without a linked change
- **WHEN** a project that never wrote a policy has a change request with no `change_id`, Git facts for its head changing 3 files, and claims for that head that call it `two_way`, leave nothing open, and prove every fact `ran`
- **THEN** its verdict is `mergeable` with `policy_version` `0` and no reasons

#### Scenario: Empty history
- **WHEN** a client lists the versions of a project that never wrote a policy
- **THEN** the API responds `200` with `data` `[]`

## ADDED Requirements

### Requirement: review.carry chooses how review answers carry
Refs: D1, G1
`review.carry` MUST be `identical_diff` or `unchanged_items`; any other value, or a null, MUST return `422` on `policy.review.carry` and store nothing. `identical_diff` SHALL carry answers only as `change-request-review` "Answers carry to a head with an identical diff" and "Answers carry across commits that touch only goodflows docs and ignored paths" require; `unchanged_items` SHALL also carry them as "Answers carry to a new head when the item did not change" requires. `active_settings` SHALL contain `review.carry`, and the OpenAPI document and the dashboard's review policy page SHALL describe it.
