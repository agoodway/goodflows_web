# merge-coordination Specification

## Purpose

Coordinates merges onto a target branch through one leased merge slot per project and target branch, and requires passing evidence for the merge result when the base moved since grading. The server never merges; clients hold the lease while they merge on their Git host.

## Requirements

### Requirement: One merge slot per project and target branch

Each project SHALL have at most one active merge lease per target branch. Two acquires for the same project and target branch MUST NOT both succeed, even when they arrive at the same time. Leases on different target branches, or on the same branch name in different projects, MUST NOT affect each other.

#### Scenario: Concurrent acquires on one branch

- **WHEN** two clients acquire a lease at the same time, one for CR 42 and one for CR 57, both targeting `main` in project `goodcases`
- **THEN** exactly one request responds `201` and the other responds `409`

#### Scenario: Different target branches

- **WHEN** CR 42 targeting `main` holds a lease and a client acquires a lease for CR 58 targeting `release/1.2` in the same project
- **THEN** the API responds `201` for CR 58

#### Scenario: Same branch in another project

- **WHEN** CR 42 of project `goodcases` holds a lease on `main` and a client acquires a lease for CR 3 targeting `main` in project `goodflows`
- **THEN** the API responds `201` for CR 3

### Requirement: Lease routes require a private key and a project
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
An acquire body SHALL carry `head` and `base`, each a SHA of 40 or 64 lowercase hex characters; `base` is the target branch commit the client will merge onto. A missing or malformed value MUST return `422` on that field. The change request MUST be `open` (else `409` `not_open`), `head` MUST equal its last reported head (else `409` `stale_head`), and its verdict MUST be `mergeable` (else `409` `not_mergeable` with the verdict `state`). The verdict checked MUST be recomputed for the acquire, never read from the stored verdict, and a refused acquire MUST still store the recomputed verdict. When a resolution applies to the change request, the verdict checked SHALL be the one recomputed in the acquire's transaction without that resolution and without a lease, and a successful acquire ends the resolution.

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

### Requirement: A lease lasts the policy's lease TTL

A new lease SHALL expire `merge.lease_ttl` after it is acquired, using the policy version current at acquire time; the default is 10 minutes. The lease SHALL store the change request, head, base, target branch, the holder's membership and key, and `expires_at`.

#### Scenario: Custom TTL

- **WHEN** the project's current policy sets `merge.lease_ttl = "3m"` and a client acquires a lease at `12:00:00Z`
- **THEN** the lease's `expires_at` is `12:03:00Z`

### Requirement: A taken slot returns 409 with the holder and expiry

When the slot for the change request's project and target branch holds an active, unexpired lease, an acquire SHALL return `409` with `error: "slot_taken"`, `holder.change_request` (its number) and `holder.expires_at`. The response MUST NOT include the holder's lease ID. A retry by the same key for the same CR and head MUST return `200` with that lease before checking the queue. Acquire alone never joins. Without a live holder, every CR other than the ready first CR, including the first CR while it is still waiting, SHALL receive `409` with `errors.error` `slot_taken`, `errors.next_change_request` naming the first CR (itself when it is that CR) and `errors.position` only if the caller is queued, without `holder`. This includes the gap before promotion. An empty queue leaves acquisition unchanged.

#### Scenario: Slot held by another change request

- **WHEN** CR 42 holds an active lease on `main` until `12:10:00Z` and a client acquires a lease for CR 57 targeting `main`
- **THEN** the API responds `409` with `error: "slot_taken"`, `holder.change_request: 42`, `holder.expires_at: "…T12:10:00Z"`, and no `id`

#### Scenario: Retry by the holder

- **WHEN** CR 42 holds lease `L1` acquired with key K and a client with key K acquires again for CR 42 with the same `head`
- **THEN** the API responds `200` with lease `L1` and its `expires_at` is unchanged

#### Scenario: Retry with a different key

- **WHEN** CR 42 holds lease `L1` acquired with key K and a client with another key acquires for CR 42
- **THEN** the API responds `409` with `error: "slot_taken"` and `holder.change_request: 42`

### Requirement: An acquire that keeps losing races reports the current state

An acquire whose slot moves between reading the change request and locking it (a concurrent retarget, or a slot holder that changes) SHALL be retried. When every attempt loses such a race, the API SHALL re-read the change request and return `409` `not_open` or `stale_head` for its current state, else `slot_taken`.

#### Scenario: Retargeted on every attempt

- **WHEN** CR 57 is `open` at the named head and is retargeted concurrently with each attempt of an acquire, and its current target branch has no active lease
- **THEN** the API responds `409` with `error: "slot_taken"` and no `holder`

#### Scenario: Closed or moved head during the races

- **WHEN** CR 57 is retargeted concurrently with each attempt of an acquire and, by the last, is `closed` or has a new head
- **THEN** the API responds `409` with `error: "not_open"`, or `error: "stale_head"` with the current `head`

### Requirement: The holder after lost races is a live lease of another client

When an acquire answers from the re-read change request after losing every race, `holder` MUST be present only when its current slot has an active, unexpired lease. When that lease is the caller's own (same key, change request and head), the API MUST return `200` with it.

#### Scenario: Expired or own lease on the final branch

- **WHEN** CR 57 is retargeted concurrently with each attempt of an acquire onto a branch whose only active lease is past `expires_at`, or is its own lease taken with the same key at the same head
- **THEN** the API responds `409` with `error: "slot_taken"` and no `holder`, or `200` with that lease

### Requirement: A heartbeat extends a lease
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

### Requirement: Releasing a lease frees the slot

`DELETE /api/v1/projects/:project/merge-leases/:lease_id` on an active, unexpired lease SHALL mark it `released` with `release_reason: "released"`, free the slot, leave the change request in its state, and respond `204`. Releasing an unknown, released or expired lease ID MUST return `409` with `error: "lease_not_active"`.

#### Scenario: Release then acquire

- **WHEN** CR 42 releases lease `L1` on `main` and a client then acquires a lease for CR 57 targeting `main`
- **THEN** the release responds `204`, CR 42 stays `open`, and the acquire responds `201`

#### Scenario: Release twice

- **WHEN** a client releases lease `L1` a second time
- **THEN** the API responds `409` with `error: "lease_not_active"`

### Requirement: A merge report naming the lease frees the slot

A merge report for a change request SHALL accept an optional `lease_id`. When it names the change request's active, unexpired lease, the merge is recorded as leased and the lease becomes `released` with `release_reason: "merged"`. A merge report for a change request that holds an active lease MUST release that lease with `release_reason: "merged"` whether or not it names it. The verdict recorded with the merge, and `merge.merged_without_mergeable_verdict`, MUST come from a recompute in the report's transaction while any lease and resolution still apply.

#### Scenario: Leased merge

- **WHEN** CR 42 holds active lease `L1` and the client reports CR 42 merged with `lease_id` `L1` and merged commit `c3d4e5f`
- **THEN** CR 42 becomes `merged` with `merge.merged_without_lease` false, `L1` is `released` with `release_reason: "merged"`, and the slot on `main` is free

#### Scenario: Merge report omits the held lease

- **WHEN** CR 42 holds active lease `L1` and the client reports CR 42 merged without `lease_id`
- **THEN** CR 42 becomes `merged` with `merge.merged_without_lease` true and `L1` is `released` with `release_reason: "merged"`

#### Scenario: Merge release keeps the merged verdict

- **WHEN** CR 42's verdict at merge is `pending` with `merge_result_ungraded` and the merge report releases its lease
- **THEN** the verdict is not recomputed, and `merge.verdict_state` is `pending` with `merge_result_ungraded` in `merge.reasons`

### Requirement: Closing a change request frees its slot

When a change request that holds an active lease moves to `closed`, the lease SHALL become `released` with `release_reason: "closed"` in the same transaction, and the slot MUST be free.

#### Scenario: Close while holding the lease

- **WHEN** CR 42 holds active lease `L1` on `main` and a client closes CR 42
- **THEN** `L1` is `released` with `release_reason: "closed"` and an acquire for CR 57 targeting `main` responds `201`

### Requirement: Expired leases free the slot

A lease past its `expires_at` SHALL NOT hold the slot: an acquire on that slot MUST succeed as if it were free. A periodic job, run by one node of the cluster at a time at least every 60 seconds, SHALL mark every active lease past its `expires_at` as `expired`. Expiry MUST leave the change request's state unchanged, and each lease MUST expire exactly once.

#### Scenario: Holder stops heartbeating

- **WHEN** lease `L1` for CR 42 expires at `12:10:00Z` and no heartbeat arrives
- **THEN** by `12:11:00Z` `L1` is `expired` and CR 42 is still `open`

#### Scenario: Acquire before the job runs

- **WHEN** lease `L1` on `main` expired at `12:10:00Z`, the expiry job has not run, and a client acquires for CR 57 targeting `main` at `12:10:05Z`
- **THEN** the API responds `201` for CR 57 and `L1` is `expired`

#### Scenario: Two nodes running

- **WHEN** two application nodes are running and lease `L1` passes its `expires_at`
- **THEN** `L1` is marked `expired` once and exactly one `lease_expired` event is recorded for it

### Requirement: A held lease survives a verdict change
A verdict that changes away from `mergeable` while a lease is held SHALL NOT release or expire the lease, except that a heartbeat while the verdict is `needs_review` releases it. The lease stays active until heartbeats stop, a heartbeat finds the verdict `needs_review`, it is released, the merge is reported, or the change request is closed; the client reads the changed verdict.

#### Scenario: Required workflow fails while leased

- **WHEN** CR 42 holds active lease `L1` and a failed run of a required workflow is uploaded for its head
- **THEN** `L1` is still `active`, a heartbeat on `L1` responds `200`, and CR 42's verdict is `blocked`

### Requirement: Merge-result grading is required when the base moved

While a change request holds an active lease, the current policy sets `merge.regrade_merge_result = true`, the lease's `base` differs from the `merge_base` of the head's `git-facts` report, and the verdict grades at least one scenario set at the head, the verdict SHALL include the merge-result check. Otherwise the check MUST NOT apply, so a change request graded without scenario sets, such as one under policy version 0 with no set uploaded, is never held for a merge-result run it cannot have. The check adds to the verdict's other rules and never replaces them.

#### Scenario: Base moved

- **WHEN** CR 42's verdict grades an intent set, its `git-facts` names `merge_base` `9f8e7d6`, regrading is on, and CR 42 acquires a lease with `base` `0a1b2c3`
- **THEN** CR 42's verdict becomes `pending` with a reason whose `rule` is `merge_result_ungraded`

#### Scenario: Base moved without a scenario set

- **WHEN** CR 42 is `mergeable` under policy version 0 with no scenario set, its `git-facts` names `merge_base` `9f8e7d6`, and CR 42 acquires a lease with `base` `0a1b2c3`
- **THEN** CR 42's verdict stays `mergeable` with no reasons

#### Scenario: Base unchanged

- **WHEN** CR 42's `git-facts` names `merge_base` `9f8e7d6` and CR 42 acquires a lease with `base` `9f8e7d6`
- **THEN** CR 42's verdict stays `mergeable`

#### Scenario: Regrading off

- **WHEN** the current policy sets `merge.regrade_merge_result = false` and CR 42 acquires a lease with a base different from its `merge_base`
- **THEN** CR 42's verdict stays `mergeable`

#### Scenario: Lease ends

- **WHEN** CR 42's verdict is `pending` with `merge_result_ungraded` and its lease is released through the release route or expires
- **THEN** the verdict is recomputed without the merge-result check

### Requirement: Merge-result verify runs decide the merge-result check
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

### Requirement: Merge policy settings take effect

From this phase `merge.lease_ttl` and `merge.regrade_merge_result` SHALL take effect, and the policy's `active_settings` MUST include both, as the review-policy capability requires.

#### Scenario: Merge settings reported active

- **WHEN** a client reads the project's review policy
- **THEN** `active_settings` includes `merge.lease_ttl` and `merge.regrade_merge_result`

### Requirement: Merge lease routes are in the OpenAPI document
The OpenAPI document SHALL describe the acquire, heartbeat, release and resolution routes with their request bodies, the lease and resolution responses, the `409` bodies with their `error` values (`not_open`, `stale_head`, `not_mergeable`, `slot_taken`, `lease_not_active`, `needs_review`), and the `401`, `403`, `404` and `422` responses. It SHALL also list the `merge_conflict_resolved`, `merge_result_workflow_missing` and `merge_result_workflow_failed` reason rules, the `merge_conflict_resolved` item kind, the `merge_resolution_reported` event type with its payload, `needs_review` among `release_reason` values, and the merge record's `conflict_resolved` and `resolution`.

#### Scenario: OpenAPI lists the acquire conflict

- **WHEN** a client fetches the OpenAPI document
- **THEN** the acquire operation lists a `409` response whose schema includes `error` and `holder` with `change_request` and `expires_at`

### Requirement: A lease holder reports a conflict resolution
`PUT /api/v1/projects/:project/merge-leases/:lease_id/resolution` SHALL take a body with exactly `commit` (the merged commit that holds the resolution, 40 or 64 lowercase hex characters), `paths` (1 to 10,000 unique repo-relative paths of 1 to 4,096 bytes without control characters: every path where the merged commit differs from the automatic merge) and `patch_id` (40 or 64 lowercase hex characters, or null: the `git patch-id --stable` of the diff from the automatic merge result to `commit`, limited to `paths`, which the server treats as opaque). A missing or malformed key, or any other key, MUST return `422` on that key, or on `body` when the key is not 1 to 64 letters, digits or underscores, without echoing submitted values. A body larger than the Git facts body limit MUST return `413`. The lease MUST be active and unexpired (else `409` `lease_not_active`) and its `head` MUST equal the change request's head (else `409` `stale_head` with the current `head`). On success the API SHALL store the report as the change request's resolution at the lease's `head` and `base`, replacing any earlier one, and respond `200` with `lease_id`, `change_request`, `head`, `base`, `commit`, `paths`, `patch_id` and `reported_at`. A report whose `head`, `base`, `commit`, `paths` and `patch_id` equal the stored resolution's MUST change nothing, record no event, and respond with the stored `lease_id` and `reported_at`; `paths` SHALL be compared as a set and returned sorted. A report MUST be serialized with heartbeats, releases, merge reports and closes of the same change request, so a report that races a merge report either lands first or returns `409` `lease_not_active`, and with storing a workflow run whose `source.commit` is the report's `commit`, so the verdict always sees both.

### Requirement: A reported resolution applies until the next acquire
A change request's stored resolution SHALL apply while the change request is `draft` or `open`, its head equals the resolution's `head`, and no lease was acquired for it after the report. It MUST keep applying after its lease is released or expires, so a person can answer its items. A new head, a retarget, a close, or any later acquire MUST stop it applying; the client reports again under the new lease. The verdict SHALL be recomputed in the transaction that makes a resolution start or stop applying.

### Requirement: Resolved paths that match a review-gated glob need review
While a resolution applies, for each policy `paths` entry whose outcome is not `ignore` and whose glob matches at least one resolved path, the verdict SHALL add a `merge_conflict_resolved` reason with that entry's outcome and subject `[<glob>, <key>, <each matched resolved path, sorted>...]`, one flat list of strings in that order, where `<key>` is the resolution's `patch_id`, or `commit:<commit>` when `patch_id` is null. A glob SHALL match a resolved path as it matches a diff path for `path_match`. Resolved paths that match no such entry add no reason through this rule. The reason adds to the verdict's other rules, including `path_match` on the same glob, and never replaces them.

### Requirement: Resolved paths in a driven feature need review
While a resolution applies, for each feature of the current feature index that a resolved path maps to, under the feature-index rule for mapping changed files to features, and that a verify run counted for the change request at its head drove with `result` `passed`, the verdict SHALL add a `merge_conflict_resolved` reason with outcome `needs_review` and subject `["feature:<id>", <key>, <each mapped resolved path, sorted>...]`, one flat list of strings in that order, `<key>` as for the glob rule. A mapped feature that no counted run drove adds no reason through this rule.

### Requirement: Required workflows gate a resolved merge commit
While a resolution applies, for each name in `evidence.required_workflows` the server SHALL judge the workflow's runs on the resolution's `commit` by the same rules as on the head (`change-requests`, legacy or strict), store the judgements in `inputs.resolution_workflow_evidence`, and add `merge_result_workflow_missing` (`pending`, subject `[<name>]`) for `missing`, `merge_result_workflow_failed` (`blocked`, subject `[<name>]`) for `failed` and `merge_result_workflow_unqualified` (`pending`, subject `[<name>, <detail>]`) for `unqualified`. Without an applying resolution neither rule fires, whether or not the base moved. Storing a workflow run whose `source.commit` is the `commit` of an applying resolution SHALL recompute that change request's verdict in the same transaction.

#### Scenario: A late failure on the resolved commit
- **WHEN** a resolution applies with commit `M`, a qualifying `ci` run passed on `M` at 10:00, and a full `ci` run failed on `M` at 10:05
- **THEN** the verdict has `merge_result_workflow_failed` for `ci`

### Requirement: Merge authorization is rechecked, never cached
Acquiring a lease and reporting a merge SHALL recompute the verdict first, so a run stored, a policy version written or a producer binding revoked since the last recompute decides the answer.

#### Scenario: A revoked producer refuses the lease
- **WHEN** CR 42 was `mergeable` on a strict workflow's qualifying run and the producer binding of that run is then revoked
- **THEN** acquiring a lease returns `409` `not_mergeable`, and the stored verdict has `required_workflow_unqualified` with detail `untrusted_producer`

#### Scenario: A failure that races the lease
- **WHEN** a failing full run on CR 42's head is stored while CR 42 acquires a lease
- **THEN** the acquire either returns `409` `not_mergeable` or the lease is created, and in both cases the merge report records `merge.merged_without_mergeable_verdict` true

### Requirement: A heartbeat while the verdict needs review releases the lease
A heartbeat on an active, unexpired lease whose change request's verdict is `needs_review` SHALL mark the lease `released` with `release_reason: "needs_review"`, free the slot, record `lease_released`, recompute the verdict, commit those changes, and respond `409` with `error: "needs_review"`. A `pending` or `blocked` verdict MUST NOT release a lease this way. The default `merge.lease_ttl` stays 10 minutes.

### Requirement: Clients can join, inspect and leave the project queue
Every entry SHALL include a non-secret opaque string `entry_id`, stable on duplicate join and different after leaving and rejoining even at the same head. At or after the deadline return null status and omit the expired entry from lists and positions even before cleanup. A fresh explicit join after expiry goes to the back.

Under `/api/v1/projects/:project`, the server SHALL document in OpenAPI and serve `POST`, `GET` and `DELETE` on `change-requests/:number/merge-queue` and `GET merge-queue` for the list. Apply lease authentication and project isolation (401 invalid key, 403 public or cache key, 404 unknown project or CR). POST takes exactly `head` and `target_branch` under existing strict JSON, SHA and branch rules. Reject invalid fields with 422. Reject a non-open CR, wrong head, wrong target, current lease holder or failed acquisition eligibility with 409 and `errors.error` of `not_open`, `stale_head`, `target_changed`, `already_leased` or `not_mergeable` respectively, without inserting. `not_mergeable` carries the verdict `state` in `errors.state`, as on acquire, and removes the CR's current entry with reason `ineligible`. A lease held by another CR does not prevent joining.

POST SHALL return 201 for a durable new entry, 200 for the same current entry without changing order or deadline, even on simultaneous joins. GET returns 200. Wrap results in `data`: an entry for join or status, null for absent status or a successful idempotent DELETE (200), and an array of entries in arrival order within each target for the list. DELETE leaves any active lease intact. Each entry contains `change_request` (number), `head`, `target_branch`, `position` (one-based within the branch), `state` (`waiting` or `ready`) and `claim_by` (UTC ISO 8601 when ready, otherwise null). Exclude holders and removed entries.

### Requirement: Only the first eligible CR gets the next turn
Document optional `queue_entry` on acquire in OpenAPI. When supplied, the server SHALL check the nonempty string against the current ready `entry_id`, CR, head, target and unexpired deadline atomically with granting the lease. A missing, replaced, waiting or expired turn yields `409 stale_queue_entry` without a new lease even if the queue has emptied. Malformed input yields 422. Honor an existing same-key holder retry first. Without the field, ordinary acquisition still respects queue priority.

The server SHALL serialize new leases and priority by project and target. Promote the first eligible CR when the slot opens, immediately on join if free and first. Only that ready CR can acquire while the line exists. Join, promotion and eligibility checks use acquire's fresh verdict without the retained resolution or lease, preserving the resolution until successful acquisition. Consume the winner's entry atomically before leased verdict recomputation, without a removal notification.

Update entries under their CR row locks. Lease end or removal SHALL durably schedule advancement in the same transaction. Advance after commit, locking the slot before CR rows in number order, then entries, then recording events. Recover missed advancement on the 30-second expiry sweep. Concurrent promotion attempts must yield one ready CR and one event. Other targets progress independently.

### Requirement: A missed or invalid turn frees the line
Waiting needs no heartbeat. The server SHALL reject a claim at or after `claim_by`, exactly five minutes from promotion, even before cleanup. Remove entries on leave, close, merge, head or target change, moving back to draft or another loss of acquisition eligibility (reason `ineligible`), or claim expiry. A turn already at or past `claim_by` when a later action removes it is removed as `claim_expired`, whatever that action is. Never transfer priority to a different head or branch. Advance an available line within 60 seconds of release, expiry or removal even without client traffic. No automatic reinstatement. The claim deadline never limits an active lease.

### Requirement: An archived project's merge queue stands still
While a project is archived, nothing SHALL promote or remove an entry of its merge queues: not the sweep, not the advance that follows a lease's expiry, and not a verdict recompute. An advance already running when the project is archived SHALL finish before the archive takes effect. Every entry SHALL keep its position and state, and a `ready` entry whose claim window was still open at the archive SHALL stay listed as `ready`, with its old `claim_by`, after that time passes. A lease held when the project was archived SHALL still expire on its timer and record its `lease_expired` event. When the project is unarchived, an entry that was `ready` with its claim window still open at the archive SHALL get a new claim window of the usual five minutes starting at the unarchive, in the same step that ends the archive and without a new `merge_queue_ready` event, while a `ready` entry whose claim window had already passed at the archive SHALL be removed as `claim_expired`. The queues SHALL then advance again as they do for any project.
