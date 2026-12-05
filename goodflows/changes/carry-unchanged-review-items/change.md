---
format: goodflows-change/1
id: carry-unchanged-review-items
status: approved
size: small
door: one_way
capabilities: [review-policy, change-request-review]
depends_on: [key-path-items-on-file-blobs]
goals:
  - {id: G1, text: "A project can choose that an answer carries automatically to a new head when the item's content and its files did not change, instead of a person re-applying it"}
non_goals:
  - {id: N1, text: "Turning the option on for goodflows_web; that is a separate, review-gated policy write"}
  - {id: N2, text: "Carrying reject or request_change answers, or answers to scenario_set_approval, diff_set_weakened and diff_only_set items"}
  - {id: N3, text: "Changing manual re-apply"}
anti_goals:
  - {id: A1, text: "An answer that counts for an item whose content changed or whose files changed, including files brought in by a merge of the target"}
  - {id: A2, text: "A withdrawn or replaced answer coming back"}
decisions:
  - id: D1
    question: What policy field turns this on?
    answer: "A new optional `review` section with one key, `carry`: `identical_diff` (the default, today's carry including the docs-only route) or `unchanged_items` (also carry unchanged items). Any other value is refused with 422 on `policy.review.carry`. `review.carry` is an active setting."
    by: user
    why: "Accepted recommendation, answered by tbrewer on its own in thread T-01a24061-417f-7453-99cb-b39c10e1449f (\"Q5 yes\")."
    rejected: [a boolean flag]
  - id: D2
    question: Which earlier answer carries?
    answer: "The item's latest earlier answer, the one the packet shows as earlier_answer and re-apply uses, at any head other than the current one. It carries only when no answer to the item was stored at any head after it and no answer to the item was ever stored at the current head. It applies at every head whose Git facts row was not stored as a retarget, rows without a head kind included."
    by: user
    why: "Accepted recommendation: tbrewer said \"take the recommendations for Q2–Q9\" in the coordinating thread (T-c80c00e3-8be8-46a7-be74-5d5ba796ada3). A later answer at any head, or one ever stored at the current head, means a person already decided after it, so a withdrawn or replaced answer never comes back."
    rejected: [only the previous head's answer]
  - id: D3
    question: When are an item's paths unchanged?
    answer: "When every item path has a blob in both the answered head's and the current head's diff.files and the blobs are equal. Without a blob for a path, the answered head must be the sha of an entry of the current head's commits, each later entry's first parent must be the sha of the entry before it (for the first, the answered head), no later entry may name the path as path or old_path in changed_files, and the path must be a path or old_path in the head's diff.files or some listed commit's changed_files; a merge commit counts with all its changed_files, so after a merge of the target only blobs can show a path unchanged. When both heads have a blob for the path and they differ, the path changed and the fallback does not apply. A path has a blob only as the path of a diff.files entry, never as an old_path. When none of this can be shown, the path counts as changed and nothing carries. A sensitive_path item compares by its keys instead (key-path-items-on-file-blobs): a blob key is pinned by the item's id and content, so it counts unchanged, and only path keys go through the path check."
    by: user
    why: "Accepted recommendation (\"take the recommendations for Q2–Q9\", T-c80c00e3). Blobs work across rebases and merges. Found while writing, from the review check: the fallback checks the first-parent chain, as the docs-only route does, so a side branch listed before the answered head cannot hide a change; a path no commit or diff entry names is unknown (changed_since reports null for it) and counts as changed; and comparing sensitive_path items by key lets the renamed-migration case carry."
    rejected: [changed_since only, treat unknown as unchanged]
  - id: D4
    question: Which items have paths, and what about items without?
    answer: "An open_item's paths are its location without a :line suffix, a sensitive_path item's are its matched paths, an unmapped_area item's are its subject paths and an undriven_feature item's are its data paths. Every other kind (question, one_way_door, unproven_claim, size, failed_scenario, not_run, spec_gap) carries on an unchanged content digest alone, a one_way_door included."
    by: user
    why: "Accepted recommendation (\"take the recommendations for Q2–Q9\", T-c80c00e3). The content digest already covers what a reviewer judged for those kinds: a one_way_door whose door reason, reach and decisions are unchanged is the decision the person made. unmapped_area and undriven_feature were moved to path items by agent after the review check: their id and content are only path lists, so an edit to the file would otherwise carry."
    rejected: [hold one_way_door back unless the identical-diff or docs-only route applies]
  - id: D5
    question: How is such a carry recorded?
    answer: "Like every carry: channel carried and carried_from {answer_id, head, answered_at, push_key_id}, where head is the head of the answer it copied. No field names the route."
    by: user
    why: "Accepted recommendation (\"take the recommendations for Q2–Q9\", T-c80c00e3). Keeps the API and dashboard unchanged."
    rejected: [a new field naming the route]
  - id: D6
    question: Do the other carry conditions still apply?
    answer: "Yes: approve or choose, membership still exists, kind not scenario_set_approval, diff_set_weakened or diff_only_set, unchanged content digest (an answer without one never carries), and for choose the option is still offered."
    by: agent
    why: "These are the existing carry and re-apply conditions; the brief keeps rejections, scenario_set_approval and changed one-way doors out, and the option check is re-apply's."
    rejected: []
  - id: D7
    question: When does the option take effect, and how does it combine with the other carry routes?
    answer: "It applies in every recompute, the one after the policy write that turns it on included, so open change requests carry unchanged items at once. Switching back to identical_diff removes no stored carried answer. The identical-diff and docs-only routes run first; this route handles only items still unanswered at the head."
    by: agent
    why: "Review check: carry already runs in policy-write and deploy recomputes, and a stored answer is an answer at its head. Running the previous-head routes first keeps carried_from.head the previous head where they apply."
    rejected: [apply only to heads reported after the policy write]
left_to_builder:
  - "How the routes share code, as long as each route's conditions are checked and the per-item checks are the same."
  - "How the check is made fast enough, with the bar that a recompute loads the git facts of each distinct answered head at most once."
  - "Wording of the new 422 error and of the policy page's description of review.carry, with the bar that the error names policy.review.carry and the allowed values."
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test."
---

## Why

Review answers reset on every new head. Carry covers identical diffs and docs-only commits, but a rebase, a merge of main, or a fix in another file still resets every item, and re-apply (`changed_since`, `content_changed`) already knows which items did not change but waits for a person to click. tbrewer approved CR 8's same two items six times.

## Context

`Review.carry` copies only the previous head's answers, by the identical-diff or docs-only route. The packet's `earlier_answer` already finds each item's latest earlier answer, whether it is re-applicable, `changed_since` (from the commit list) and `content_changed`. `key-path-items-on-file-blobs`, which this change depends on, adds `blob` to git facts file entries. Merge commits list the target's incoming files against their first parent. The released CLI reads policy responses as untyped JSON and prints them as TOML, so a `review` section in `effective` breaks nothing; its `goodflows schema show review-policy/1` lists only today's sections, so agents will not write `review` until a CLI change adds it, and the server ships first.

## Approaches

1. Make re-apply automatic for every project. Changes behavior for projects that want a person to look again.
2. A policy option. Picked: a project opts in, and the default stays as it is.
