---
format: qa-scenarios/2
source: intent
change: "add-merge-queue"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Watch a branch fill up"
    priority: must
    covers:
      - {capability: "merge-coordination", requirement: "Clients can join, inspect and leave the project queue", implied: true}
      - {capability: "change-request-dashboard", requirement: "Project members see the queue by target", implied: true}
  - id: 2
    name: "Race release against direct acquisition and verdict recomputation"
    priority: must
    covers:
      - {capability: "merge-coordination", requirement: "A taken slot returns 409 with the holder and expiry", implied: true}
      - {capability: "merge-coordination", requirement: "Only the first eligible CR gets the next turn", implied: true}
      - {capability: "project-events", requirement: "Events have a fixed shape", scenario: "Event types"}
      - {capability: "project-events", requirement: "Each event type carries its change", scenario: "Queue turn ready"}
  - id: 3
    name: "Expire a silent turn and invalidate a changed head"
    priority: must
    covers:
      - {capability: "merge-coordination", requirement: "A missed or invalid turn frees the line", implied: true}
      - {capability: "project-events", requirement: "Each event type carries its change", scenario: "Queue entry removed"}
  - id: 4
    name: "Rejoin with a retained resolution"
    priority: must
    covers:
      - {capability: "merge-coordination", requirement: "Only the first eligible CR gets the next turn", implied: true}
---

# QA: add-merge-queue

Use a fresh isolated Web project per scenario. A, B and C are open mergeable CRs on main with different heads. Use the disposable private key, a signed-in member and a loopback webhook filtered to B's queue events. Join by posting the reported head and target_branch to each CR's merge-queue route. Use the ordinary merge-lease route with current head and base to acquire.

## Scenarios

### 1. Watch a branch fill up (Must)

1. Acquire A and open the project's change request list. Join B twice concurrently and then C.
   - Expect: B gets one 201 and one 200. GET merge-queue lists B and C once at positions 1 and 2, both waiting with null claim_by. Without refreshing, the page shows A merging, B next and C second under main without queue controls.
2. Repeat A's acquire with the same key and try to join A. Read the list with a public key.
   - Expect: The original lease and expiry return unchanged, join fails with 409 already_leased and the public read returns 403.
3. DELETE B's entry twice and read its status. Try rejoining with a different valid head and then with a wrong target.
   - Expect: Both deletes and the read give 200 with null data. Only one left event appears. The joins give 409 stale_head and target_changed respectively. C is next on the open page.

### 2. Race release against direct acquisition and verdict recomputation (Must)

1. Acquire A, join B then C, and try to acquire C.
   - Expect: C receives 409 slot_taken naming A and its expiry without a lease ID.
2. Concurrently release A, acquire C and submit a project policy update that recomputes verdicts without changing eligibility. Once B is ready, retry C and attempt a direct acquire for an unqueued fourth CR on main.
   - Expect: All calls finish without a deadlock or server error. C never acquires. Both later refusals give 409 slot_taken naming B as next_change_request without holder. Only C gets position 2. B's feed has one merge_queue_ready with B's number, head, target and deadline matching status. The webhook receives that event ID.
3. Acquire on another target, then acquire B with queue_entry set to its current entry_id.
   - Expect: Both succeed. B leaves the queue with no merge_queue_removed event. C waits first.
4. Release B. Once C is ready, leave C, rejoin C at the same head and try to acquire C with its previous queue_entry.
   - Expect: 409 stale_queue_entry. C's new turn is still ready and no lease was granted.

### 3. Expire a silent turn and invalidate a changed head (Must)

1. Join B with the slot free, then C. Repeat B's join before its deadline.
   - Expect: B is ready immediately. Both responses and the ready event show the same entry_id and deadline five minutes from promotion.
2. Let the deadline pass with no client traffic. Within 60 seconds inspect the event timestamps and attempt B's acquire while C is ready.
   - Expect: B has a single claim_expired removal and cannot acquire. C's ready event occurs no later than one minute after B's deadline. The webhook receives B's removal with its queued head and target.
3. Explicitly rejoin B behind C and report a new head for B.
   - Expect: The rejoin used a new entry_id. B now has no entry. Its head_changed removal names that new ID and the previous head. C retains its deadline.
4. Repeat with a fresh ready B and waiting C. At B's deadline, before the next expiry sweep, query B's status and the list and try to acquire B.
   - Expect: Status returns null, the list omits B and gives C position 1, and B cannot acquire.

### 4. Rejoin with a retained resolution (Must)

1. Require a passing workflow, satisfy it on both A's and B's heads, acquire B and report a resolution for a different merge commit without that workflow. Release B, then acquire A.
   - Expect: B retains the resolution and its missing merge-result workflow reason.
2. Join B while A holds the slot, then release A and inspect B before acquiring.
   - Expect: B joins and becomes ready without losing its retained resolution despite the missing merge-result workflow.
3. Acquire B on the current base.
   - Expect: B receives a lease, its previous resolution no longer applies and the feed contains no removal for the successful claim.
