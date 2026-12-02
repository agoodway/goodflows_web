---
format: qa-scenarios/2
source: intent
change: "add-review-answer-reapply"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "An item shows its earlier answer without counting it"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Items show their latest earlier answer"
        implied: true
      - capability: "change-request-review"
        requirement: "Earlier answers never count"
        implied: true
      - capability: "change-request-dashboard"
        requirement: "The detail page shows earlier answers"
        implied: true
  - id: 2
    name: "Changed since names the commits and whether the item's paths moved"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "An earlier answer says what changed since"
        implied: true
  - id: 3
    name: "Re-apply two approvals through the API"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Re-apply earlier answers"
        implied: true
      - capability: "change-request-review"
        requirement: "Re-applied answers name their source"
        implied: true
      - capability: "project-events"
        requirement: "Each event type carries its change"
        implied: true
  - id: 4
    name: "One bad id stores nothing"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Reapply is all or nothing"
        implied: true
      - capability: "change-request-review"
        requirement: "An earlier answer says whether it can be re-applied"
        implied: true
  - id: 5
    name: "Bulk re-apply in the dashboard leaves out the changed item"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "Members re-apply earlier answers in the dashboard"
        implied: true
      - capability: "change-request-dashboard"
        requirement: "Dashboard re-apply has the API's effects"
        implied: true
      - capability: "change-request-dashboard"
        requirement: "Unmapped and undriven items can be approved in bulk"
        implied: true
  - id: 6
    name: "Re-apply after the head moved stores nothing"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "Dashboard re-apply has the API's effects"
        implied: true
      - capability: "change-request-review"
        requirement: "Re-apply earlier answers"
        implied: true
  - id: 7
    name: "A carried item offers no re-apply"
    priority: should
    covers:
      - capability: "change-request-review"
        requirement: "An earlier answer says whether it can be re-applied"
        implied: true
  - id: 8
    name: "After a rebase the item says it cannot tell what changed"
    priority: should
    covers:
      - capability: "change-request-dashboard"
        requirement: "The detail page shows earlier answers"
        implied: true
      - capability: "change-request-review"
        requirement: "An earlier answer says what changed since"
        implied: true
  - id: 9
    name: "A moved open item is left out of the bulk re-apply"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "An earlier answer says what changed since"
        implied: true
      - capability: "change-request-dashboard"
        requirement: "Members re-apply earlier answers in the dashboard"
        implied: true
  - id: 10
    name: "A withdrawn item cannot be re-applied"
    priority: should
    covers:
      - capability: "change-request-review"
        requirement: "An earlier answer says whether it can be re-applied"
        implied: true
---

# QA: add-review-answer-reapply

Run against a seeded GoodFlows Web instance with a project, two members T and M, an `sk_` key, and a change request whose claims give two `open_item` items located in `app/a.py:10` and `app/b.py:20`. Report git facts by hand through the API.

## Scenarios

### 1. An item shows its earlier answer without counting it (Must)

1. At head `H1`, approve both items as T with a note on the first. Report `H2` (commits `H1` then one commit changing `README.md`, different `diff.patch_id`) and upload claims.
   - Expect: both items have `answer` null and `earlier_answer.answer` T's approve at `H1`, the first with its note.
   - Expect: the verdict counts 0 of 2 cleared.
   - Expect: the detail page shows each earlier answer apart from the current answer, with T and the short `H1`.

### 2. Changed since names the commits and whether the item's paths moved (Must)

1. With both items approved at `H1`, report `H2` whose one commit after `H1` changes `app/a.py`.
   - Expect: both items have `changed_since.commits` 1, no list of changed files, and `content_changed` false.
   - Expect: the first item has `item_paths` `["app/a.py"]` and `item_paths_changed` true; the second has `item_paths_changed` false.

### 3. Re-apply two approvals through the API (Must)

1. After scenario 1, post `{"head": "H2", "item_ids": [<both ids>]}` to the reapply route with the `sk_` key.
   - Expect: `201` with two `approve` answers at `H2`, in the posted order, each with `reapplied_from.head` `H1`, T's answer id, T as `answered_by` and the time T approved.
   - Expect: the verdict counts 2 of 2 cleared.
   - Expect: the feed has two `answer_recorded` events at `H2` with `reapplied_from_head` `H1`.

### 4. One bad id stores nothing (Must)

1. At `H1` answer the second item `request_change` with a note; report `H2` with a changed diff and upload claims. Read the packet.
   - Expect: the second item has `reapplicable` false and `not_reapplicable_reason` `answer`.
2. Post both ids to the reapply route.
   - Expect: `422` with an error on `item_ids[1]` naming `answer`, and neither item has an answer at `H2`.

### 5. Bulk re-apply in the dashboard leaves out the changed item (Must)

1. After scenario 2's setup, sign in as M and open the detail page.
   - Expect: the bulk re-apply action covers 1 item; the first item offers its own re-apply.
2. Use the bulk action and confirm the dialog.
   - Expect: the dialog listed only the second item with T's earlier approval before confirming.
   - Expect: the second item reads as approved by M, re-applied from T's answer at the short `H1`; the first stays unanswered; the count shows 1 of 2 cleared.

### 6. Re-apply after the head moved stores nothing (Must)

1. As M, open a re-apply dialog at `H2`, report `H3` through the API, then confirm.
   - Expect: nothing is stored at `H2` or `H3`, and the page says a new head was reported.
2. Post the reapply route with `head` `H2`.
   - Expect: `409` with `errors.head` `H3`.

### 7. A carried item offers no re-apply (Should)

1. Approve both items at `H1`, report `H2` with the same `diff.patch_id` and upload claims so the approvals carry.
   - Expect: both items have `reapplicable` false with `not_reapplicable_reason` `answered_at_head`, and the page offers no re-apply action.

### 8. After a rebase the item says it cannot tell what changed (Should)

1. Approve an item at `H1`, then report `H2` whose commits do not include `H1`, with a different `diff.patch_id`.
   - Expect: the item's `changed_since` is null, the page says it cannot tell what changed since, and no bulk re-apply covers it.

### 9. A moved open item is left out of the bulk re-apply (Must)

1. Approve both items at `H1`, with `app/c.py` among `H1`'s commit files. Report `H2` with one commit changing `README.md` and a different `diff.patch_id`, and upload claims that move the first `left_open` entry to `app/c.py:5`, keeping its position and risk.
   - Expect: the first item has `item_paths_changed` false and `content_changed` true; the second has both false.
2. Open the detail page as M.
   - Expect: the bulk re-apply covers only the second item; the first offers its own re-apply and says the item changed.

### 10. A withdrawn item cannot be re-applied (Should)

1. Approve an item at `H1` as T, report `H2` with a changed `diff.patch_id` and upload claims, then re-apply T's approval at `H2` and withdraw it in the dashboard.
   - Expect: the item has no answer at `H2`, its `earlier_answer` is T's approval at `H1`, and `reapplicable` is false with `not_reapplicable_reason` `answered_at_head`.
   - Expect: the page offers no re-apply for the item, and the item can still be approved normally.
