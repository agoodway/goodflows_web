## MODIFIED Requirements

### Requirement: A taken slot returns 409 with the holder and expiry
Refs: D1, D4, D9, G1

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

## ADDED Requirements

### Requirement: Clients can join, inspect and leave the project queue
Refs: D1, D4, D6, D8, G1
Every entry SHALL include a non-secret opaque string `entry_id`, stable on duplicate join and different after leaving and rejoining even at the same head. At or after the deadline return null status and omit the expired entry from lists and positions even before cleanup. A fresh explicit join after expiry goes to the back.

Under `/api/v1/projects/:project`, the server SHALL document in OpenAPI and serve `POST`, `GET` and `DELETE` on `change-requests/:number/merge-queue` and `GET merge-queue` for the list. Apply lease authentication and project isolation (401 invalid key, 403 public or cache key, 404 unknown project or CR). POST takes exactly `head` and `target_branch` under existing strict JSON, SHA and branch rules. Reject invalid fields with 422. Reject a non-open CR, wrong head, wrong target, current lease holder or failed acquisition eligibility with 409 and `errors.error` of `not_open`, `stale_head`, `target_changed`, `already_leased` or `not_mergeable` respectively, without inserting. `not_mergeable` carries the verdict `state` in `errors.state`, as on acquire, and removes the CR's current entry with reason `ineligible`. A lease held by another CR does not prevent joining.

POST SHALL return 201 for a durable new entry, 200 for the same current entry without changing order or deadline, even on simultaneous joins. GET returns 200. Wrap results in `data`: an entry for join or status, null for absent status or a successful idempotent DELETE (200), and an array of entries in arrival order within each target for the list. DELETE leaves any active lease intact. Each entry contains `change_request` (number), `head`, `target_branch`, `position` (one-based within the branch), `state` (`waiting` or `ready`) and `claim_by` (UTC ISO 8601 when ready, otherwise null). Exclude holders and removed entries.

### Requirement: Only the first eligible CR gets the next turn
Refs: D1, D2, D5, D6, G1, A1
Document optional `queue_entry` on acquire in OpenAPI. When supplied, the server SHALL check the nonempty string against the current ready `entry_id`, CR, head, target and unexpired deadline atomically with granting the lease. A missing, replaced, waiting or expired turn yields `409 stale_queue_entry` without a new lease even if the queue has emptied. Malformed input yields 422. Honor an existing same-key holder retry first. Without the field, ordinary acquisition still respects queue priority.

The server SHALL serialize new leases and priority by project and target. Promote the first eligible CR when the slot opens, immediately on join if free and first. Only that ready CR can acquire while the line exists. Join, promotion and eligibility checks use acquire's fresh verdict without the retained resolution or lease, preserving the resolution until successful acquisition. Consume the winner's entry atomically before leased verdict recomputation, without a removal notification.

Update entries under their CR row locks. Lease end or removal SHALL durably schedule advancement in the same transaction. Advance after commit, locking the slot before CR rows in number order, then entries, then recording events. Recover missed advancement on the 30-second expiry sweep. Concurrent promotion attempts must yield one ready CR and one event. Other targets progress independently.

### Requirement: A missed or invalid turn frees the line
Refs: D2, D3, D7, G1
Waiting needs no heartbeat. The server SHALL reject a claim at or after `claim_by`, exactly five minutes from promotion, even before cleanup. Remove entries on leave, close, merge, head or target change, moving back to draft or another loss of acquisition eligibility (reason `ineligible`), or claim expiry. A turn already at or past `claim_by` when a later action removes it is removed as `claim_expired`, whatever that action is. Never transfer priority to a different head or branch. Advance an available line within 60 seconds of release, expiry or removal even without client traffic. No automatic reinstatement. The claim deadline never limits an active lease.
