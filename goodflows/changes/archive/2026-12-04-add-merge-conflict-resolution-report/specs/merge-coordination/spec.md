## ADDED Requirements

### Requirement: A lease holder reports a conflict resolution
Refs: D1, D10, D13, D14, D16, D18, D20, G1
`PUT /api/v1/projects/:project/merge-leases/:lease_id/resolution` SHALL take a body with exactly `commit` (the merged commit that holds the resolution, 40 or 64 lowercase hex characters), `paths` (1 to 10,000 unique repo-relative paths of 1 to 4,096 bytes without control characters: every path where the merged commit differs from the automatic merge) and `patch_id` (40 or 64 lowercase hex characters, or null: the `git patch-id --stable` of the diff from the automatic merge result to `commit`, limited to `paths`, which the server treats as opaque). A missing or malformed key, or any other key, MUST return `422` on that key, or on `body` when the key is not 1 to 64 letters, digits or underscores, without echoing submitted values. A body larger than the Git facts body limit MUST return `413`. The lease MUST be active and unexpired (else `409` `lease_not_active`) and its `head` MUST equal the change request's head (else `409` `stale_head` with the current `head`). On success the API SHALL store the report as the change request's resolution at the lease's `head` and `base`, replacing any earlier one, and respond `200` with `lease_id`, `change_request`, `head`, `base`, `commit`, `paths`, `patch_id` and `reported_at`. A report whose `head`, `base`, `commit`, `paths` and `patch_id` equal the stored resolution's MUST change nothing, record no event, and respond with the stored `lease_id` and `reported_at`; `paths` SHALL be compared as a set and returned sorted. A report MUST be serialized with heartbeats, releases, merge reports and closes of the same change request, so a report that races a merge report either lands first or returns `409` `lease_not_active`, and with storing a workflow run whose `source.commit` is the report's `commit`, so the verdict always sees both.

### Requirement: A reported resolution applies until the next acquire
Refs: D1, D8, D15
A change request's stored resolution SHALL apply while the change request is `draft` or `open`, its head equals the resolution's `head`, and no lease was acquired for it after the report. It MUST keep applying after its lease is released or expires, so a person can answer its items. A new head, a retarget, a close, or any later acquire MUST stop it applying; the client reports again under the new lease. The verdict SHALL be recomputed in the transaction that makes a resolution start or stop applying.

### Requirement: Resolved paths that match a review-gated glob need review
Refs: D3, D4, G1, G3, A1
While a resolution applies, for each policy `paths` entry whose outcome is not `ignore` and whose glob matches at least one resolved path, the verdict SHALL add a `merge_conflict_resolved` reason with that entry's outcome and subject `[<glob>, <key>, <each matched resolved path, sorted>...]`, one flat list of strings in that order, where `<key>` is the resolution's `patch_id`, or `commit:<commit>` when `patch_id` is null. A glob SHALL match a resolved path as it matches a diff path for `path_match`. Resolved paths that match no such entry add no reason through this rule. The reason adds to the verdict's other rules, including `path_match` on the same glob, and never replaces them.

### Requirement: Resolved paths in a driven feature need review
Refs: D2, D3, D4
While a resolution applies, for each feature of the current feature index that a resolved path maps to, under the feature-index rule for mapping changed files to features, and that a verify run counted for the change request at its head drove with `result` `passed`, the verdict SHALL add a `merge_conflict_resolved` reason with outcome `needs_review` and subject `["feature:<id>", <key>, <each mapped resolved path, sorted>...]`, one flat list of strings in that order, `<key>` as for the glob rule. A mapped feature that no counted run drove adds no reason through this rule.

### Requirement: Required workflows gate a resolved merge commit
Refs: D3, D5, D10, G2
While a resolution applies, for each name in `evidence.required_workflows` the server SHALL look at stored workflow runs of the project with that `workflow`, `source.commit` equal to the resolution's `commit`, and `source.dirty` not true. With no such run, or a newest run (by `started_at`, then `run_id`) that is `cancelled`, it MUST add `merge_result_workflow_missing` (`pending`, subject `[<name>]`). A newest run that `failed` MUST add `merge_result_workflow_failed` (`blocked`, subject `[<name>]`). Without an applying resolution neither rule fires, whether or not the base moved. Storing a workflow run whose `source.commit` is the `commit` of an applying resolution SHALL recompute that change request's verdict in the same transaction.

### Requirement: A heartbeat while the verdict needs review releases the lease
Refs: D6, A2
A heartbeat on an active, unexpired lease whose change request's verdict is `needs_review` SHALL mark the lease `released` with `release_reason: "needs_review"`, free the slot, record `lease_released`, recompute the verdict, commit those changes, and respond `409` with `error: "needs_review"`. A `pending` or `blocked` verdict MUST NOT release a lease this way. The default `merge.lease_ttl` stays 10 minutes.

## MODIFIED Requirements

### Requirement: Lease routes require a private key and a project
Refs: D1
`POST /api/v1/projects/:project/change-requests/:number/merge-lease`, `POST /api/v1/projects/:project/merge-leases/:lease_id/heartbeat`, `DELETE /api/v1/projects/:project/merge-leases/:lease_id` and `PUT /api/v1/projects/:project/merge-leases/:lease_id/resolution` SHALL require a valid `sk_` key of the project's account. Missing, expired or revoked keys MUST return `401`, `pk_` and `ck_` keys `403`, an unknown project or change request `404`. Any `sk_` key of the account that names a lease ID MAY heartbeat it, release it, or report a resolution under it.

#### Scenario: Public key cannot acquire

- **WHEN** a client with a `pk_` key posts to `/api/v1/projects/goodcases/change-requests/42/merge-lease`
- **THEN** the API responds `403` and no lease is created

#### Scenario: Cache key cannot heartbeat

- **WHEN** a client with a `ck_` key bound to project `goodcases` heartbeats an active lease of that project
- **THEN** the API responds `403` and the lease's `expires_at` is unchanged

#### Scenario: Unknown change request

- **WHEN** a client with an `sk_` key acquires a lease for CR 999 in a project whose highest number is 60
- **THEN** the API responds `404` and no lease is created

#### Scenario: Revoked key cannot heartbeat

- **WHEN** a client with a revoked key heartbeats an active lease
- **THEN** the API responds `401` and the lease's `expires_at` is unchanged

#### Scenario: Another member's key releases a lease

- **WHEN** CR 42 holds lease `L1` acquired with Ada's `sk_` key and a client with Ben's `sk_` key on the same account deletes `L1`
- **THEN** the API responds `204` and the slot is free

### Requirement: Acquiring a lease requires an open, mergeable change request at the named head
Refs: D8, D15
An acquire body SHALL carry `head` and `base`, each a SHA of 40 or 64 lowercase hex characters; `base` is the target branch commit the client will merge onto. A missing or malformed value MUST return `422` on that field. The change request MUST be `open` (else `409` `not_open`), `head` MUST equal its last reported head (else `409` `stale_head`), and its verdict MUST be `mergeable` (else `409` `not_mergeable` with the verdict `state`). When a resolution applies to the change request, the verdict checked SHALL be the one recomputed in the acquire's transaction without that resolution and without a lease, and a successful acquire ends the resolution.

#### Scenario: Acquire succeeds

- **WHEN** CR 42 is `open`, its head is `a1b2c3d` with verdict `mergeable`, and a client posts `{"head": "a1b2c3d…", "base": "9f8e7d6…"}` to its merge-lease route while `main` has no active lease
- **THEN** the API responds `201` with `id`, `change_request: 42`, `target_branch: "main"`, `head`, `base`, `state: "active"`, `acquired_at`, and `expires_at` ten minutes after `acquired_at` under the default policy

#### Scenario: Draft change request

- **WHEN** CR 42 is `draft` with a `mergeable` verdict and a client acquires a lease for it
- **THEN** the API responds `409` with `error: "not_open"` and no lease is created

#### Scenario: Head moved

- **WHEN** CR 42's last reported head is `b2c3d4e` and a client acquires with `head` `a1b2c3d`
- **THEN** the API responds `409` with `error: "stale_head"` and the current `head` `b2c3d4e`

#### Scenario: Verdict needs review

- **WHEN** CR 42 is `open` at the named head with verdict `needs_review`
- **THEN** the API responds `409` with `error: "not_mergeable"` and `state: "needs_review"`

#### Scenario: Malformed base

- **WHEN** a client acquires with `base` `main`
- **THEN** the API responds `422` with an error on `base` and no lease is created

### Requirement: A heartbeat extends a lease
Refs: D6
`POST /api/v1/projects/:project/merge-leases/:lease_id/heartbeat` on an active, unexpired lease whose change request's verdict is not `needs_review` SHALL set `expires_at` to the time of the heartbeat plus the lease's TTL and respond `200` with the lease. There is no overall cap on how long heartbeats keep a lease. A heartbeat naming an unknown, released or expired lease ID MUST return `409` with `error: "lease_not_active"`.

#### Scenario: Heartbeat extends

- **WHEN** lease `L1` with a 10-minute TTL expires at `12:10:00Z` and a heartbeat arrives at `12:08:00Z`
- **THEN** the API responds `200` with `expires_at` `12:18:00Z`

#### Scenario: Heartbeats past the first hour

- **WHEN** a client has heartbeated lease `L1` every 5 minutes for 2 hours
- **THEN** the next heartbeat responds `200` and extends `expires_at` by the TTL

#### Scenario: Heartbeat after expiry

- **WHEN** lease `L1` expired at `12:10:00Z` and a heartbeat for `L1` arrives at `12:10:30Z`, before the expiry job ran
- **THEN** the API responds `409` with `error: "lease_not_active"` and `expires_at` is unchanged

#### Scenario: Wrong lease ID

- **WHEN** a client heartbeats lease ID `7c0e5a1e-0000-4000-8000-000000000000`, which names no lease of the project
- **THEN** the API responds `409` with `error: "lease_not_active"`

### Requirement: A held lease survives a verdict change
Refs: D6, A2
A verdict that changes away from `mergeable` while a lease is held SHALL NOT release or expire the lease, except that a heartbeat while the verdict is `needs_review` releases it. The lease stays active until heartbeats stop, a heartbeat finds the verdict `needs_review`, it is released, the merge is reported, or the change request is closed; the client reads the changed verdict.

#### Scenario: Required workflow fails while leased

- **WHEN** CR 42 holds active lease `L1` and a failed run of a required workflow is uploaded for its head
- **THEN** `L1` is still `active`, a heartbeat on `L1` responds `200`, and CR 42's verdict is `blocked`

### Requirement: Merge-result verify runs decide the merge-result check
Refs: D9
A verify run SHALL count for the check when it is final and clean, its `merge_result.base` equals the lease's `base`, while a reported resolution applies its `merge_result.commit` equals that resolution's `commit`, and its scenario set digest is one the verdict grades at the head. Per Must scenario of each such set, the newest counted run's result is used. All `passed` clears the check; each `failed` or `not_run` Must adds a `blocked` reason `merge_result_failed` (`subject` `[<source>, <id>]`); no counted run keeps it `pending` with `merge_result_ungraded`.

#### Scenario: Passing merge-result run

- **WHEN** CR 42's lease has `base` `0a1b2c3` and a final, clean run with `merge_result.base` `0a1b2c3` on its approved intent set passes every Must
- **THEN** the merge-result check passes and, with no other reasons, CR 42's verdict is `mergeable`

#### Scenario: Failing Must on the merge result

- **WHEN** a final, clean run with `merge_result.base` `0a1b2c3` on CR 42's approved intent set reports Must scenario `S2` as `failed`
- **THEN** CR 42's verdict is `blocked` with a reason whose `rule` is `merge_result_failed` and whose `subject` is `["intent", "S2"]`

#### Scenario: Run against an older base

- **WHEN** CR 42's lease has `base` `0a1b2c3` and the only merge-result run names `merge_result.base` `9f8e7d6`
- **THEN** CR 42's verdict stays `pending` with a `merge_result_ungraded` reason whose `subject` is `["0a1b2c3…"]`

#### Scenario: Dirty merge-result run

- **WHEN** a merge-result run with `merge_result.base` equal to the lease's base has `source.dirty: true`
- **THEN** it does not count and the verdict stays `pending` with `merge_result_ungraded`

#### Scenario: Merge-result run does not grade the branch

- **WHEN** a merge-result run passes every Must for CR 42 and no branch run counts at the head
- **THEN** the branch scenario rules of CR 42's verdict are unaffected by that run

### Requirement: Merge lease routes are in the OpenAPI document
Refs: D1, D3, D6, D7, D12
The OpenAPI document SHALL describe the acquire, heartbeat, release and resolution routes with their request bodies, the lease and resolution responses, the `409` bodies with their `error` values (`not_open`, `stale_head`, `not_mergeable`, `slot_taken`, `lease_not_active`, `needs_review`), and the `401`, `403`, `404` and `422` responses. It SHALL also list the `merge_conflict_resolved`, `merge_result_workflow_missing` and `merge_result_workflow_failed` reason rules, the `merge_conflict_resolved` item kind, the `merge_resolution_reported` event type with its payload, `needs_review` among `release_reason` values, and the merge record's `conflict_resolved` and `resolution`.

#### Scenario: OpenAPI lists the acquire conflict

- **WHEN** a client fetches the OpenAPI document
- **THEN** the acquire operation lists a `409` response whose schema includes `error` and `holder` with `change_request` and `expires_at`
