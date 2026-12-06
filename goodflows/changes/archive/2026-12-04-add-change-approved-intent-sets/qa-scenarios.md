---
format: qa-scenarios/2
source: intent
change: "add-change-approved-intent-sets"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "An upload matching an approved change version is approved through the change"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "A change approval follows the approved change's bytes"
        implied: true
      - capability: "qa-scenario-sets"
        requirement: "The upload says whether the change approval was recorded"
        implied: true
      - capability: "qa-scenario-sets"
        requirement: "Decisions record their channel"
        implied: true
  - id: 2
    name: "A duplicate upload of an unapproved current version is approved"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "A change approval follows the approved change's bytes"
        implied: true
  - id: 3
    name: "One differing byte approves nothing"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "A change approval follows the approved change's bytes"
        implied: true
      - capability: "qa-scenario-sets"
        requirement: "The upload says whether the change approval was recorded"
        implied: true
  - id: 4
    name: "A change with no approved version approves nothing"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "A change approval follows the approved change's bytes"
        implied: true
  - id: 5
    name: "The approver policy refuses the pusher"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "A change approval follows the approved change's bytes"
        implied: true
  - id: 14
    name: "A version pushed with a revoked key approves nothing"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "A change approval follows the approved change's bytes"
        implied: true
  - id: 6
    name: "A rejected digest stays rejected"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "A change approval respects earlier decisions on the digest"
        implied: true
  - id: 7
    name: "Uploading again records no second change approval"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "A change approval respects earlier decisions on the digest"
        implied: true
      - capability: "qa-scenario-sets"
        requirement: "Decisions record who decided and how"
        implied: true
  - id: 8
    name: "Bad approval values and approval on a diff set are refused"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "An intent upload may ask for the change's approval"
        implied: true
      - capability: "qa-scenario-sets"
        requirement: "A set is uploaded as the raw Markdown file"
        implied: true
  - id: 9
    name: "An upload without approval is unchanged"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "The upload says whether the change approval was recorded"
        implied: true
      - capability: "qa-scenario-sets"
        requirement: "An intent upload may ask for the change's approval"
        implied: true
  - id: 10
    name: "The feed shows the approval came from the change"
    priority: must
    covers:
      - capability: "project-events"
        requirement: "Change approvals are recorded in the project feed"
        implied: true
      - capability: "project-events"
        requirement: "Events have a fixed shape"
        implied: true
      - capability: "project-events"
        requirement: "Each event type carries its change"
        scenario: "Scenario set approved with the change"
  - id: 11
    name: "The dashboard shows an approval with the change"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "The detail page lists decisions on each set"
        scenario: "Approval with the change"
  - id: 12
    name: "An older approved version counts when a newer one is proposed"
    priority: should
    covers:
      - capability: "qa-scenario-sets"
        requirement: "A change approval follows the approved change's bytes"
        implied: true
  - id: 13
    name: "OpenAPI describes approval, change_approval and the change channel"
    priority: must
    covers:
      - capability: "project-events"
        requirement: "The event feed is in the OpenAPI document"
        implied: true
      - capability: "qa-scenario-sets"
        requirement: "The upload says whether the change approval was recorded"
        implied: true
      - capability: "qa-scenario-sets"
        requirement: "Decisions record their channel"
        implied: true
---

# QA: add-change-approved-intent-sets

Run these against an isolated local server on a fresh seeded database, with one account member M and two `sk_` keys of M (K to push changes and K2 to upload sets), a project, and change request 1 linked to change `add-x`. "Push version N as approved" means pushing `add-x` with K through the stored change API with `change.md` status `approved` and the given `qa-scenarios.md`. Policies are written with an admin key.

## Scenarios

### 1. An upload matching an approved change version is approved through the change (Must)

1. Push version 1 of `add-x` as approved with `qa-scenarios.md` file F.
2. With K2, upload F as change request 1's intent set with `"approval": "change"`.
   - Expect: status `201`, `change_approval` is `{"recorded": true}` with no `reason`.
3. Read the intent version 1 with its decisions.
   - Expect: one `approve` decision with `channel` `change`, `change` `{"id": "add-x", "version": 1}`, `decided_by.user_id` M's user id, and the stored row names key K, not K2.

### 2. A duplicate upload of an unapproved current version is approved (Must)

1. Upload F with K2 without `approval`.
   - Expect: status `201` and no decision on its digest.
2. Push version 1 of `add-x` as approved with F, then upload F again with K2 and `"approval": "change"`.
   - Expect: status `200` with `duplicate` true, `change_approval.recorded` true, and the version reads `approved` true when the policy has `require_approved_intent` true.

### 3. One differing byte approves nothing (Must)

1. Push version 1 as approved with F, then upload F with one extra trailing newline, with `"approval": "change"`.
   - Expect: status `201`, `change_approval` `{"recorded": false, "reason": "content_differs"}`, and no decision on the new digest.

### 4. A change with no approved version approves nothing (Must)

1. Push version 1 of `add-x` with F and `change.md` status `proposed`.
2. Upload F with `"approval": "change"`.
   - Expect: `change_approval` `{"recorded": false, "reason": "no_approved_change_version"}` and no decision.

### 5. The approver policy refuses the pusher (Must)

1. Write a policy with `scenarios.approver` `other_member`, with change request 1 opened by M.
2. Push version 1 as approved with F using K, then upload F with `"approval": "change"`.
   - Expect: status `201`, `change_approval` `{"recorded": false, "reason": "approver_forbidden"}`, and no decision.

### 14. A version pushed with a revoked key approves nothing (Must)

1. Push version 1 of `add-x` as approved with F using K, then revoke K.
2. Upload F with K2 and `"approval": "change"`.
   - Expect: status `201`, `change_approval` `{"recorded": false, "reason": "approver_forbidden"}`, and no decision on F's digest.

### 6. A rejected digest stays rejected (Must)

1. Push version 1 as approved with F and upload F without `approval`.
2. Reject F's digest with note `wrong path`.
3. Upload F again with `"approval": "change"`.
   - Expect: `change_approval` `{"recorded": false, "reason": "digest_rejected"}`, the digest's latest decision is still the rejection, and no `scenario_set_approved` event was recorded for it.

### 7. Uploading again records no second change approval (Must)

1. Do scenario 1, then upload F again with `"approval": "change"`.
   - Expect: status `200`, `change_approval.recorded` true, and the digest still has exactly one decision.
2. Approve F's digest through `POST …/scenario-sets/intent/approvals` with K2, then upload F again with `"approval": "change"`.
   - Expect: the approval responds `201` and the digest has two decisions, the second with `channel` `cli`.
   - Expect: the upload's `change_approval.recorded` is true, and the digest now has three decisions, the last with `channel` `change`.

### 8. Bad approval values and approval on a diff set are refused (Must)

1. Upload F with `"approval": "yes"`.
   - Expect: status `422` with an error on `approval`, and no version stored.
2. Upload a valid diff set with `"approval": "change"`.
   - Expect: status `422` with an error on `approval`, and no diff version stored.

### 9. An upload without approval is unchanged (Must)

1. Push version 1 as approved with F, then upload F without `approval`.
   - Expect: status `201`, the response has no `change_approval` key, and the digest has no decision.

### 10. The feed shows the approval came from the change (Must)

1. Do scenario 1, then read the project's event feed with an `sk_` key.
   - Expect: the `scenario_set_approved` event has `data` `source` `intent`, the digest, `via` `change`, `change_id` `add-x` and `change_version` `1`, and `actor` with M's `user_id`, K's `key_id` and `channel` `change`.
   - Expect: the `scenario_set_uploaded` event of that upload has `actor.key_id` K2 and `channel` `cli`.
2. Approve another change request's intent digest through the approval route and read its `scenario_set_approved` event.
   - Expect: its `data` has no `via`, `change_id` or `change_version`.

### 11. The dashboard shows an approval with the change (Must)

1. Do scenario 1, sign in as M and open change request 1's page.
   - Expect: the intent set's decisions list an approval with change `add-x` v1, pushed by M's email, with channel `change`, and it does not read as "Approved by" M.

### 12. An older approved version counts when a newer one is proposed (Should)

1. Push version 1 as approved with F, then version 2 with F and status `proposed`.
2. Upload F with `"approval": "change"`.
   - Expect: `change_approval.recorded` true and the decision's `change` is `{"id": "add-x", "version": 1}`.

### 13. OpenAPI describes approval, change_approval and the change channel (Must)

1. Read `/api/v1/openapi`.
   - Expect: the scenario set upload request has `approval` with the single value `change`, the upload response has `change_approval` with `recorded` and `reason` and its four values, the decision schema lists channel `change` and a nullable `change`, and the event actor's channel lists `change`.
