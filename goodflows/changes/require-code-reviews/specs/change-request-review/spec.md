## MODIFIED Requirements

### Requirement: Each kind comes from fixed rules
Refs: D15
Each item kind SHALL come only from fixed reasons. `scenario_set_approval`, `diff_only_set`, `diff_set_weakened`, `spec_gap`, `one_way_door`, `unmapped_area`, `undriven_feature` and `merge_conflict_resolved` come from the rule of the same name; `failed_scenario` from `should_failed`; `not_run` from `should_not_run`; `unproven_claim` from `proof_below_minimum`; `question` and `open_item` from `open_items`; `sensitive_path` from `path_match`; `size` from `max_changed_files` or `max_changed_lines`; `code_review` from `code_review_needs_person`.

#### Scenario: Spec gap item
- **WHEN** `scenarios.spec_gaps` is `needs_review` and the graded intent set has a `no_check` row
- **THEN** the packet has a `spec_gap` item with rule `spec_gap`

#### Scenario: Weakened diff set item
- **WHEN** the verdict has `diff_set_weakened` reasons for `S3` and `S5`
- **THEN** the packet has two `diff_set_weakened` items, with subjects `["diff", "S3"]` and `["diff", "S5"]`

### Requirement: Item data per kind
Refs: D9, D15, D16
Each item's `data` SHALL carry what a reviewer needs for its kind, from stored inputs at the head. Hunks MUST come only from the claims document's `decisions`; the server MUST NOT serve any other diff content. The kinds are listed in this requirement's scenarios; an item of any other kind MUST NOT be served.

#### Scenario: Scenario set approval item
- **WHEN** the item kind is `scenario_set_approval`
- **THEN** `data` has the set `digest`, `version`, the last approved `digest` or null, and the version comparison by scenario ID with weakening changes (Must removed, Must demoted) listed first

#### Scenario: Diff-only set item
- **WHEN** the item kind is `diff_only_set`
- **THEN** `data` has the diff set `digest`, `revision`, and its scenario IDs with priorities and results from counted runs, unchanged in value and shape, plus `version`, the diff set version the verdict's `scenarios.diff.version` holds, and `graded`, whether that version names the head

#### Scenario: Weakened diff set item
- **WHEN** the item kind is `diff_set_weakened`
- **THEN** `data` has the scenario `id`, the `change` (`removed` or `demoted`), `from_priority` and `to_priority`, the current diff `version` and `digest`, the baseline `version` and `digest`, and `edited_musts`: the IDs of scenarios that are `must` in both the baseline and the current version and whose section digest differs, or `[]`

#### Scenario: Failed scenario item
- **WHEN** the item kind is `failed_scenario` (from a `should_failed` reason)
- **THEN** `data` has the scenario `id` and `priority` `should`, the set `digest`, the counted run's `run_id`, `commit`, `failed_step` and `reason`, and its artifacts

#### Scenario: Not run item
- **WHEN** the item kind is `not_run` (from a `should_not_run` reason)
- **THEN** `data` has the scenario `id`, `priority` `should`, the set `digest`, and the newest counted run's `run_id` and `reason`

#### Scenario: Spec gap item data
- **WHEN** the item kind is `spec_gap` (from a `spec_gap` reason)
- **THEN** `data` has the coverage row's `capability`, `requirement` and `scenario`, the intent set `digest` and `version`, and `covering_claims`: each `safe_because` entry at the head whose `covers` names that row (all below `claims.min_proof_level`, or the gap would be closed) with `fact`, `proof` and `evidence`, or `[]`

#### Scenario: One-way door item
- **WHEN** the item kind is `one_way_door`
- **THEN** `data` has `door_reason`, `reach`, and every claims `decisions` entry with `id`, `path`, `hunk` and `note`

#### Scenario: Unproven claim item
- **WHEN** the item kind is `unproven_claim` (from a `proof_below_minimum` reason)
- **THEN** `data` has `min_proof_level` and every `safe_because` entry below it with `fact`, `location`, `proof`, `evidence` and `covers` (absent ones as null)

#### Scenario: Open item
- **WHEN** the item kind is `open_item`
- **THEN** `data` has the `left_open` entry's `risk`, `location` and `affected`

#### Scenario: Question item
- **WHEN** the item kind is `question`
- **THEN** `data` has the question's `id`, `text`, `options` and `recommendation`

#### Scenario: Sensitive path item
- **WHEN** the item kind is `sensitive_path` (from a `path_match` reason, one item per policy entry)
- **THEN** `data` has the policy `glob`, the matched files with `path`, `old_path`, `additions` and `deletions`, and the claims `decisions` whose `path` is among them

#### Scenario: Size item
- **WHEN** the item kind is `size` (one item per `max_changed_files` or `max_changed_lines` reason)
- **THEN** `data` has `limit` (`max_changed_files` or `max_changed_lines`, the item's rule), `changed_files`, `changed_lines`, `max_changed_files` and `max_changed_lines`

#### Scenario: Unmapped area item
- **WHEN** the item kind is `unmapped_area`
- **THEN** `data` has the changed paths that match no feature's globs and the feature index version

#### Scenario: Undriven feature item
- **WHEN** the item kind is `undriven_feature`
- **THEN** `data` has the feature `id`, `title`, and the changed paths that map to it

#### Scenario: Code review item
- **WHEN** the item kind is `code_review`
- **THEN** `data` has the subject review's `review_id`, `commit`, `dirty`, `outcome`, `reviewer` and `finding_counts`, and `failed_reviews`, the number of failed counting reviews since the last counting `ship`, and nothing in it changes when only the head changes

#### Scenario: Merge conflict resolution item data
- **WHEN** the item kind is `merge_conflict_resolved`
- **THEN** `data` has the policy `glob`, or the feature's `id` and `title`, the matched resolved `paths`, and the resolution's `commit`, `base` and `patch_id`

### Requirement: Who may answer
Refs: D7, G2
Any `sk_` key of the account SHALL answer any item except `scenario_set_approval` and `diff_set_weakened`. Answers on those two kinds MUST follow the policy's `scenarios.approver`: `any` allows any `sk_` key, `other_member` requires a membership other than the one that opened the change request, and `admin` requires an owner or admin. When the answerer is the project's orchestrator, `orchestrator.answer_reviews` of the current policy SHALL also allow the item, for an answer and for a re-applied one: `none` allows no item, `ordinary` every item except those of kind `sensitive_path`, `one_way_door`, `question` and `code_review` and a `merge_conflict_resolved` item whose subject names a policy glob, and `any` every item. This check SHALL come right after the `scenarios.approver` check, so that refusal wins when both refuse. Answers the orchestrator already gave SHALL keep carrying to new heads as other members' do, whatever the limits say now. An answer that limit refuses MUST return `403` with `errors.error` `orchestrator_forbidden`. A refused answer MUST return `403` and store nothing. `pk_` and `ck_` keys MUST return `403`.

#### Scenario: Author approves under other_member
- **WHEN** `scenarios.approver` is `other_member` and the membership that opened the change request answers `approve` on its `scenario_set_approval` item
- **THEN** the API responds `403` and stores nothing

#### Scenario: Author accepts a weakened diff set under other_member
- **WHEN** `scenarios.approver` is `other_member` and the membership that opened the change request answers `approve` on its `diff_set_weakened` item
- **THEN** the API responds `403` and stores nothing

#### Scenario: Non-admin answers a one-way door
- **WHEN** `scenarios.approver` is `admin` and a member who is not admin answers `approve` on a `one_way_door` item
- **THEN** the API responds `201`

#### Scenario: Public key answers
- **WHEN** a client with a `pk_` key posts an answer
- **THEN** the API responds `403` and stores nothing

### Requirement: Answers carry to a new head when the item did not change
Refs: D9, D19, G2
When the current policy's `review.carry` is `unchanged_items` and the git facts of the change request's current head, for its current target branch, were not stored as a retarget, each item at the current head SHALL get a copy of its latest earlier answer, the one its packet `earlier_answer` names, as a `carried` answer at the current head when all of these hold: that answer is `approve` or `choose`, and for `choose` its `option` is still offered; its membership still exists; the item's kind is none of `scenario_set_approval`, `diff_set_weakened` and `diff_only_set`, nor `code_review` while the current policy's `code_review.cover_head` is true; the item's content is the same as when that answer was given (an answer without recorded content never carries); no answer to the item was stored at any head after that answer, and none was ever stored at the current head; and the item's paths are unchanged. An `open_item`'s paths are its `location` without a `:<line>` or `:<line>-<line>` suffix, an `unmapped_area` item's are its subject paths, an `undriven_feature` item's are its `data.paths`, and a `sensitive_path` item is checked by its keys instead: a blob key counts as unchanged and a path key goes through the path check. Every other kind has none and carries on its content alone. A path has a `blob` only as the `path` of a `diff.files` entry. A path is unchanged when the answered head's git facts for the same target branch and the current head's both give it a `blob` and the blobs are equal; when both give it a `blob` and they differ, it changed. Otherwise it is unchanged when the answered head is the `sha` of an entry of the current head's `commits`, each later entry's first parent is the `sha` of the entry before it (for the first, the answered head), no later entry, merge commits included, names the path as a `path` or `old_path` in its `changed_files`, and the path is a `path` or `old_path` in the head's `diff.files` or some listed commit's `changed_files`. A path that is neither SHALL count as changed. The other carry routes SHALL run first, and this one SHALL consider only items still unanswered at the head. It SHALL apply in the recompute after a policy write that sets `unchanged_items`, and switching back to `identical_diff` MUST NOT remove a stored carried answer. The check SHALL run in the same recomputes as the other carries, and the copy SHALL be stored and recorded as they store theirs.
