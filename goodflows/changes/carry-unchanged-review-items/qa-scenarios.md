---
format: qa-scenarios/2
source: intent
change: "carry-unchanged-review-items"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Unchanged items carry after a fix in another file"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry to a new head when the item did not change"
        implied: true
      - capability: "change-request-review"
        requirement: "A new head starts a full review"
        implied: true
      - capability: "change-request-review"
        requirement: "Answers record their channel"
        implied: true
      - capability: "change-request-review"
        requirement: "Carried answers name their source"
        implied: true
  - id: 2
    name: "Nothing carries this way under the default policy"
    priority: must
    covers:
      - capability: "review-policy"
        requirement: "review.carry chooses how review answers carry"
        implied: true
      - capability: "review-policy"
        requirement: "A project without a policy uses version 0"
        implied: true
  - id: 3
    name: "An item whose file changed does not carry"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry to a new head when the item did not change"
        implied: true
  - id: 4
    name: "After a merge of the target, equal blobs carry and missing blobs do not"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry to a new head when the item did not change"
        implied: true
  - id: 5
    name: "Withdrawn answers and rejections do not carry"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry to a new head when the item did not change"
        implied: true
  - id: 6
    name: "The policy accepts review.carry and refuses other values"
    priority: must
    covers:
      - capability: "review-policy"
        requirement: "review.carry chooses how review answers carry"
        implied: true
      - capability: "review-policy"
        requirement: "The policy document has fixed sections"
        implied: true
      - capability: "review-policy"
        requirement: "Each section holds fixed keys"
        implied: true
  - id: 8
    name: "An answer from an older head carries once the file is restored"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry to a new head when the item did not change"
        implied: true
  - id: 9
    name: "Unmapped area items do not carry when their file changed"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry to a new head when the item did not change"
        implied: true
  - id: 10
    name: "A carry chain keeps the original time"
    priority: should
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry to a new head when the item did not change"
        implied: true
      - capability: "change-request-review"
        requirement: "Carried answers name their source"
        implied: true
  - id: 7
    name: "A changed one_way_door does not carry"
    priority: should
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry to a new head when the item did not change"
        implied: true
---

# QA: carry-unchanged-review-items

Run against a seeded GoodFlows Web instance with an `sk_` key and a change request whose claims give an `open_item` at `lib/a.ex:10` and a `one_way_door` item. Write policies and report git facts by hand through the API, choosing `commits`, `changed_files` and `blob`. Unless a step says otherwise, every head's `diff.files` lists `lib/a.ex` (H1 adds it), so a head without blobs can show it unchanged by its commits.

## Scenarios

### 1. Unchanged items carry after a fix in another file (Must)

1. Write a policy with `review.carry` `unchanged_items`. Report `H1`, upload claims, and approve both items as member T.
2. Report `H2` whose only commit after `H1` changes `lib/b.ex` and has a new `diff.patch_id`, and upload the same claims.
   - Expect: both items have an `approve` at `H2` credited to T, channel `carried`, `carried_from.head` `H1`, and the verdict counts 2 of 2 cleared.

### 2. Nothing carries this way under the default policy (Must)

1. Read the policy of a project that never wrote one.
   - Expect: `effective.review.carry` is `identical_diff` and `active_settings` contains `review.carry`.
2. Repeat scenario 1 on that project without writing a policy.
   - Expect: neither item has an answer at `H2`.

### 3. An item whose file changed does not carry (Must)

1. With `unchanged_items` and both items approved at `H1`, report `H2` whose commit changes `lib/a.ex`, and upload the same claims.
   - Expect: the `open_item` has no answer at `H2`; the `one_way_door` item has a `carried` approve.

### 4. After a merge of the target, equal blobs carry and missing blobs do not (Must)

1. With `unchanged_items`, report `H1` with `lib/a.ex` `blob` `X`, upload claims and approve the `open_item`. Report `H2` that merges the target (two parents, `changed_files` including `lib/a.ex`) with `lib/a.ex` `blob` `X` in `diff.files`, and upload claims.
   - Expect: the `open_item` has a `carried` approve at `H2`.
2. Repeat on another change request with no `blob` on either head.
   - Expect: the `open_item` has no answer at `H2`.

### 5. Withdrawn answers and rejections do not carry (Must)

1. With `unchanged_items`, approve the `open_item` at `H1`, report `H2` with an unrelated change so it carries, then withdraw it at `H2` in the dashboard. Report `H3` with an unrelated change and upload claims.
   - Expect: the `open_item` has no answer at `H3`.
2. On another change request, answer the `open_item` `request_change` at `H1`, report `H2` with an unrelated change, and upload claims.
   - Expect: the item has no answer at `H2`.

### 6. The policy accepts review.carry and refuses other values (Must)

1. As an admin, write a policy with `review.carry` `unchanged_items`.
   - Expect: `201`, and the version's effective `review.carry` is `unchanged_items`.
2. Write a policy with `review.carry` `always`.
   - Expect: `422` with an error on `policy.review.carry`, and the current version is unchanged.

### 8. An answer from an older head carries once the file is restored (Must)

1. With `unchanged_items`, report `H1` with `lib/a.ex` `blob` `X`, upload claims and approve the `open_item` at `lib/a.ex:10`. Report `H2` with `lib/a.ex` `blob` `Y` and upload claims.
   - Expect: the item has no answer at `H2`.
2. Report `H3`, a rebase onto a new merge base, with `lib/a.ex` `blob` `X`, and upload the same claims.
   - Expect: the item has a `carried` approve at `H3` with `carried_from.head` `H1`.

### 9. Unmapped area items do not carry when their file changed (Must)

1. With `unchanged_items` and `coverage.unmapped_areas` `needs_review`, approve an `unmapped_area` item for `lib/x.ex` at `H1`. Report `H2` whose commit changes `lib/x.ex` again, without blobs, and upload claims.
   - Expect: the item has the same `id` at `H2` and no answer.

### 10. A carry chain keeps the original time (Should)

1. With `unchanged_items`, approve the `open_item` at `H1` at time `t`, then report `H2` and `H3`, each changing only `lib/b.ex`, uploading claims each time.
   - Expect: at `H3` the item's answer is `carried` with `carried_from.head` `H2` and `carried_from.answered_at` `t`.

### 7. A changed one_way_door does not carry (Should)

1. With `unchanged_items` and the `one_way_door` item approved at `H1`, report `H2` whose claims change `door_reason`, and upload them.
   - Expect: the `one_way_door` item has no answer at `H2`.
