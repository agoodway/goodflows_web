# review-policy Specification

## Purpose

Stores each project's versioned `review-policy/1` document, the fixed settings that decide which change request verdict outcomes its rules produce, and controls who may read it and who may write a new version.

## Requirements

### Requirement: Review policy routes
The API SHALL provide `GET /api/v1/projects/:project/review-policy` (the current version), `PUT /api/v1/projects/:project/review-policy` (write a new version), `GET /api/v1/projects/:project/review-policy/versions` (history) and `GET /api/v1/projects/:project/review-policy/versions/:version`. An invalid project slug returns `422` on `project` and an unknown slug, including another account's, returns `404`.

#### Scenario: Read the current policy
- **WHEN** a client with an `sk_` key reads the review policy of project `goodcases` of its account
- **THEN** the API responds `200` with the current version

#### Scenario: Other account's project
- **WHEN** a client reads the review policy of a slug that exists only on another account
- **THEN** the API responds `404`

### Requirement: Any sk_ or pk_ key reads the policy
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

### Requirement: Only owners and admins write the policy
`PUT /api/v1/projects/:project/review-policy` MUST require an `sk_` key whose membership is owner or admin of the account. A `pk_` key, a `ck_` key, or an `sk_` key of a plain member MUST receive `403` before the body is read, and no version is stored. The OpenAPI document MUST list `403` for this operation.

#### Scenario: Admin writes a version
- **WHEN** a client with an `sk_` key of an account admin writes a valid policy
- **THEN** the API responds `201` with the new version

#### Scenario: Member cannot write
- **WHEN** a client with an `sk_` key of a plain member writes a policy
- **THEN** the API responds `403`, does not read the body, and the current version is unchanged

#### Scenario: Public key cannot write
- **WHEN** a client with a `pk_` key writes a policy
- **THEN** the API responds `403` and the current version is unchanged

### Requirement: A project without a policy uses version 0
A project with no written version SHALL have current version `0`: a default that is never stored, with `written_by`, `note` and `inserted_at` null, and that appears in no history list. Version 0 MUST NOT need a linked change, CI workflows, scenario sets or a feature index: a change request with no linked change becomes `mergeable` with Git facts for its head and a `change-claims/2` file whose claims meet the claims and size settings. Its settings are:

- `scenarios`: `require_approved_intent` false, `should_failures` `needs_review`, `spec_gaps` `ignore`, `approver` `any`, `diff_only` `needs_review`.
- `evidence`: `required_workflows` `[]`, `ignore_paths` `["docs/**", "**/*.md"]`.
- `claims`: `one_way_door` `needs_review`, `min_proof_level` `ran`, `open_items` `needs_review`.
- `paths` `[]`, because sensitive paths depend on the project's language and layout.
- `size`: `max_changed_files` `40`, `max_changed_lines` `1500`.
- `coverage`: `unmapped_areas` and `undriven_features` `ignore`, `ignore_paths` `["**/*.md", "**/*.txt", "**/*.toml", "**/*.yaml", "**/*.yml", "**/*.ini", "**/*.cfg", "**/*.conf", "goodflows/changes/**"]`.
- `merge`: `lease_ttl` `10m`, `regrade_merge_result` true. The merge-result check applies only to a change request whose verdict grades a scenario set, so version 0 needs no merge-result run either.
- `review`: `carry` `identical_diff`.
- `code_review`: `required` false, `failed_outcome` `ignore`, `max_failed` `3`, `cover_head` false.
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

### Requirement: Scenario settings are opt-in
Only the scenario settings SHALL depend on the linked change, and version 0 turns each of them off. `scenarios.require_approved_intent` true holds a change request `pending` until it has an approved intent set, which needs a linked change, or a diff scenario set, except that a change request linking a change whose approved version is a `chore` needs neither. `scenarios.spec_gaps` reads the intent set's coverage of spec scenarios. `scenarios.diff_only` applies only under `require_approved_intent`. `scenarios.should_failures` applies to any uploaded scenario set, intent or diff. A project that links changes opts in by writing a version that sets `require_approved_intent` true and, if wanted, `spec_gaps` `needs_review`.

#### Scenario: Project opts in to scenario gating
- **WHEN** an admin writes a policy with `scenarios.require_approved_intent` true and a change request has no `change_id` and no diff scenario set
- **THEN** its verdict has a `scenario_set_missing` reason with outcome `pending`

### Requirement: Writing creates a new immutable version
A valid write SHALL store a new version numbered one above the current one, starting at `1`, and respond `201`. Each version MUST store the document, the membership, the key (none for a write made over MCP), the time, the `previous_version` and the optional `note` (1 to 1,024 UTF-8 bytes). Versions MUST NOT be updated or deleted through the API, and their numbers are never reused.

#### Scenario: First version
- **WHEN** an admin writes the first policy of a project with `note` `Require ci`
- **THEN** the API responds `201` with `version` `1`, `previous_version` `0`, `note` `Require ci`, and `written_by.user_id` equal to the admin's user id

#### Scenario: Show an old version
- **WHEN** a project has versions `1` and `2` and a client shows version `1`
- **THEN** the API responds `200` with the document as written in version `1`

#### Scenario: Unknown version
- **WHEN** a client shows version `9` of a project whose current version is `2`
- **THEN** the API responds `404`

### Requirement: Writes name the version they replace
The write body MUST contain `previous_version` (a nonnegative integer), `policy` (the document) and optionally `note`, and no other key. When `previous_version` is not the current version, the write MUST respond `409` and store nothing. A write whose `previous_version` is one below the current version and whose `policy` and `note` equal the current version's MUST respond `200` with the current version.

#### Scenario: Concurrent writes
- **WHEN** two admins both write with `previous_version` `1` and different documents
- **THEN** one responds `201` with `version` `2` and the other responds `409`, and exactly one version `2` exists

#### Scenario: Retried write
- **WHEN** an admin's write with `previous_version` `1` created version `2` and the same request is sent again
- **THEN** the API responds `200` with `version` `2` and no version `3` exists

#### Scenario: Stale previous version
- **WHEN** the current version is `3` and an admin writes with `previous_version` `1` and a new document
- **THEN** the API responds `409` and the current version stays `3`

### Requirement: The policy document has fixed sections
`policy` MUST be a JSON object with `format` `review-policy/1` and only the sections `scenarios`, `evidence`, `claims`, `paths`, `size`, `coverage`, `merge`, `review`, `code_review` and `orchestrator`, each holding only the keys the next requirement lists. Every section and key other than `format` MAY be omitted and then takes its version 0 value. An unknown section or key, or a null, MUST return `422` on that key. The stored document MUST be kept as given.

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
The allowed keys SHALL be: `scenarios`: `require_approved_intent`, `should_failures`, `spec_gaps`, `approver`, `diff_only`; `evidence`: `required_workflows`, `ignore_paths`; `claims`: `one_way_door`, `min_proof_level`, `open_items`; `paths`: a list of `{glob, outcome}`; `size`: `max_changed_files`, `max_changed_lines`; `coverage`: `unmapped_areas`, `undriven_features`, `ignore_paths`; `merge`: `lease_ttl`, `regrade_merge_result`; `review`: `carry`; `code_review`: `required`, `failed_outcome`, `max_failed`, `cover_head`; `orchestrator`: `user_id`, `approve_changes`, `merge`, `answer_questions`, `answer_reviews`. Any other key MUST return `422` on that key.

#### Scenario: Unknown key in a section
- **WHEN** an admin writes a policy with `claims.max_open_items` `3`
- **THEN** the API responds `422` with `has an unknown field` on `policy.claims` and stores nothing

#### Scenario: Unknown key in a paths entry
- **WHEN** an admin writes a `paths` entry `{"glob": "app/priv/**", "outcome": "blocked", "note": "db"}`
- **THEN** the API responds `422` on `policy.paths[<index>]` and stores nothing

#### Scenario: Diff-only key accepted
- **WHEN** an admin writes a policy with `scenarios.diff_only` `weakening`
- **THEN** the API responds `201` and the stored `policy` has `scenarios.diff_only` `weakening`

### Requirement: Outcome settings are validated
`claims.one_way_door`, `claims.open_items`, `coverage.unmapped_areas`, `coverage.undriven_features`, and each `paths[].outcome` MUST be `needs_review`, `blocked` or `ignore`. `scenarios.should_failures` and `scenarios.spec_gaps` MUST be `needs_review` or `ignore`. `scenarios.diff_only` MUST be `needs_review`, `weakening` or `ignore`. `scenarios.approver` MUST be `any`, `other_member` or `admin`. `claims.min_proof_level` MUST be `stated`, `pointed`, `walked` or `ran`. A violation MUST return `422` on that key.

#### Scenario: Pending is not a policy outcome
- **WHEN** an admin writes a policy with `claims.one_way_door` `pending`
- **THEN** the API responds `422` with an error on `policy.claims.one_way_door`

#### Scenario: Unknown proof level
- **WHEN** an admin writes a policy with `claims.min_proof_level` `tested`
- **THEN** the API responds `422` with an error on `policy.claims.min_proof_level`

#### Scenario: Diff-only cannot block
- **WHEN** an admin writes a policy with `scenarios.diff_only` `blocked`
- **THEN** the API responds `422` with an error on `policy.scenarios.diff_only` and stores nothing

### Requirement: Other settings are validated
`evidence.required_workflows` MUST hold at most 32 distinct workflow names under the workflow-run name rule. `evidence.ignore_paths` and `coverage.ignore_paths` MUST each hold at most 100 globs and `paths` at most 100 entries of only `glob` and `outcome`, with distinct globs. `size.max_changed_files` and `size.max_changed_lines` MUST be positive integers. `scenarios.require_approved_intent` and `merge.regrade_merge_result` MUST be booleans.

#### Scenario: Duplicate required workflow
- **WHEN** an admin writes `evidence.required_workflows` `["ci", "ci"]`
- **THEN** the API responds `422` with an error on `policy.evidence.required_workflows`

### Requirement: evidence.required_jobs sets opt-in job floors
`evidence.required_jobs` SHALL be absent from version 0 and optional in a write. When present, it MUST be an object whose keys are exactly the workflows in `evidence.required_workflows`, each mapped to 1 to 64 distinct job names under the workflow-run name rule. A key set that differs from `required_workflows` MUST be `422` on `policy.evidence.required_jobs`, and a bad job list on `policy.evidence.required_jobs.<workflow>`. A stored `required_jobs` MUST be returned unchanged in `policy` and `effective`, and `evidence.required_jobs` MUST be listed in `active_settings`. A workflow with a floor SHALL be judged by the strict evidence rule.

#### Scenario: Floors round-trip
- **WHEN** an admin writes `required_workflows` `["backend", "frontend"]` and `required_jobs` `{"backend": ["lint", "test"], "frontend": ["build"]}`
- **THEN** the API responds `201`, and `policy.evidence` and `effective.evidence.required_jobs` hold those values on every later read

#### Scenario: Floor for a workflow that is not required
- **WHEN** an admin writes `required_workflows` `["backend"]` and `required_jobs` with keys `backend` and `frontend`
- **THEN** the API responds `422` with an error on `policy.evidence.required_jobs` and no version is stored

#### Scenario: Required workflow without a floor
- **WHEN** an admin writes `required_workflows` `["backend", "frontend"]` and `required_jobs` `{}`
- **THEN** the API responds `422` with an error on `policy.evidence.required_jobs`

#### Scenario: Repeated job
- **WHEN** an admin writes a `required_jobs` entry `["test", "test"]`
- **THEN** the API responds `422` with an error on `policy.evidence.required_jobs.<workflow>`

#### Scenario: Zero file limit
- **WHEN** an admin writes `size.max_changed_files` `0`
- **THEN** the API responds `422` with an error on `policy.size.max_changed_files`

#### Scenario: Duplicate path glob
- **WHEN** an admin writes two `paths` entries with `glob` `app/priv/**`
- **THEN** the API responds `422` with an error on `policy.paths`

#### Scenario: Non-boolean approval requirement
- **WHEN** an admin writes `scenarios.require_approved_intent` `"yes"`
- **THEN** the API responds `422` with an error on `policy.scenarios.require_approved_intent`

### Requirement: The lease TTL is a bounded duration
`merge.lease_ttl` MUST be a string `<n>s`, `<n>m` or `<n>h`, where `<n>` is a positive integer, from `1m` to `1h` inclusive. Any other value MUST return `422` on `policy.merge.lease_ttl`.

#### Scenario: Lease in seconds
- **WHEN** an admin writes `merge.lease_ttl` `90s`
- **THEN** the API responds `201`

#### Scenario: Lease too long
- **WHEN** an admin writes `merge.lease_ttl` `2h` or `2d`
- **THEN** the API responds `422` with an error on `policy.merge.lease_ttl`

#### Scenario: Lease too short
- **WHEN** an admin writes `merge.lease_ttl` `30s`
- **THEN** the API responds `422` with an error on `policy.merge.lease_ttl`

### Requirement: Globs use a fixed syntax
A glob MUST be 1 to 1,024 bytes, relative, without control characters. `**` matches any number of whole path segments and MUST stand alone as a segment, `*` matches within one segment, and `?` matches one character other than `/`. `[`, `]`, `{`, `}` and `\` MUST be rejected with `422`. A glob MUST match the whole repository-relative path.

#### Scenario: Double star across segments
- **WHEN** a `paths` glob is `app/priv/repo/migrations/**` and the diff has `app/priv/repo/migrations/2026/a.exs`
- **THEN** the glob matches

#### Scenario: Single star stays in one segment
- **WHEN** a `paths` glob is `lib/*.ex` and the diff has `lib/good_flows/a.ex`
- **THEN** the glob does not match

#### Scenario: Whole path only
- **WHEN** a `paths` glob is `lib` and the diff has `lib/a.ex`
- **THEN** the glob does not match

#### Scenario: Brace glob
- **WHEN** an admin writes a `paths` glob `lib/{a,b}.ex`
- **THEN** the API responds `422` with an error on `policy.paths[<index>].glob`

#### Scenario: Double star inside a segment
- **WHEN** an admin writes a `paths` glob `lib/**.ex`
- **THEN** the API responds `422` with an error on `policy.paths[<index>].glob`

### Requirement: Policy responses show the effective settings
A policy version response MUST include under `data` the `version`, `previous_version`, the `policy` as written, the `effective` document with every default filled in, `note`, `written_by` (`user_id`, or null for version 0), `inserted_at`, `active_settings`: the dotted setting names that take effect in this server version, and `builtin_ignore_paths`: the globs the server ignores on top of `effective.evidence.ignore_paths`.

#### Scenario: Version response fields
- **WHEN** an `sk_` client reads version `1`
- **THEN** `data` has `version`, `previous_version`, `policy`, `effective`, `note`, `written_by`, `inserted_at`, `active_settings` and `builtin_ignore_paths`

### Requirement: Policy responses say whether strict authorization is available
Every review policy response (current version, one version, the version list and a write) SHALL include a top-level `strict_authorization` next to `data`: `available` when the server's producer binding can verify who produced a run, and `unavailable` otherwise. While it is `unavailable`, strict floors are advisory: a strict workflow's assessment is shown but never qualifies. The default binding SHALL verify nothing, so a server without a configured binding reports `unavailable`.

#### Scenario: Server with a producer binding
- **WHEN** any key reads the policy on a server whose producer binding offers strict authorization
- **THEN** the response has `strict_authorization` `available`

#### Scenario: Default binding
- **WHEN** any key reads the policy on a server with the default producer binding
- **THEN** the response has `strict_authorization` `unavailable`

#### Scenario: Version list
- **WHEN** a client lists policy versions
- **THEN** the response has `data`, `next_cursor` and `strict_authorization`

### Requirement: Active settings grow by phase
With `add-change-request-core`, `active_settings` SHALL hold every setting except `scenarios.*`, `evidence.ignore_paths`, `coverage.*` and `merge.*`. `add-change-request-grading` MUST add `scenarios.*`, `evidence.ignore_paths` and `coverage.*`, and `add-change-request-merge` MUST add `merge.*`, so a server that implements all four phases lists every setting. A setting missing from `active_settings` MUST NOT change any verdict.

#### Scenario: Later-phase settings are inactive
- **WHEN** a server that implements `add-change-request-core` and `add-change-request-grading` but not `add-change-request-merge` serves a version that sets `merge.regrade_merge_result` true
- **THEN** `active_settings` contains `claims.one_way_door`, `evidence.required_workflows` and `coverage.undriven_features` and does not contain `merge.regrade_merge_result`

#### Scenario: Inactive settings do not change verdicts
- **WHEN** a server that does not implement `add-change-request-merge` holds a leased change request whose lease `base` differs from its `merge_base`, and an admin writes a version that only sets `merge.regrade_merge_result` true
- **THEN** every recomputed verdict has the same `state` and `reasons` as before, with the new `policy_version`

#### Scenario: Merge settings are active
- **WHEN** a server that implements `add-change-request-merge` serves a policy version
- **THEN** `active_settings` contains every setting, including `merge.lease_ttl` and `merge.regrade_merge_result`

### Requirement: List policy versions
`GET /api/v1/projects/:project/review-policy/versions` SHALL return the project's stored versions newest first, keyset-paged with `limit` (1 to 200, default 50) and `cursor` (the previous page's `next_cursor`, null on the last page). A `limit` or `cursor` that breaks its rule MUST return `422` on that parameter.

#### Scenario: Paged history
- **WHEN** a project has versions `1` to `3` and a client lists with `limit=2`, then with the returned cursor
- **THEN** the first page has versions `3` and `2` and a `next_cursor`, and the second has version `1` and `next_cursor` null

### Requirement: Verdicts use the current policy version
Every verdict SHALL be computed with the project's current policy version at computation time and MUST record that version as `policy_version`. A change request cannot supply or override the policy.

#### Scenario: Version recorded
- **WHEN** a project's current policy version is `4` and a change request's verdict is computed
- **THEN** the verdict has `policy_version` `4`

### Requirement: Policy write bodies are strict JSON
The write body MUST follow the workflow-run upload rules with a 256 KiB default limit: over the limit returns `413`, a non-JSON Content-Type or a Content-Encoding other than `identity` returns `415`, malformed JSON returns `400`, and duplicate keys, U+0000 in a string, and non-integer numbers return `422`. Validation errors MUST NOT echo submitted values.

#### Scenario: Duplicate key
- **WHEN** an admin writes a body containing the key `policy` twice
- **THEN** the API responds `422` with `has a duplicate key` on `body` and stores nothing

#### Scenario: Malformed JSON
- **WHEN** an admin writes the body `{`
- **THEN** the API responds `400` and stores nothing

### Requirement: Review policy routes are in the OpenAPI document
Every review policy route SHALL be described in the OpenAPI document served at `/api/v1/openapi`, with its request body, success responses, and each error status it can return (`400`, `401`, `403`, `404`, `409`, `413`, `415` and `422` where they apply).

#### Scenario: Spec lists the routes
- **WHEN** a client fetches `/api/v1/openapi`
- **THEN** it describes reading the current policy, writing a version with `403` and `409`, listing versions, and showing a version

### Requirement: Diff-only outcome defaults to needs_review
When a policy omits `scenarios.diff_only`, including policy version 0, its `effective` document SHALL have `scenarios.diff_only` `needs_review`, so a policy written before this setting existed keeps its verdicts. `active_settings` MUST contain `scenarios.diff_only`.

#### Scenario: Older policy
- **WHEN** a client reads a policy version whose `scenarios` section has only `require_approved_intent` true
- **THEN** `effective.scenarios.diff_only` is `needs_review` and `policy` has no `diff_only` key

#### Scenario: Version 0
- **WHEN** a client reads the review policy of a project that never wrote one
- **THEN** `effective.scenarios.diff_only` is `needs_review` and `active_settings` contains `scenarios.diff_only`

### Requirement: The policy accepts coverage.ignore_paths
A `review-policy/1` document SHALL accept the optional key `coverage.ignore_paths`: a list of at most 100 globs under the same glob rules as `evidence.ignore_paths`. When it is omitted the effective value SHALL be version 0's value, also for a version stored before that value changed, and no stored version is rewritten. A value that is not such a list MUST be refused with `422` on that key. `active_settings` SHALL list `coverage.ignore_paths`.

### Requirement: coverage.ignore_paths leaves files out of the feature mapping
When the server maps a head's changed files to features, a file SHALL be left out of the mapping when its `path` and, for a rename or copy, its `old_path` each match a glob in `evidence.ignore_paths` or `coverage.ignore_paths`. A file left out of the mapping MUST NOT add an `unmapped_area` reason, MUST NOT map to a feature, MUST NOT appear in the verdict's coverage `unmapped_areas`, and MUST NOT be listed among the changed paths of an `undriven_feature` review item.

### Requirement: coverage.ignore_paths does not change evidence
`coverage.ignore_paths` MUST NOT change which runs count at a head, whether a diff set revision names the head, which `paths` entries match, or the changed file and line counts that `size` reads.

### Requirement: Goodflows change files are always ignored for evidence and coverage
The verdict SHALL treat `goodflows/specs/**/*.md` and `goodflows/changes/**/*.md` as part of every project's `evidence.ignore_paths`, whatever the current policy version lists, wherever `evidence.ignore_paths` applies: whether a verify run on an earlier commit counts for the head, whether a diff set names the head, and which changed files the coverage settings consider. A renamed or copied file SHALL be ignored only when its path and its old path each match an ignored glob. A policy MUST NOT be able to remove these globs; they MUST NOT count toward the limit of 100 globs; a policy that also lists them SHALL be accepted. `paths` entries SHALL still match these files. No stored policy version, verdict or merge report SHALL be rewritten. A review packet built after the deploy SHALL leave these files out of an `undriven_feature` item's paths, including for a verdict stored before. Required workflows SHALL still count only runs at the head commit.

#### Scenario: Own list without Markdown
- **WHEN** a project's policy sets `ignore_paths` to `["docs/**"]`, a final clean verify run graded the approved intent digest on `H1`, and the only commit after `H1` at head `H2` changes `goodflows/changes/add-login/change.md`
- **THEN** the run counts for the verdict at `H2`

### Requirement: Policy responses list the built-in ignored paths
Every policy version object SHALL carry `builtin_ignore_paths`, the globs the server always ignores, including version 0: in `data` of a single-version response and of a write's response, and in each element of `data` when versions are listed. `data.policy` and `data.effective` MUST NOT include them unless the policy itself lists them. The dashboard's review policy page SHALL list the built-in globs with the ignored paths, each marked as built in rather than set by the project.

#### Scenario: Version 0 lists the built-in paths
- **WHEN** a client reads version 0 of a project with no written policy
- **THEN** `data.builtin_ignore_paths` is `["goodflows/specs/**/*.md", "goodflows/changes/**/*.md"]` and `data.effective.evidence.ignore_paths` is `["docs/**", "**/*.md"]`

### Requirement: Ignored evidence paths also decide whether review answers carry
`evidence.ignore_paths` and the built-in ignore paths SHALL also decide whether review answers carry to a new head, as `change-request-review` "Answers carry across commits that touch only goodflows docs and ignored paths" requires. The OpenAPI descriptions of `evidence.ignore_paths` in the policy document and of `builtin_ignore_paths` in the policy version SHALL say so.

### Requirement: review.carry chooses how review answers carry
`review.carry` MUST be `identical_diff` or `unchanged_items`; any other value, or a null, MUST return `422` on `policy.review.carry` and store nothing. `identical_diff` SHALL carry answers only as `change-request-review` "Answers carry to a head with an identical diff" and "Answers carry across commits that touch only goodflows docs and ignored paths" require; `unchanged_items` SHALL also carry them as "Answers carry to a new head when the item did not change" requires. `active_settings` SHALL contain `review.carry`, and the OpenAPI document and the dashboard's review policy page SHALL describe it.

### Requirement: The review policy page shows required jobs and says when they are advisory
The dashboard's review policy page SHALL list `evidence.required_jobs` with each workflow's job names, or `none` when the policy sets none. When the policy has required jobs and the server's producer binding does not offer strict authorization (`GoodFlows.WorkflowRuns.Producer.strict_available?/0` is false), the page MUST show a notice that strict job floors are advisory on this server and cannot authorize a merge.

#### Scenario: Advisory floors
- **WHEN** a member opens the review policy page of a project whose policy sets `evidence.required_jobs` `{"backend": ["test"]}` on a server without producer verification
- **THEN** the page lists `backend` with `test` and shows the notice that strict job floors are advisory and cannot authorize a merge

#### Scenario: No required jobs
- **WHEN** the policy sets no `evidence.required_jobs`
- **THEN** the page shows `none` for them and no advisory notice

### Requirement: The policy names an orchestrator and its limits
`orchestrator.user_id` SHALL name the one member of the project's account who is the project's orchestrator. `approve_changes` MUST be `none`, `small_two_way`, `two_way` or `any`; `merge` MUST be `none`, `two_way` or `any`; `answer_questions` and `answer_reviews` MUST each be `none`, `ordinary` or `any`. Any other value MUST return `422` on that key and store nothing. The effective document SHALL leave `user_id` out when the policy writes none. Without a `user_id` the project has no orchestrator and the other keys SHALL have no effect. The limits SHALL bind the orchestrator's member in that project whichever key, dashboard session or MCP client it uses, in addition to `scenarios.approver`, and SHALL bind no other member. `active_settings` SHALL list the section's settings, and the dashboard's review policy page SHALL show them.

### Requirement: An owner or admin cannot be the orchestrator
A policy write whose `orchestrator.user_id` is not a member of the project's account, or is an owner or admin of it, MUST return `422` on `policy.orchestrator.user_id` and store nothing, except that an exact retry of the current version SHALL still return `200` with it. While the current policy's orchestrator is an owner or admin, the server SHALL refuse every decision the four limits cover from that member with `403` and `errors.error` `orchestrator_forbidden`, whatever the limits say, and record nothing.

### Requirement: get_review_policy reads the policy over MCP
The MCP tool `get_review_policy` SHALL take `project` and an optional `version`, need the scope `mcp:read`, and return to any member of the account what the API returns to an `sk_` key for that version, or for the current version when none is given, `strict_authorization` included. An unknown project or version SHALL be a tool error.

### Requirement: set_review_policy writes the policy over MCP
The MCP tool `set_review_policy` SHALL take `project`, `previous_version`, `policy` and `note`, all required, SHALL refuse any other argument, and SHALL write the whole policy under the API's validation, retry and version conflict rules, with the same effect on verdicts, returning the version as `get_review_policy` does. It SHALL be allowed only to an owner or admin of the account, checked when the call runs. The version's `policy_version_created` event SHALL have `channel` `mcp`. A refused write SHALL be a tool error that stores nothing and records no event; a version conflict's error SHALL name the current version, and a validation error SHALL name the same paths the API's `422` names, without echoing submitted values.

### Requirement: MCP policy writes keep the API's input limits
`set_review_policy` SHALL refuse arguments that, as compact JSON, are larger than the API's policy body limit (262,144 bytes by default) or nested deeper than the API allows, any integer the API refuses for its size, and any string or key in `policy` or `note` that holds U+0000. Each of these refusals SHALL name the argument at fault. The exception is a call that meets one of the MCP server's own limits: 1,000,000 bytes for the request as sent, 64 levels of nesting for the arguments, and the memory and time the server has for decoding, holding and checking requests, which calls made at the same time share. The server SHALL refuse such a call before the tool runs, and MAY answer with an HTTP error in place of a tool error and leave the argument out. Duplicate keys SHALL NOT be detected over MCP. Every policy these limits accept SHALL be returned in full by both tools.

### Requirement: Policy writes over MCP need the mcp:policy scope
`set_review_policy` SHALL need the OAuth scope `mcp:policy`, which SHALL imply no other scope and be implied by none. The server SHALL list it among the scopes it supports, and the consent screen and the dashboard's how-to page SHALL show it as its own entry. A call whose token has another MCP scope but not this one SHALL be refused as other calls without their tool's scope are, naming `mcp:policy`. Access and refresh tokens issued before this change SHALL NOT gain it. A JSON-RPC batch SHALL count as one request that needs the scopes of all its calls, and a `tools/call` that does not name its tool as text SHALL need every MCP scope. When the token has at least one MCP scope, the challenge of a request refused for a tool's scope SHALL name, in `scope`, every scope the request is missing and every MCP scope the token already has, and its description SHALL name only the missing scopes.

### Requirement: Clients are not told to ask for mcp:policy at sign-in
An OAuth authorization request that names no scope SHALL be treated as asking for `mcp:read` and `mcp:write`. The MCP endpoint's challenge to a request with no valid token, or with a token that has no MCP scope, SHALL name `mcp:read` and `mcp:write` and SHALL NOT name `mcp:policy`.

### Requirement: The member chooses mcp:policy on the consent screen
For personal consent the consent screen SHALL offer `mcp:policy` as a checkbox of its own for every client, under the same rules as the `mcp:decide` checkbox: when it starts ticked, when an earlier choice counts, and what the issued and refreshed tokens carry. The two boxes SHALL be independent: choosing or remembering one SHALL NOT change the other. Service consent SHALL never offer or issue `mcp:policy`.

### Requirement: The policy can require and judge code reviews
`code_review.required` and `code_review.cover_head` MUST be booleans, `code_review.failed_outcome` MUST be `ignore`, `needs_review` or `blocked`, and `code_review.max_failed` MUST be an integer from 1 to 10. Any other value MUST return `422` on that key and store nothing. `active_settings` SHALL list the four settings, and the OpenAPI document, the MCP policy tools and the dashboard's review policy page SHALL describe or show them.

### Requirement: Policy and service assignments change together
Every policy writer including REST, CLI and MCP SHALL treat naming an active service member as assigning it orchestrator on that project. Reject newly naming a suspended, revoked or foreign service. While service access is off, every policy write, from the dashboard page, REST, CLI or MCP, refuses to newly name a service account as orchestrator, with an error that says service access is off and to ask an operator to turn it on. The service accounts page shows a notice that service access is off. Replacing or clearing the selection removes the outgoing service assignment unless explicitly demoting it to read only. Replacing a human never removes their membership. Assignment edits SHALL update only orchestrator.user_id when that selection changes, preserving unrelated policy settings. Commit the assignment, versioned policy change and removal of only that project's entries across all grants for changed roles atomically. Reject conflicting stale writes under existing policy version rules. Unchanged roles and exact retries SHALL NOT invalidate grants. Existing human selections remain valid.
