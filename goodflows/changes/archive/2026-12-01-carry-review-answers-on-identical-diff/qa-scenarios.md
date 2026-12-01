---
format: qa-scenarios/2
source: intent
change: "carry-review-answers-on-identical-diff"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Approvals carry after a clean merge of the target"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry to a head with an identical diff"
        implied: true
      - capability: "change-request-review"
        requirement: "Carried answers name their source"
        implied: true
      - capability: "change-request-review"
        requirement: "Answers record their channel"
        implied: true
      - capability: "project-events"
        requirement: "Each event type carries its change"
        implied: true
  - id: 2
    name: "A changed diff resets every item"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Item IDs are rule plus subject digest"
        implied: true
      - capability: "change-request-review"
        requirement: "A new head starts a full review"
        implied: true
  - id: 3
    name: "A changed item does not carry"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry to a head with an identical diff"
        implied: true
  - id: 9
    name: "An item that waits for the claims carries once they arrive"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry to a head with an identical diff"
        implied: true
  - id: 4
    name: "A report without a fingerprint carries nothing"
    priority: must
    covers:
      - capability: "change-requests"
        requirement: "Git facts documents are validated"
        implied: true
      - capability: "change-request-review"
        requirement: "Answers carry to a head with an identical diff"
        implied: true
  - id: 5
    name: "A malformed fingerprint is refused"
    priority: must
    covers:
      - capability: "change-requests"
        requirement: "Git facts documents are validated"
        implied: true
      - capability: "change-requests"
        requirement: "Git facts are reported once per head and target branch"
        implied: true
  - id: 6
    name: "The page shows a carried answer"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "The detail page shows the review packet"
        implied: true
  - id: 7
    name: "Rejections and requested changes do not carry"
    priority: should
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry to a head with an identical diff"
        implied: true
  - id: 8
    name: "A withdrawn carried approval stays withdrawn"
    priority: should
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry to a head with an identical diff"
        implied: true
---

# QA: carry-review-answers-on-identical-diff

Run against a seeded GoodFlows Web instance with a project, an `sk_` key, and a change request whose claims give two `open_item` review items. Report git facts by hand through the API with chosen `diff.patch_id` values.

## Scenarios

### 1. Approvals carry after a clean merge of the target (Must)

1. Report git facts for head `H1` with `diff.patch_id` `P`, upload claims, and approve both items as member T.
   - Expect: the verdict counts 2 of 2 items cleared.
2. Report git facts for head `H2`, whose commits include `H1`, with the same `diff.patch_id` `P`, then upload the same claims for `H2`.
   - Expect: the packet shows both items with an `approve` at `H2`, credited to T, channel `carried`, `carried_from.head` `H1`, `carried_from.answered_at` the time T approved at `H1`, and `carried_from.push_key_id` the key that reported `H2`.
   - Expect: the verdict counts 2 of 2 cleared at `H2`.
   - Expect: the event feed has two `answer_recorded` events at `H2` with `carried_from_head` `H1`.

### 2. A changed diff resets every item (Must)

1. With both items approved at `H1` (patch id `P`), report `H2` with `diff.patch_id` `Q` and upload claims.
   - Expect: both items have the same `id` as at `H1` but no answer at `H2`, and the verdict is `needs_review` with 0 of 2 cleared.

### 3. A changed item does not carry (Must)

1. With both items approved at `H1` (patch id `P`), report `H2` with patch id `P` and upload claims that change the `location` of the first `left_open` entry, keeping its position and risk.
   - Expect: the first item has no answer at `H2`; the second has a carried approval.

### 9. An item that waits for the claims carries once they arrive (Must)

1. Use a project whose policy flags `app/priv/**` as a sensitive path, and a change request whose diff and claims `decisions` touch `app/priv/repo/a.exs`. At `H1` (patch id `P`), approve the sensitive path item.
2. Report `H2` with patch id `P` and no claims yet.
   - Expect: the sensitive path item has no answer at `H2`.
3. Upload the same claims for `H2`.
   - Expect: the sensitive path item has a carried approval at `H2`.

### 4. A report without a fingerprint carries nothing (Must)

1. With both items approved at `H1` (patch id `P`), report `H2` with no `diff.patch_id` and upload claims.
   - Expect: the git facts report returns `201`, and both items have no answer at `H2`.

### 5. A malformed fingerprint is refused (Must)

1. Report git facts with `diff.patch_id` `abc`.
   - Expect: the API responds `422` with an error on `diff.patch_id`, and the head does not change.
2. Report git facts for a new head `H3` without `diff.patch_id`, then send the same report again with a valid `diff.patch_id`.
   - Expect: the first report returns `201`, the second `200`, and `H3`'s stored git facts still have no `diff.patch_id`.

### 6. The page shows a carried answer (Must)

1. After scenario 1, open the change request's detail page.
   - Expect: each item reads as approved by T at the time T approved it at `H1`, carried from the short form of `H1`, and the review count shows 2 of 2 cleared.

### 7. Rejections and requested changes do not carry (Should)

1. At `H1` (patch id `P`), answer the first item `request_change` with a note and approve the second, then report `H2` with patch id `P` and upload claims.
   - Expect: the first item has no answer at `H2` and no new task was created; the second has a carried approval.

### 8. A withdrawn carried approval stays withdrawn (Should)

1. After scenario 1, withdraw the first item's carried approval in the dashboard, then upload a workflow run at `H2` so the verdict is recomputed.
   - Expect: the first item still has no answer at `H2`, and the verdict counts 1 of 2 cleared.
