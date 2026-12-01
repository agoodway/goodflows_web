## MODIFIED Requirements

### Requirement: A new head starts a full review
Refs: D2, A1
When a `git-facts` report sets a new head, every item of the new head's packet SHALL have `answer` null, except answers carried as "Answers carry to a head with an identical diff" requires. Answers at other heads MUST be kept but MUST NOT count. Answers MUST NOT carry to a new head even when an item's `id` is unchanged, except by that requirement. When a re-report makes an earlier head current again, the answers given at that head SHALL count again.

#### Scenario: Push after approval
- **WHEN** every item of change request 42 is approved at head `a1b2c3d…` and the client reports head `d4e5f6a…` with the same reasons and a different `diff.patch_id`
- **THEN** every item of the new packet has `answer` null and the verdict is `needs_review`

#### Scenario: Earlier head reported again
- **WHEN** every item was approved at head `a1b2c3d…`, head `d4e5f6a…` was then reported, and the identical `a1b2c3d…` report is sent again
- **THEN** the packet's items show the answers given at `a1b2c3d…` and the verdict counts them

### Requirement: Item IDs are rule plus subject digest
Refs: D4
An item's `id` SHALL be `<rule>:<digest>`, where `<digest>` is the lowercase hex SHA-256 of the canonical JSON of the item's subject. A split `question` item's subject is `[<question id>]` and a split `open_item`'s is `[<index>, <risk>]`, with `<index>` its zero-based position in `left_open` as a decimal string; other items use their reason's subject. The same rule and subject MUST give the same `id` at every head. An `id` identifies an item only together with the head it was read at.

#### Scenario: Stable ID across reads
- **WHEN** a client reads the packet twice at the same head
- **THEN** every item has the same `id` in both reads

#### Scenario: Same subject at a new head
- **WHEN** a `path_match` reason with the same glob and matched paths fires at head `a1b2c3d…` and at a later head `d4e5f6a…` whose `diff.patch_id` differs
- **THEN** both packets have an item with the same `id`, and an answer given at `a1b2c3d…` does not appear on the item at `d4e5f6a…`

### Requirement: Answers record their channel
Refs: D5, A2
The channel MUST be `cli` for an answer made through the API, where the key is the request's key, `dashboard` for an answer made in the dashboard, where the key is null and the membership is the signed-in member's, and `carried` for an answer stored by "Answers carry to a head with an identical diff", where the membership and key are those of the answer it carried.

#### Scenario: Dashboard answer in the packet
- **WHEN** member M approves an item at the current head in the dashboard and an `sk_` client then reads the packet
- **THEN** the item's answer is `approve` with `channel` `dashboard`, M's `user_id` and `key_id` null, and the verdict counts it as cleared

## ADDED Requirements

### Requirement: Answers carry to a head with an identical diff
Refs: D2, D3, D4, D7, D8, G1, A1
When the git facts of a change request's current head, for its current target branch and not reported as a retarget, have a `diff.patch_id` equal to that of the git facts of their stored `previous_head` for the same target branch, each item at the current head SHALL get a new answer at the current head copying the previous head's current answer to the same item `id` (its `answer`, `option`, `note`, membership and key), when all of these hold: that answer is `approve` or `choose`; its membership still exists; the item's kind is none of `scenario_set_approval`, `diff_set_weakened` and `diff_only_set`; the item's content is the same as when that answer was given, as D4 defines content; and no answer to the item has ever been stored at the current head. The check SHALL run in every verdict recompute at the current head once claims exist for it, including one after an equal re-report, and a carried answer MUST be stored in that recompute's transaction before its verdict is computed. An answer stored before item content was recorded MUST NOT carry.

#### Scenario: Clean merge of the target
- **WHEN** both items of change request 8 are approved at `H1`, the target is merged into the branch without conflicts, and `H2` is reported with the same `diff.patch_id`
- **THEN** after the claims for `H2` are uploaded, both items have a `carried` `approve` at `H2` and the verdict counts them as cleared

#### Scenario: Item that waits for the claims
- **WHEN** a `sensitive_path` item whose files have claims `decisions` was approved at `H1`, and `H2` is reported with the same fingerprint before its claims
- **THEN** the item has no answer until the claims for `H2` are uploaded, and then has a carried approval

#### Scenario: Open item content changed
- **WHEN** the fingerprints are equal but the claims at `H2` change the `location` of the `left_open` entry behind an approved `open_item`, keeping its index and `risk`
- **THEN** that item has no answer at `H2`

#### Scenario: Withdrawn carried approval stays withdrawn
- **WHEN** a member withdraws a carried approval at `H2` and the verdict is recomputed at `H2`
- **THEN** the item still has no answer at `H2`

### Requirement: Carried answers name their source
Refs: D5, D10, G2, A2
Every answer SHALL have `carried_from`, null for an answer not carried. A carried answer's `carried_from` SHALL be `{"answer_id", "head", "answered_at", "push_key_id"}`: the answer it copied, that answer's head, the time the original answer was given by a person (the same through repeated carries), and the key that reported the current head's git facts. `push_key_id` is null when that key no longer exists; the `answer_recorded` event's `actor` is then built from what remains of the reporting membership and key. A carried answer SHALL otherwise behave as an answer at its head: it counts, a later answer replaces it, a member may withdraw it, and it carries again only under "Answers carry to a head with an identical diff". The OpenAPI document SHALL describe `carried_from`, `channel` `carried` and `diff.patch_id`.

#### Scenario: Carried twice
- **WHEN** T approved an item at `H1` at time `t`, it carried to `H2`, and `H3` is reported with the same fingerprint as `H2`
- **THEN** the answer at `H3` is credited to T with `carried_from.head` `H2` and `carried_from.answered_at` `t`
