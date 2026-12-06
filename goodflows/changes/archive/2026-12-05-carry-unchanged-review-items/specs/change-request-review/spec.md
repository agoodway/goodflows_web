## ADDED Requirements

### Requirement: Answers carry to a new head when the item did not change
Refs: D2, D3, D4, D5, D6, D7, G1, A1, A2
When the current policy's `review.carry` is `unchanged_items` and the git facts of the change request's current head, for its current target branch, were not stored as a retarget, each item at the current head SHALL get a copy of its latest earlier answer, the one its packet `earlier_answer` names, as a `carried` answer at the current head when all of these hold: that answer is `approve` or `choose`, and for `choose` its `option` is still offered; its membership still exists; the item's kind is none of `scenario_set_approval`, `diff_set_weakened` and `diff_only_set`; the item's content is the same as when that answer was given (an answer without recorded content never carries); no answer to the item was stored at any head after that answer, and none was ever stored at the current head; and the item's paths are unchanged. An `open_item`'s paths are its `location` without a `:<line>` or `:<line>-<line>` suffix, an `unmapped_area` item's are its subject paths, an `undriven_feature` item's are its `data.paths`, and a `sensitive_path` item is checked by its keys instead: a blob key counts as unchanged and a path key goes through the path check. Every other kind has none and carries on its content alone. A path has a `blob` only as the `path` of a `diff.files` entry. A path is unchanged when the answered head's git facts for the same target branch and the current head's both give it a `blob` and the blobs are equal; when both give it a `blob` and they differ, it changed. Otherwise it is unchanged when the answered head is the `sha` of an entry of the current head's `commits`, each later entry's first parent is the `sha` of the entry before it (for the first, the answered head), no later entry, merge commits included, names the path as a `path` or `old_path` in its `changed_files`, and the path is a `path` or `old_path` in the head's `diff.files` or some listed commit's `changed_files`. A path that is neither SHALL count as changed. The other carry routes SHALL run first, and this one SHALL consider only items still unanswered at the head. It SHALL apply in the recompute after a policy write that sets `unchanged_items`, and switching back to `identical_diff` MUST NOT remove a stored carried answer. The check SHALL run in the same recomputes as the other carries, and the copy SHALL be stored and recorded as they store theirs.

## MODIFIED Requirements

### Requirement: A new head starts a full review
Refs: D5
When a `git-facts` report sets a new head, every item of the new head's packet SHALL have `answer` null, except answers carried as "Answers carry to a head with an identical diff", "Answers carry across commits that touch only goodflows docs and ignored paths" or "Answers carry to a new head when the item did not change" requires. Answers at other heads MUST be kept but MUST NOT count. Answers MUST NOT carry to a new head even when an item's `id` is unchanged, except by those requirements. When a re-report makes an earlier head current again, the answers given at that head SHALL count again.

#### Scenario: Push after approval
- **WHEN** every item of change request 42 is approved at head `a1b2c3d…` and the client reports head `d4e5f6a…` with the same reasons, a different `diff.patch_id`, and a commit after `a1b2c3d…` that changes `app/lib/x.ex`
- **THEN** every item of the new packet has `answer` null and the verdict is `needs_review`

#### Scenario: Earlier head reported again
- **WHEN** every item was approved at head `a1b2c3d…`, head `d4e5f6a…` was then reported, and the identical `a1b2c3d…` report is sent again
- **THEN** the packet's items show the answers given at `a1b2c3d…` and the verdict counts them

### Requirement: Answers record their channel
Refs: D5
The channel MUST be `cli` for an answer made through the API, where the key is the request's key, `dashboard` for an answer made in the dashboard, where the key is null and the membership is the signed-in member's, and `carried` for an answer stored by "Answers carry to a head with an identical diff", "Answers carry across commits that touch only goodflows docs and ignored paths" or "Answers carry to a new head when the item did not change", where the membership and key are those of the answer it carried.

#### Scenario: Dashboard answer in the packet
- **WHEN** member M approves an item at the current head in the dashboard and an `sk_` client then reads the packet
- **THEN** the item's answer is `approve` with `channel` `dashboard`, M's `user_id` and `key_id` null, and the verdict counts it as cleared

### Requirement: Carried answers name their source
Refs: D5
Every answer SHALL have `carried_from`, null for an answer not carried. A carried answer's `carried_from` SHALL be `{"answer_id", "head", "answered_at", "push_key_id"}`: the answer it copied, that answer's head, the time the original answer was given by a person (the same through repeated carries), and the key that reported the current head's git facts. `push_key_id` is null when that key no longer exists; the `answer_recorded` event's `actor` is then built from what remains of the reporting membership and key. A carried answer SHALL otherwise behave as an answer at its head: it counts, a later answer replaces it, a member may withdraw it, and it carries again only under "Answers carry to a head with an identical diff", "Answers carry across commits that touch only goodflows docs and ignored paths" or "Answers carry to a new head when the item did not change". The OpenAPI document SHALL describe `carried_from`, `channel` `carried` and `diff.patch_id`.

#### Scenario: Carried twice
- **WHEN** T approved an item at `H1` at time `t`, it carried to `H2`, and `H3` is reported with the same fingerprint as `H2`
- **THEN** the answer at `H3` is credited to T with `carried_from.head` `H2` and `carried_from.answered_at` `t`

