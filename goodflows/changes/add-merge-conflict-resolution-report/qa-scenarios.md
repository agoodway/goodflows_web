---
format: qa-scenarios/2
source: intent
change: "add-merge-conflict-resolution-report"
specs: "8e14bc32c595b563ce5d2774578b917fe4d530ea"
review: null
scenarios:
  - id: 1
    name: "Report a resolution under an active lease"
    priority: must
    covers:
      - capability: "merge-coordination"
        requirement: "A lease holder reports a conflict resolution"
        implied: true
      - capability: "project-events"
        requirement: "Resolution reports are recorded in the project feed"
        implied: true
      - capability: "project-events"
        requirement: "Each event type carries its change"
        implied: true
      - capability: "project-events"
        requirement: "Events have a fixed shape"
        implied: true
  - id: 2
    name: "Resolution reports are refused without a live lease, at a stale head, or from a public key"
    priority: must
    covers:
      - capability: "merge-coordination"
        requirement: "A lease holder reports a conflict resolution"
        implied: true
      - capability: "merge-coordination"
        requirement: "Lease routes require a private key and a project"
        implied: true
  - id: 3
    name: "A resolved migration path needs review and blocks nothing else"
    priority: must
    covers:
      - capability: "merge-coordination"
        requirement: "Resolved paths that match a review-gated glob need review"
        implied: true
      - capability: "change-request-review"
        requirement: "Each kind comes from fixed rules"
        implied: true
      - capability: "change-request-review"
        requirement: "Item data per kind"
        implied: true
      - capability: "change-request-dashboard"
        requirement: "Review items are grouped by kind and show their subject"
        implied: true
  - id: 4
    name: "A resolved path in a driven feature needs review, an undriven one does not"
    priority: must
    covers:
      - capability: "merge-coordination"
        requirement: "Resolved paths in a driven feature need review"
        implied: true
  - id: 5
    name: "An approval keeps counting for the same resolution at a newer base"
    priority: must
    covers:
      - capability: "merge-coordination"
        requirement: "Resolved paths that match a review-gated glob need review"
        implied: true
      - capability: "merge-coordination"
        requirement: "A reported resolution applies until the next acquire"
        implied: true
  - id: 6
    name: "Required workflows gate the resolved merge commit"
    priority: must
    covers:
      - capability: "merge-coordination"
        requirement: "Required workflows gate a resolved merge commit"
        implied: true
      - capability: "change-requests"
        requirement: "The verdict covers only the last reported head"
        implied: true
  - id: 7
    name: "A heartbeat while the verdict needs review releases the slot"
    priority: must
    covers:
      - capability: "merge-coordination"
        requirement: "A heartbeat while the verdict needs review releases the lease"
        implied: true
      - capability: "merge-coordination"
        requirement: "A heartbeat extends a lease"
        implied: true
      - capability: "merge-coordination"
        requirement: "A held lease survives a verdict change"
        implied: true
  - id: 8
    name: "The resolution stops applying on the next acquire, a retarget or a new head"
    priority: must
    covers:
      - capability: "merge-coordination"
        requirement: "A reported resolution applies until the next acquire"
        implied: true
      - capability: "merge-coordination"
        requirement: "Acquiring a lease requires an open, mergeable change request at the named head"
        implied: true
  - id: 9
    name: "Only merge-result runs on the resolution's commit count"
    priority: must
    covers:
      - capability: "merge-coordination"
        requirement: "Merge-result verify runs decide the merge-result check"
        implied: true
  - id: 10
    name: "The merge record says whether a resolution applied"
    priority: must
    covers:
      - capability: "change-requests"
        requirement: "The merge record keeps the verdict at merge"
        implied: true
      - capability: "change-requests"
        requirement: "Public keys see redacted change request data"
        implied: true
  - id: 11
    name: "OpenAPI describes the route, rules, kind and event"
    priority: must
    covers:
      - capability: "merge-coordination"
        requirement: "Merge lease routes are in the OpenAPI document"
        implied: true
  - id: 12
    name: "A change request without a resolution is graded as before"
    priority: should
    covers:
      - capability: "merge-coordination"
        requirement: "Required workflows gate a resolved merge commit"
        implied: true
---

# QA: add-merge-conflict-resolution-report

Run these against a local server with a seeded project whose policy has `[[paths]] glob = "app/priv/repo/**" outcome = "needs_review"`, `evidence.required_workflows = ["ci"]`, a feature index with features `checkout` and `billing`, and an `sk_` key and a `pk_` key of the account.

## Scenarios

### 1. Report a resolution under an active lease (Must)

1. Bring CR 42 to `mergeable` at head `H` with Git facts merge base `B0`, and acquire a lease at base `B1` with the `sk_` key.
   - Expect: `201` with lease `L1`.
2. `PUT .../merge-leases/L1/resolution` with `{commit: M, paths: ["app/lib/x.ex"], patch_id: P}`.
   - Expect: `200` with `lease_id` `L1`, `change_request` 42, `head` `H`, `base` `B1`, `commit` `M`, `paths`, `patch_id` `P` and `reported_at`.
3. Send the same body again.
   - Expect: `200` with the same `reported_at`.
4. Read the project event feed.
   - Expect: exactly one `merge_resolution_reported` event with `number` 42, an `actor` naming the key, and `data` `{lease_id: L1, target_branch: main, base: B1, commit: M, path_count: 1}`.
5. Send a body with an extra key `note`, then one with `paths` `[]`.
   - Expect: `422` on `note`, then `422` on `paths`, neither echoing the submitted values.

### 2. Resolution reports are refused without a live lease, at a stale head, or from a public key (Must)

1. Report a resolution under `L1` with the `pk_` key.
   - Expect: `403` and no stored resolution.
2. Release `L1`, then report a resolution under `L1` with the `sk_` key.
   - Expect: `409` `lease_not_active`.
3. Acquire `L2`, push a new head `H2` for CR 42 without re-acquiring, then report under `L2`.
   - Expect: `409` `stale_head` with `head` `H2`.

### 3. A resolved migration path needs review and blocks nothing else (Must)

1. Under an active lease, report `paths: ["app/priv/repo/migrations/1_x.exs", "app/lib/y.ex"]` with patch ID `P`, where `app/lib/y.ex` maps to no feature.
   - Expect: the verdict has one `merge_conflict_resolved` reason with outcome `needs_review` and subject `["app/priv/repo/**", "P", "app/priv/repo/migrations/1_x.exs"]`, and no reason names `app/lib/y.ex`.
2. Read the review packet.
   - Expect: one item of kind `merge_conflict_resolved` with `answers` `["approve", "request_change"]` and `data` holding the glob, the matched path, `commit`, `base` and `patch_id`.
3. Open CR 42's detail page in the dashboard.
   - Expect: a `merge_conflict_resolved` group with one item showing the glob, `app/priv/repo/migrations/1_x.exs` and commit `M`, with approve and request-change actions.

### 4. A resolved path in a driven feature needs review, an undriven one does not (Must)

1. Store a verify run that counts for CR 42 at its head and lists `checkout` as `passed`, and none listing `billing`.
2. Report a resolution whose paths map one to `checkout` and one to `billing`.
   - Expect: a `needs_review` `merge_conflict_resolved` reason with subject starting `["feature:checkout", ...]`, and no reason naming `feature:billing`.

### 5. An approval keeps counting for the same resolution at a newer base (Must)

1. With the item from scenario 3 approved, let the lease be released, then acquire at a newer base `B2` and report the same paths with patch ID `P`.
   - Expect: the item has the same `id` and its approval counts: the verdict has no unanswered `merge_conflict_resolved` item.
2. Repeat with `patch_id` null in both reports, at bases `B1` and `B2`.
   - Expect: the item at `B2` has a different `id` and is unanswered.

### 6. Required workflows gate the resolved merge commit (Must)

1. Report a resolution with commit `M` while `ci` passed on head `H` and has no run on `M`.
   - Expect: the verdict is `pending` with `merge_result_workflow_missing` and subject `["ci"]`.
2. Store a clean `ci` run on `M` that `failed`.
   - Expect: the verdict is recomputed in that request and is `blocked` with `merge_result_workflow_failed` for `ci`.
3. Store a newer clean `ci` run on `M` that `passed`.
   - Expect: neither merge-result workflow reason remains.

### 7. A heartbeat while the verdict needs review releases the slot (Must)

1. With CR 42 holding lease `L1` and a `pending` verdict (for example `merge_result_workflow_missing`), heartbeat `L1`.
   - Expect: `200` and a later `expires_at`.
2. Report a resolution with commit `M` on a migration path, store a clean passing `ci` run on `M` and a merge-result run on `M` that passes every Must, so the verdict is `needs_review` with only `merge_conflict_resolved`, then heartbeat `L1`.
   - Expect: `409` `needs_review`, `L1` is `released` with `release_reason` `needs_review`, and the feed has a `lease_released` event with that reason.
3. Acquire a lease for CR 57 on the same target branch.
   - Expect: `201`.

### 8. The resolution stops applying on the next acquire, a retarget or a new head (Must)

1. After scenario 3, release the lease.
   - Expect: the `merge_conflict_resolved` reason is still in the verdict.
2. Answer the item `request_change`, so the verdict is `blocked`, and acquire again at the same base `B1` without reporting.
   - Expect: `201`, and no `merge_conflict_resolved` or merge-result workflow reason remains.
3. Report a resolution with a new patch ID `P2` under that lease.
   - Expect: a new, unanswered `merge_conflict_resolved` item whose subject holds `P2`.
4. Release the lease and retarget CR 42 to `release/2`.
   - Expect: no `merge_conflict_resolved` reason remains.
5. Retarget back, acquire, report again, then push a new head.
   - Expect: the verdict at the new head has no `merge_conflict_resolved` reason.

### 9. Only merge-result runs on the resolution's commit count (Must)

1. Under a lease at base `B1`, store a final clean merge-result verify run with `merge_result` `{base: B1, commit: M1}` that passes every Must, then report a resolution with commit `M2`.
   - Expect: the verdict has `merge_result_ungraded`.
2. Store the same kind of run with `merge_result.commit` `M2`.
   - Expect: `merge_result_ungraded` is gone.

### 10. The merge record says whether a resolution applied (Must)

1. Report CR 42 merged under its lease while a resolution with commit `M` applies.
   - Expect: `merge.conflict_resolved` true and `merge.resolution` with `commit` `M`, `base`, `paths` and `patch_id`.
2. Report CR 57 merged with no resolution.
   - Expect: `merge.conflict_resolved` false and `merge.resolution` null.
3. Read a change request merged before this change.
   - Expect: both fields are null.
4. Show CR 42 with the `pk_` key.
   - Expect: `merge.conflict_resolved` true and `merge.resolution` with `commit` `M`, `base` and `patch_id`, and `paths` null.

### 11. OpenAPI describes the route, rules, kind and event (Must)

1. Fetch `/api/v1/openapi`.
   - Expect: a `PUT` on `/api/v1/projects/{project}/merge-leases/{lease_id}/resolution` with `commit`, `paths` and `patch_id`; the `needs_review` heartbeat error; the three new reason rules; the `merge_conflict_resolved` item kind; the `merge_resolution_reported` event; `needs_review` as a `release_reason`; and `conflict_resolved` and `resolution` on the merge schema.

### 12. A change request without a resolution is graded as before (Should)

1. Acquire a lease at a moved base for a change request that never reports a resolution, with no `ci` run on any merge commit.
   - Expect: no `merge_conflict_resolved` or merge-result workflow reason, and only the existing `merge_result_ungraded` check applies.
