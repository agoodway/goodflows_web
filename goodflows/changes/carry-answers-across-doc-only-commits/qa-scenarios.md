---
format: qa-scenarios/2
source: intent
change: "carry-answers-across-doc-only-commits"
specs: af18953
review: null
scenarios:
  - id: 1
    name: "Approvals carry across an archive commit"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry across commits that touch only goodflows docs and ignored paths"
        scenario: "Archive commit"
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
    name: "A later commit that touches code carries nothing"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry across commits that touch only goodflows docs and ignored paths"
        implied: true
      - capability: "change-request-review"
        requirement: "A new head starts a full review"
        implied: true
  - id: 3
    name: "A merge commit carries nothing"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry across commits that touch only goodflows docs and ignored paths"
        implied: true
  - id: 7
    name: "A docs commit under a review-gated paths glob carries nothing"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry across commits that touch only goodflows docs and ignored paths"
        implied: true
  - id: 4
    name: "A commit under the policy's evidence.ignore_paths carries"
    priority: must
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry across commits that touch only goodflows docs and ignored paths"
        implied: true
      - capability: "review-policy"
        requirement: "Ignored evidence paths also decide whether review answers carry"
        implied: true
  - id: 5
    name: "A rename out of reviewed code carries nothing"
    priority: should
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry across commits that touch only goodflows docs and ignored paths"
        implied: true
  - id: 6
    name: "Heads without a fingerprint still carry"
    priority: should
    covers:
      - capability: "change-request-review"
        requirement: "Answers carry across commits that touch only goodflows docs and ignored paths"
        implied: true
---

# QA: carry-answers-across-doc-only-commits

Run against a seeded GoodFlows Web instance with a project on the default policy, an `sk_` key, and a change request whose claims give two `open_item` review items. Report git facts by hand through the API, choosing `commits`, `parents`, `changed_files` and `diff.patch_id`.

## Scenarios

### 1. Approvals carry across an archive commit (Must)

1. Report git facts for head `H1` with merge base `B` and `diff.patch_id` `P`, upload claims, and approve both items as member T.
   - Expect: the verdict counts 2 of 2 items cleared.
2. Report git facts for head `H2` with merge base `B`, `diff.patch_id` `Q`, and commits ending `H1`, `H2`, where `H2` has the single parent `H1` and its `changed_files` rename `goodflows/changes/x/change.md` to `goodflows/changes/archive/2026-12-04-x/change.md` and modify `goodflows/specs/cap/spec.md`. Upload the same claims for `H2`.
   - Expect: the packet at `H2` shows both items with an `approve` credited to T, channel `carried`, `carried_from.head` `H1`, and `carried_from.push_key_id` the key that reported `H2`.
   - Expect: the verdict is `mergeable` with 2 of 2 cleared at `H2`.

### 2. A later commit that touches code carries nothing (Must)

1. With both items approved at `H1`, report `H2` as in scenario 1, but with `H2`'s `changed_files` also modifying `app/lib/x.ex`, and upload claims.
   - Expect: both items have no answer at `H2` and the verdict is `needs_review` with 0 of 2 cleared.

### 3. A merge commit carries nothing (Must)

1. With both items approved at `H1`, report `H2` with merge base `B` and commits ending `H1`, `H2`, where `H2` has two parents and its `changed_files` modify only `goodflows/specs/cap/spec.md`, and upload claims.
   - Expect: both items have no answer at `H2`.

### 7. A docs commit under a review-gated paths glob carries nothing (Must)

1. Write a policy whose `paths` sends `goodflows/specs/**` to `needs_review`. Report `H1` whose diff modifies `goodflows/specs/cap/spec.md` and `lib/a.ex`, upload claims, and approve every item, the `sensitive_path` item included.
2. Report `H2` as in scenario 1, with `H2`'s only changed file a modification of `goodflows/specs/cap/spec.md`, and upload claims.
   - Expect: no item has an answer at `H2`.

### 4. A commit under the policy's evidence.ignore_paths carries (Must)

1. With both items approved at `H1`, report `H2` as in scenario 1, but with `H2`'s `changed_files` modifying only `docs/guide.txt` (the default policy ignores `docs/**`), and upload claims.
   - Expect: both items have a `carried` `approve` at `H2`.
2. Read `GET /api/v1/openapi`.
   - Expect: the description of the policy document's `evidence.ignore_paths` and of the policy version's `builtin_ignore_paths` each say that these paths also decide whether review answers carry.

### 5. A rename out of reviewed code carries nothing (Should)

1. With both items approved at `H1`, report `H2` as in scenario 1, but with `H2`'s only changed file a rename from `app/lib/x.ex` to `goodflows/changes/x/notes.ex`, and upload claims.
   - Expect: both items have no answer at `H2`.

### 6. Heads without a fingerprint still carry (Should)

1. Repeat scenario 1 with neither `H1` nor `H2` reporting `diff.patch_id`.
   - Expect: both items have a `carried` `approve` at `H2`.
