---
format: qa-scenarios/2
source: intent
change: "require-code-reviews"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Reviews change nothing until a project opts in"
    priority: must
    covers:
      - {capability: "review-policy", requirement: "A project without a policy uses version 0", implied: true}
      - {capability: "code-reviews", requirement: "Code reviews change the verdict only through the policy", implied: true}
  - id: 2
    name: "The policy accepts only valid review settings"
    priority: must
    covers:
      - {capability: "review-policy", requirement: "The policy document has fixed sections", implied: true}
      - {capability: "review-policy", requirement: "Each section holds fixed keys", implied: true}
      - {capability: "review-policy", requirement: "The policy can require and judge code reviews", implied: true}
  - id: 3
    name: "A required review holds the merge until one is posted"
    priority: must
    covers:
      - {capability: "change-requests", requirement: "A required code review holds the verdict until one counts", implied: true}
      - {capability: "change-requests", requirement: "Verdicts are recomputed when an input changes", implied: true}
      - {capability: "code-reviews", requirement: "Code reviews change the verdict only through the policy", implied: true}
      - {capability: "change-requests", requirement: "The verdict covers only the last reported head", implied: true}
  - id: 4
    name: "The strict setting asks for a review of the current code"
    priority: must
    covers:
      - {capability: "change-requests", requirement: "A required code review holds the verdict until one counts", implied: true}
  - id: 5
    name: "A failed review blocks until a new one passes"
    priority: must
    covers:
      - {capability: "change-requests", requirement: "A failed code review follows the policy", implied: true}
  - id: 6
    name: "After the limit a person decides"
    priority: must
    covers:
      - {capability: "change-requests", requirement: "Repeated failed code reviews go to a person", implied: true}
      - {capability: "change-request-review", requirement: "Each kind comes from fixed rules", implied: true}
      - {capability: "change-request-review", requirement: "Item data per kind", implied: true}
  - id: 7
    name: "A person can judge the first failed review"
    priority: must
    covers:
      - {capability: "change-requests", requirement: "A failed code review follows the policy", implied: true}
      - {capability: "change-request-dashboard", requirement: "Review items are grouped by kind and show their subject", implied: true}
  - id: 8
    name: "An approval covers one review"
    priority: must
    covers:
      - {capability: "change-request-review", requirement: "Answers carry to a new head when the item did not change", implied: true}
  - id: 9
    name: "The orchestrator cannot approve past a failed review by default"
    priority: must
    covers:
      - {capability: "change-request-review", requirement: "Who may answer", implied: true}
  - id: 10
    name: "The board shows who must act"
    priority: must
    covers:
      - {capability: "stored-changes", requirement: "Every verdict rule is an agent's or a person's", implied: true}
  - id: 11
    name: "A change request full of reviews goes to a person"
    priority: must
    covers:
      - {capability: "change-requests", requirement: "Repeated failed code reviews go to a person", implied: true}
  - id: 12
    name: "A chore needs a review too"
    priority: must
    covers:
      - {capability: "change-requests", requirement: "A required code review holds the verdict until one counts", implied: true}
---

# QA: require-code-reviews

Run these against the isolated server the verify skill launches, with its own keys and new projects. "Clean" means a review with `dirty` false. Unless a step says otherwise, start each scenario with a new project and a change request that is `mergeable` before the first step.

## Scenarios

### 1. Reviews change nothing until a project opts in (Must)

1. Read the review policy of a project that never wrote one.
   - Expect: Its effective `code_review` has `required` false, `failed_outcome` `ignore`, `max_failed` 3 and `cover_head` false.
2. On a `mergeable` change request, post a clean `dont_ship` review of the head. Read the verdict and the review packet.
   - Expect: The verdict is still `mergeable`, and its reasons and the packet's items are the same as before.

### 2. The policy accepts only valid review settings (Must)

1. As an admin, write a policy with all four `code_review` settings changed from their defaults.
   - Expect: The API answers 201, the effective policy holds the four values, and `active_settings` lists all four.
2. Open the project's Review policy page.
   - Expect: It shows the four values.
3. Write `max_failed` 0, then 11, then `failed_outcome` `pending`, then `required` `"yes"`, then an unknown key in `code_review`.
   - Expect: Each write answers 422 with an error on the key or section at fault, and the current version stays the same.
4. Write `max_failed` 1, then 10.
   - Expect: Both writes answer 201.

### 3. A required review holds the merge until one is posted (Must)

1. On a project with a `mergeable` open change request and no reviews, write a policy with `required` true. Read the verdict.
   - Expect: It is `pending` with reason `code_review_missing`, without any push.
2. Post a `ship` review with `dirty` true.
   - Expect: The verdict is still `pending` with `code_review_missing`.
3. Post a clean `ship` review and read the verdict at once.
   - Expect: It is `mergeable`, and its `inputs.code_review` is that review's id.
4. Report a new head that changes code, with its claims.
   - Expect: The verdict is `mergeable` with no new review.

### 4. The strict setting asks for a review of the current code (Must)

1. With `required` and `cover_head` true, post a clean `ship` review of the head.
   - Expect: The verdict is `mergeable`.
2. Report a new head that adds a commit changing only an ignored file, with its claims.
   - Expect: The verdict is still `mergeable`.
3. Report a new head that adds a commit changing code, with its claims.
   - Expect: The verdict is `pending` with `code_review_missing`.
4. Post a clean `ship` review of that head.
   - Expect: The verdict is `mergeable`.

### 5. A failed review blocks until a new one passes (Must)

1. With `required` false and `failed_outcome` `blocked`, post a clean `fix_first` review.
   - Expect: The verdict is `blocked` with `code_review_failed`, whose subject is that review's id.
2. Report a new head that changes code, with its claims.
   - Expect: The verdict is still `blocked` with the same reason.
3. Post a clean `ship` review.
   - Expect: The verdict is `mergeable`.
4. Post a clean `dont_ship` review.
   - Expect: The verdict is `blocked` again.
5. Set `failed_outcome` to `ignore`.
   - Expect: The verdict is `mergeable`.

### 6. After the limit a person decides (Must)

1. With `failed_outcome` `blocked` and `max_failed` 3, post two clean failed reviews and one failed review with `dirty` true.
   - Expect: The verdict is `blocked` with `code_review_failed`, and the packet has no `code_review` item.
2. Report a new head, with its claims, then post a third clean failed review.
   - Expect: The verdict is `needs_review` with `code_review_needs_person` and without `code_review_failed`.
   - Expect: The packet has one `code_review` item that names the third review, gives `failed_reviews` 3 and holds no finding text.
3. Answer the item `request_change` with a note.
   - Expect: The verdict is `blocked`.
4. Report another head, with its claims, then post a fourth clean failed review.
   - Expect: The verdict is `needs_review`, and the item names the fourth review and has no answer.
5. Answer it `approve`.
   - Expect: The verdict is `mergeable`.
6. Post a clean `ship` review, then one clean failed review.
   - Expect: The verdict is `blocked` with `code_review_failed`, because the pass restarted the count.

### 7. A person can judge the first failed review (Must)

1. With `failed_outcome` `needs_review`, post one clean `dont_ship` review with a blocker.
   - Expect: The verdict is `needs_review` with `code_review_needs_person`.
2. Open the change request's page.
   - Expect: The review items show the review's outcome, reviewed commit, finding counts and reviewer, marked as self-reported, and offer approve and request change.
3. Open the review from the item.
   - Expect: Its findings and report are shown.
4. Approve the item on the page.
   - Expect: The page shows the verdict as mergeable.

### 8. An approval covers one review (Must)

1. With `review.carry` `unchanged_items` and `failed_outcome` `needs_review`, post a clean failed review and approve its item. Report a new head that changes code, with its claims.
   - Expect: The item is still approved, as a carried answer, and the verdict is `mergeable`.
2. Post another clean failed review.
   - Expect: The verdict is `needs_review` with an unanswered item for the new review.
3. Set `cover_head` true and approve that item. Report a new head with an identical diff, as after a clean rebase, with its claims.
   - Expect: The item is still approved, and the verdict is `mergeable`.
4. Report a new head that changes code, with its claims.
   - Expect: The item has no answer at the new head, and the verdict is `needs_review`, with no `code_review_missing` reason.

### 9. The orchestrator cannot approve past a failed review by default (Must)

1. Name the plain member as the orchestrator with `answer_reviews` `ordinary` and set `failed_outcome` to `needs_review`. Post a clean failed review.
   - Expect: The packet has a `code_review` item.
2. Approve the item with the orchestrator's key.
   - Expect: The API answers 403 `orchestrator_forbidden`, and the item has no answer.
3. Set `answer_reviews` to `any` and approve it again with that key.
   - Expect: The API answers 201, and the verdict is `mergeable`.

### 10. The board shows who must act (Must)

1. Link an open, otherwise `mergeable` change request to an approved change, and set `required` true, `failed_outcome` `blocked` and `max_failed` 2. Read the change.
   - Expect: Its state is `in_progress`.
2. Post one clean failed review.
   - Expect: The change is still `in_progress`.
3. Post a second clean failed review.
   - Expect: The change is `in_review`.

### 11. A change request full of reviews goes to a person (Must)

1. With `required` true, post 99 reviews with `dirty` true to an otherwise `mergeable` change request.
   - Expect: The verdict is `pending` with `code_review_missing`.
2. Post a 100th review with `dirty` true.
   - Expect: The verdict is `needs_review` with `code_review_needs_person`, and the packet has a `code_review` item for the 100th review.
3. Approve the item.
   - Expect: The verdict is `mergeable`.

### 12. A chore needs a review too (Must)

1. With `required` true, open a change request linked to an approved change of type `chore`, with everything else it needs. Make its diff change only Markdown files.
   - Expect: The verdict is `pending` with `code_review_missing`.
2. Post a clean `ship` review.
   - Expect: The verdict is `mergeable`.
