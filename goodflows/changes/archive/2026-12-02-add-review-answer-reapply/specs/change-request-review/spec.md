## ADDED Requirements

### Requirement: Items show their latest earlier answer
Refs: D1, G1
Each packet item MUST have `earlier_answer`. It SHALL be null when no current answer to the same item `id` exists at a head other than the packet's head. Otherwise it SHALL be `{"answer", "reapplicable", "not_reapplicable_reason", "changed_since", "content_changed"}`, where `answer` is the most recently stored such answer, in the same shape as an item's `answer` and with its own `head`. A replaced or withdrawn answer is not current.

### Requirement: Earlier answers never count
Refs: A1, N1
An earlier answer MUST NOT count toward the verdict and MUST NOT appear as the item's `answer`.

### Requirement: An earlier answer says whether it can be re-applied
Refs: D2
`reapplicable` SHALL be true exactly when the item's kind is none of `scenario_set_approval`, `diff_set_weakened` and `diff_only_set`, the earlier answer is `approve` or `choose`, for `choose` its `option` is still one of the question's `options` at the head, and no answer to the item has ever been stored at the head, including a carried or withdrawn one. Otherwise `not_reapplicable_reason` SHALL be the first failing check, in that order: `kind`, `answer`, `option_removed` or `answered_at_head`. It SHALL be null when `reapplicable` is true.

#### Scenario: Withdrawn at the head
- **WHEN** an item's carried approval at the head was withdrawn
- **THEN** `reapplicable` is false and `not_reapplicable_reason` is `answered_at_head`

### Requirement: An earlier answer says what changed since
Refs: D3, G1
`changed_since` SHALL be null when the earlier answer's head is not the `sha` of a commit in the current head's stored `git-facts.commits`. Otherwise it SHALL be `{"commits", "item_paths", "item_paths_changed"}`, with no list of changed files. `commits` is the number of commits after that one, and the later commits' changed paths are the union of their `changed_files` `path`s and `old_path`s. `item_paths` SHALL be an `open_item`'s `location` without a trailing `:<line>` or `:<line>-<line>` suffix, or a `sensitive_path` item's matched paths (its subject after the glob), and null for every other kind. `item_paths_changed` SHALL be whether the later commits' changed paths contain any of `item_paths`. It SHALL be null when `item_paths` is null, and also when an `open_item`'s stripped location is not a `path` or `old_path` in the head's `diff.files` or in any listed commit's `changed_files`. `content_changed` SHALL be whether the item's content, as carried answers compare it, differs from the content recorded with the earlier answer, and null when the earlier answer has no recorded content.

#### Scenario: Moved open item
- **WHEN** an approved `open_item` keeps its index and risk but its location moves from `app/a.py:10` to `app/b.py:5`, and no later commit touched `app/b.py`
- **THEN** `item_paths_changed` is false and `content_changed` is true

### Requirement: Re-apply earlier answers
Refs: D5, G2
`POST /api/v1/projects/:project/change-requests/:number/review/reapply` SHALL accept a JSON body with `head` (required string) and `item_ids` (1 to 200 unique strings), and no other key. It SHALL follow the answer route's key, project, change request and answerer rules, and return `409` without `errors.head` for a `merged` or `closed` change request, before body validation. A `head` that is not the current head MUST return `409` with the current head in `errors.head` and store nothing; this check SHALL come after body validation and before any `item_ids` check. The route SHALL be described in `/api/v1/openapi` with its body, its response and responses `201`, `401`, `403`, `404`, `409` and `422`, together with `earlier_answer` on items and `reapplied_from` on answers.

### Requirement: Reapply is all or nothing
Refs: D5, D8, A1
Each id MUST be an item at the head whose `earlier_answer.reapplicable` is true, or the route returns `422` with an error on `item_ids[<index>]` that names the item's `not_reapplicable_reason` (or that the id is not an item at the head, or that the item has no earlier answer) and stores nothing. Otherwise the route SHALL store, in one transaction under the change request's lock, one answer per item at the head, each copying the earlier answer's `answer`, `option` and `note`, made by the request's membership and key with channel `cli`. It SHALL recompute the verdict once and return `201` with `data`: the stored answers in `item_ids` order.

#### Scenario: One id not re-applicable
- **WHEN** the client posts two ids and the second item's earlier answer is `request_change`
- **THEN** the API responds `422` with an error on `item_ids[1]` naming `answer`, and stores no answer

### Requirement: Re-applied answers name their source
Refs: D5, D6, D9, G3
Every answer SHALL have `reapplied_from`, null for an answer not re-applied. A re-applied answer's `reapplied_from` SHALL be `{"answer_id", "head", "answered_by": {"user_id", "key_id"}, "answered_at"}`: the answer it copied and that answer's head, and the person and time of the original decision, which for a copied carried answer are those its `carried_from` leads back to. `answered_by.user_id` is null when the original member has since left the account, and `key_id` is null when that key no longer exists; such an earlier answer can still be re-applied. A re-applied answer SHALL otherwise behave as an answer given directly at the head: it counts, a later answer replaces it, a member may withdraw it, and it carries only as carried answers do.

#### Scenario: Re-applying a carried answer
- **WHEN** T approved an item at `H1` at time `t`, it carried to `H2`, `H3` changed the diff, and M re-applies it at `H3`
- **THEN** the answer at `H3` is answered by M, and its `reapplied_from` has `head` `H2`, T as `answered_by` and `answered_at` `t`
