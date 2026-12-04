## ADDED Requirements

### Requirement: Answers carry across commits that touch only goodflows docs and ignored paths
Refs: D1, D2, D3, D4, D5, G1, A1
Answers SHALL also carry, under the same per-item conditions, at the same recomputes and stored the same way as "Answers carry to a head with an identical diff" requires, when the git facts of the change request's current head, for its current target branch and not reported as a retarget, and the git facts of their stored `previous_head` for the same target branch have the same `target.merge_base`, `previous_head` is the `sha` of an entry of the current head's `commits`, at least one entry follows it, and the entries after it form a chain from it, each with exactly one parent that is the `sha` of the entry before it (for the first, `previous_head`), no `path` or `old_path` in their `changed_files` matches a policy `paths` glob whose outcome is not `ignore`, and every `changed_files` entry's `path`, and `old_path` when present, matches `goodflows/changes/**`, `goodflows/specs/**`, or a glob of the effective `evidence.ignore_paths` or the built-in ignore paths of the policy the verdict is computed with. This SHALL hold whether or not either head's git facts have `diff.patch_id`.

#### Scenario: Archive commit
- **WHEN** both items of a change request are approved at `H1`, and `H2` adds one commit on top of `H1` that moves `goodflows/changes/x/change.md` to `goodflows/changes/archive/2026-12-04-x/change.md` and edits `goodflows/specs/cap/spec.md`, with a different `diff.patch_id`
- **THEN** after the claims for `H2` are uploaded, both items have a `carried` `approve` at `H2`

## MODIFIED Requirements

### Requirement: A new head starts a full review
Refs: D3
When a `git-facts` report sets a new head, every item of the new head's packet SHALL have `answer` null, except answers carried as "Answers carry to a head with an identical diff" or "Answers carry across commits that touch only goodflows docs and ignored paths" requires. Answers at other heads MUST be kept but MUST NOT count. Answers MUST NOT carry to a new head even when an item's `id` is unchanged, except by those requirements. When a re-report makes an earlier head current again, the answers given at that head SHALL count again.

#### Scenario: Push after approval
- **WHEN** every item of change request 42 is approved at head `a1b2c3d…` and the client reports head `d4e5f6a…` with the same reasons, a different `diff.patch_id`, and a commit after `a1b2c3d…` that changes `app/lib/x.ex`
- **THEN** every item of the new packet has `answer` null and the verdict is `needs_review`

#### Scenario: Earlier head reported again
- **WHEN** every item was approved at head `a1b2c3d…`, head `d4e5f6a…` was then reported, and the identical `a1b2c3d…` report is sent again
- **THEN** the packet's items show the answers given at `a1b2c3d…` and the verdict counts them

### Requirement: Answers record their channel
Refs: D3
The channel MUST be `cli` for an answer made through the API, where the key is the request's key, `dashboard` for an answer made in the dashboard, where the key is null and the membership is the signed-in member's, and `carried` for an answer stored by "Answers carry to a head with an identical diff" or "Answers carry across commits that touch only goodflows docs and ignored paths", where the membership and key are those of the answer it carried.

#### Scenario: Dashboard answer in the packet
- **WHEN** member M approves an item at the current head in the dashboard and an `sk_` client then reads the packet
- **THEN** the item's answer is `approve` with `channel` `dashboard`, M's `user_id` and `key_id` null, and the verdict counts it as cleared

### Requirement: Carried answers name their source
Refs: D3
Every answer SHALL have `carried_from`, null for an answer not carried. A carried answer's `carried_from` SHALL be `{"answer_id", "head", "answered_at", "push_key_id"}`: the answer it copied, that answer's head, the time the original answer was given by a person (the same through repeated carries), and the key that reported the current head's git facts. `push_key_id` is null when that key no longer exists; the `answer_recorded` event's `actor` is then built from what remains of the reporting membership and key. A carried answer SHALL otherwise behave as an answer at its head: it counts, a later answer replaces it, a member may withdraw it, and it carries again only under "Answers carry to a head with an identical diff" or "Answers carry across commits that touch only goodflows docs and ignored paths". The OpenAPI document SHALL describe `carried_from`, `channel` `carried` and `diff.patch_id`.

#### Scenario: Carried twice
- **WHEN** T approved an item at `H1` at time `t`, it carried to `H2`, and `H3` is reported with the same fingerprint as `H2`
- **THEN** the answer at `H3` is credited to T with `carried_from.head` `H2` and `carried_from.answered_at` `t`
