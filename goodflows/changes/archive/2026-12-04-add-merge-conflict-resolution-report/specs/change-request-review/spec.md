## MODIFIED Requirements

### Requirement: Each kind comes from fixed rules
Refs: D3
Each item kind SHALL come only from fixed reasons. `scenario_set_approval`, `diff_only_set`, `diff_set_weakened`, `spec_gap`, `one_way_door`, `unmapped_area`, `undriven_feature` and `merge_conflict_resolved` come from the rule of the same name; `failed_scenario` from `should_failed`; `not_run` from `should_not_run`; `unproven_claim` from `proof_below_minimum`; `question` and `open_item` from `open_items`; `sensitive_path` from `path_match`; `size` from `max_changed_files` or `max_changed_lines`.

#### Scenario: Spec gap item
- **WHEN** `scenarios.spec_gaps` is `needs_review` and the graded intent set has a `no_check` row
- **THEN** the packet has a `spec_gap` item with rule `spec_gap`

#### Scenario: Weakened diff set item
- **WHEN** the verdict has `diff_set_weakened` reasons for `S3` and `S5`
- **THEN** the packet has two `diff_set_weakened` items, with subjects `["diff", "S3"]` and `["diff", "S5"]`

### Requirement: Item data per kind
Refs: D3, D4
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

#### Scenario: Merge conflict resolution item data
- **WHEN** the item kind is `merge_conflict_resolved`
- **THEN** `data` has the policy `glob`, or the feature's `id` and `title`, the matched resolved `paths`, and the resolution's `commit`, `base` and `patch_id`
