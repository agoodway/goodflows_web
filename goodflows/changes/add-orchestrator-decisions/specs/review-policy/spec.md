## ADDED Requirements

### Requirement: The policy names an orchestrator and its limits
Refs: D2, D3, D4, D7, G2
`orchestrator.user_id` SHALL name the one member of the project's account who is the project's orchestrator. `approve_changes` MUST be `none`, `small_two_way`, `two_way` or `any`; `merge` MUST be `none`, `two_way` or `any`; `answer_questions` and `answer_reviews` MUST each be `none`, `ordinary` or `any`. Any other value MUST return `422` on that key and store nothing. The effective document SHALL leave `user_id` out when the policy writes none. Without a `user_id` the project has no orchestrator and the other keys SHALL have no effect. The limits SHALL bind the orchestrator's member in that project whichever key, dashboard session or MCP client it uses, in addition to `scenarios.approver`, and SHALL bind no other member. `active_settings` SHALL list the section's settings, and the dashboard's review policy page SHALL show them.

### Requirement: An owner or admin cannot be the orchestrator
Refs: D6, A1
A policy write whose `orchestrator.user_id` is not a member of the project's account, or is an owner or admin of it, MUST return `422` on `policy.orchestrator.user_id` and store nothing, except that an exact retry of the current version SHALL still return `200` with it. While the current policy's orchestrator is an owner or admin, the server SHALL refuse every decision the four limits cover from that member with `403` and `errors.error` `orchestrator_forbidden`, whatever the limits say, and record nothing.

## MODIFIED Requirements

### Requirement: The policy document has fixed sections
Refs: D2, D7
`policy` MUST be a JSON object with `format` `review-policy/1` and only the sections `scenarios`, `evidence`, `claims`, `paths`, `size`, `coverage`, `merge`, `review` and `orchestrator`, each holding only the keys the next requirement lists. Every section and key other than `format` MAY be omitted and then takes its version 0 value. An unknown section or key, or a null, MUST return `422` on that key. The stored document MUST be kept as given.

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
Refs: D2, D7
The allowed keys SHALL be: `scenarios`: `require_approved_intent`, `should_failures`, `spec_gaps`, `approver`, `diff_only`; `evidence`: `required_workflows`, `ignore_paths`; `claims`: `one_way_door`, `min_proof_level`, `open_items`; `paths`: a list of `{glob, outcome}`; `size`: `max_changed_files`, `max_changed_lines`; `coverage`: `unmapped_areas`, `undriven_features`, `ignore_paths`; `merge`: `lease_ttl`, `regrade_merge_result`; `review`: `carry`; `orchestrator`: `user_id`, `approve_changes`, `merge`, `answer_questions`, `answer_reviews`. Any other key MUST return `422` on that key.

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
Refs: D2, D3, D7
A project with no written version SHALL have current version `0`: a default that is never stored, with `written_by`, `note` and `inserted_at` null, and that appears in no history list. Version 0 MUST NOT need a linked change, CI workflows, scenario sets or a feature index: a change request with no linked change becomes `mergeable` with Git facts for its head and a `change-claims/2` file whose claims meet the claims and size settings. Its settings are:

- `scenarios`: `require_approved_intent` false, `should_failures` `needs_review`, `spec_gaps` `ignore`, `approver` `any`, `diff_only` `needs_review`.
- `evidence`: `required_workflows` `[]`, `ignore_paths` `["docs/**", "**/*.md"]`.
- `claims`: `one_way_door` `needs_review`, `min_proof_level` `ran`, `open_items` `needs_review`.
- `paths` `[]`, because sensitive paths depend on the project's language and layout.
- `size`: `max_changed_files` `40`, `max_changed_lines` `1500`.
- `coverage`: `unmapped_areas` and `undriven_features` `ignore`, `ignore_paths` `["**/*.md", "**/*.txt", "**/*.toml", "**/*.yaml", "**/*.yml", "**/*.ini", "**/*.cfg", "**/*.conf", "goodflows/changes/**"]`.
- `merge`: `lease_ttl` `10m`, `regrade_merge_result` true. The merge-result check applies only to a change request whose verdict grades a scenario set, so version 0 needs no merge-result run either.
- `review`: `carry` `identical_diff`.
- `orchestrator`: no `user_id`, `approve_changes` `two_way`, `merge` `two_way`, `answer_questions` `ordinary`, `answer_reviews` `ordinary`.

#### Scenario: New project
- **WHEN** a client reads the review policy of a project that never wrote one
- **THEN** the API responds `200` with `version` `0`, `claims.min_proof_level` `ran`, `size.max_changed_files` `40`, `evidence.required_workflows` `[]`, `paths` `[]`, `scenarios.require_approved_intent` false, and `scenarios.spec_gaps`, `coverage.unmapped_areas` and `coverage.undriven_features` `ignore`

#### Scenario: Change request without a linked change
- **WHEN** a project that never wrote a policy has a change request with no `change_id`, Git facts for its head changing 3 files, and claims for that head that call it `two_way`, leave nothing open, and prove every fact `ran`
- **THEN** its verdict is `mergeable` with `policy_version` `0` and no reasons

#### Scenario: Empty history
- **WHEN** a client lists the versions of a project that never wrote a policy
- **THEN** the API responds `200` with `data` `[]`

### Requirement: Any sk_ or pk_ key reads the policy
Refs: D2, D15
Every `GET` review policy route SHALL accept any valid `sk_` or `pk_` key of the account. For a `pk_` key, each version's `note` and `written_by` MUST be null, and `orchestrator.user_id` MUST be left out of its `policy` and `effective` documents. `ck_` keys MUST return `403` on every review policy route. Missing, expired or revoked keys MUST return `401`.

#### Scenario: Public key reads
- **WHEN** a client with a `pk_` key reads the review policy history of a project whose version `1` has `note` `Require ci`
- **THEN** the API responds `200` and version `1` has `note` null and `written_by` null

#### Scenario: Cache key
- **WHEN** a client with a `ck_` key bound to project `goodcases` reads that project's review policy
- **THEN** the API responds `403`

#### Scenario: Missing key
- **WHEN** a client with no key, an expired key, or a revoked key reads the review policy
- **THEN** the API responds `401`
