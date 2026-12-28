---
format: qa-scenarios/2
source: intent
change: "refuse-deleting-archived-changes"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "An archived change that no change request links is not deleted"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A delete removes the change unless a change request links it or it was archived"
        implied: true
  - id: 2
    name: "A linked archived change keeps today's linked refusal"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A delete removes the change unless a change request links it or it was archived"
        implied: true
  - id: 3
    name: "A change with no archived version and no change request is still deleted"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A delete removes the change unless a change request links it or it was archived"
        implied: true
---

# QA: refuse-deleting-archived-changes

Run these against the isolated GoodFlows server the verify skill launches, through `/api/v1` with the verify run's disposable `sk_` key of the account owner. Each scenario uses a change id no other scenario uses.

## Scenarios

### 1. An archived change that no change request links is not deleted (Must)

1. Create a change, push a valid version 1, move it to `ready_for_human`, make the approving move to `ready_for_agent`, then make the start move to `in_progress`. Open no change request for it.
   - Expect: the change is `in_progress` with version 1 and no change request has its id.
2. Push version 2 with `"archive": true` and `base_version` 1, carrying version 1's `qa-scenarios.md` byte for byte and a `verification.md` that passes the archive gate (`format`, `change` set to the change id, a 40-hex `base`, `deltas` and `files` as path to SHA-256 maps, and `open`).
   - Expect: `201`, and the versions list shows version 2 with `archived` true.
3. Note the number of events in the project event feed, then send `DELETE` for the change.
   - Expect: `409`, with `errors.error` `change_archived` and `errors.archived_version` 2, and an `errors.detail` that names version 2.
4. Read the change, its versions list and the project event feed.
   - Expect: the change still reads back `200` in `in_progress` with both versions, and the event feed has no new event, in particular no `change_deleted`.

### 2. A linked archived change keeps today's linked refusal (Must)

1. Give a second change an archived version exactly as scenario 1's steps 1 and 2 do, then open a change request linked to it with `change_id` set to the change's id.
   - Expect: the change request exists with that `change_id`, and the change has an archived version.
2. Send `DELETE` for the change.
   - Expect: `409` whose body lists the linked change request by number and state, as before this change, and has no `errors.error` `change_archived`.
3. Read the change.
   - Expect: it still reads back `200` with its versions.

### 3. A change with no archived version and no change request is still deleted (Must)

1. Create a third change and push a valid version 1, with no archive push and no change request.
   - Expect: the versions list shows only version 1, with `archived` false.
2. Send `DELETE` for the change.
   - Expect: `204`, and the event feed records one `change_deleted` event naming the change id.
3. Read the change.
   - Expect: `404`.
