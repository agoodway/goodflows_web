---
format: qa-scenarios/2
source: intent
change: "block-verdict-on-requested-changes"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "A request for changes turns needs_review into blocked"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "A requested change blocks a needs_review verdict"
        implied: true
  - id: 2
    name: "A reject on a weakened diff set item also blocks"
    priority: should
    covers:
      - capability: "change-request-review"
        requirement: "A requested change blocks a needs_review verdict"
        implied: true
  - id: 3
    name: "Pending verdicts stay pending"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "A requested change blocks a needs_review verdict"
        implied: true
  - id: 4
    name: "The review object counts requested changes"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "The verdict's review object counts requested changes"
        implied: true
  - id: 5
    name: "Marking the task done keeps the block; a new head lifts it"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "The block follows the current answers at the head"
        implied: true
  - id: 6
    name: "Replacing the request with approve lifts the block"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "The block follows the current answers at the head"
        implied: true
  - id: 7
    name: "An existing request for changes reads blocked after deploy"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Active verdicts are recomputed once after deploy"
        implied: true
  - id: 8
    name: "The verdict panel explains a block from requested changes"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "The verdict panel says when a reviewer's request blocks merging"
        implied: true
---

# QA: block-verdict-on-requested-changes

Run these against a local GoodFlows server with a seeded project, an `sk_` key for the goodflows CLI, and a signed-in member for the dashboard. Each scenario starts from an open change request whose verdict is `needs_review` with two review items, unless it says otherwise.

## Scenarios

### 1. A request for changes turns needs_review into blocked (Must)

1. Answer the first item `approve` with `goodflows cr answer`.
   - Expect: `goodflows cr verdict --json` shows state `needs_review`.
2. Answer the second item `request_change` with a note.
   - Expect: `goodflows cr verdict --json` shows state `blocked`, and its reasons are the same two `needs_review` reasons as before.
   - Expect: `goodflows events --json` shows a `verdict_changed` event from `needs_review` to `blocked` for this change request.
3. Run `goodflows cr wait --until mergeable,blocked --timeout 30`.
   - Expect: it exits 0 at once.

### 2. A reject on a weakened diff set item also blocks (Should)

1. On a change request whose `needs_review` verdict holds a `diff_set_weakened` item, answer that item `reject` with a note.
   - Expect: the verdict state is `blocked` and `review.requested_changes` is 1.

### 3. Pending verdicts stay pending (Must)

1. On a change request with a `pending` reason and a review item, answer the item `request_change`.
   - Expect: the verdict state stays `pending`, and `review.requested_changes` is 1.

### 4. The review object counts requested changes (Must)

1. Before any answer, read `goodflows cr verdict --json`.
   - Expect: `review` is `{"items": 2, "cleared": 0, "requested_changes": 0}`.
2. Answer one item `approve` and the other `request_change`.
   - Expect: `review` is `{"items": 2, "cleared": 1, "requested_changes": 1}`.

### 5. Marking the task done keeps the block; a new head lifts it (Must)

1. Answer one item `request_change`, then list `goodflows cr tasks` and mark the open task done with `goodflows cr tasks done <id>` without pushing.
   - Expect: the verdict stays `blocked`.
2. Commit a change and report the new head with `goodflows cr push`.
   - Expect: once graded, the verdict is `needs_review` again with `review.requested_changes` 0.
   - Expect: a `verdict_changed` event from `blocked` to the new head's first state is in the feed.
3. Report the earlier head again with `goodflows cr push`.
   - Expect: once graded, the verdict is `blocked` again with `review.requested_changes` 1.

### 6. Replacing the request with approve lifts the block (Must)

1. Answer one item `request_change` and the other `approve`.
   - Expect: the verdict is `blocked`.
2. Answer the first item again, at the same head, with `approve`.
   - Expect: the verdict is `mergeable`, and `review.requested_changes` is 0.

### 7. An existing request for changes reads blocked after deploy (Must)

1. On the server before this change, answer one item of a `needs_review` change request `request_change`.
   - Expect: the verdict is `needs_review`.
2. Deploy this change, run its post-deploy recompute, then run it again.
   - Expect: the verdict is `blocked` with `review.requested_changes` 1, without any other answer or push, and the second run changes nothing.

### 8. The verdict panel explains a block from requested changes (Must)

1. Answer one item `request_change` in the dashboard, then reload the change request page.
   - Expect: the verdict panel shows the state Blocked, says a reviewer asked for changes on 1 item, and its link leads to that item.
2. Open a change request blocked only by a failing rule.
   - Expect: the panel shows no requested-changes line.
