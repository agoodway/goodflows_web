---
format: goodflows-change/1
id: carry-review-answers-on-identical-diff
status: archived
size: small
door: one_way
capabilities: [change-requests, change-request-review, change-request-dashboard, project-events]
depends_on: []
goals:
  - {id: G1, text: "After a clean rebase on or merge of the target branch, a reviewer does not approve the same items again"}
  - {id: G2, text: "Anyone reading an answer can tell it was carried, from which head and answer, and on whose push"}
non_goals:
  - {id: N1, text: "Carrying answers when the branch's diff changed in any way, even outside the item's files; manual re-apply (add-review-answer-reapply) covers that"}
  - {id: N2, text: "Carrying reject or request_change answers"}
  - {id: N3, text: "The CLI side: computing and sending the fingerprint is a companion change in agoodway/goodflows"}
anti_goals:
  - {id: A1, text: "An approval that counts for code nobody approved: a different diff, or an item whose content changed"}
  - {id: A2, text: "A carried answer that reads as if the person gave it at the new head"}
decisions:
  - id: D1
    question: Where does the diff fingerprint come from?
    answer: "The client computes it as `git diff --binary <target.merge_base> <head> | git patch-id --verbatim`, with diff options pinned so the user's git config (diff algorithm, rename detection, prefixes, external diff and textconv drivers) cannot change it, and reports it as an optional `diff.patch_id` (40 or 64 lowercase hex) in the git-facts/1 document. The server only compares fingerprints."
    by: user
    why: "Accepted recommendation, confirmed by tbrewer on its own: The server already trusts the client's diff.files for the policy, so this adds no new trust. --verbatim, not --stable: --stable ignores whitespace, so an indentation-only change (meaningful in Python or YAML) would keep the fingerprint. patch-id drops hunk line numbers, so lines the target moved above the branch's edits do not change it (checked by hand, with binary and indentation edits changing it). Pinned options keep a laptop and CI from computing different fingerprints for one head."
    rejected: [git patch-id --stable, a SHA-256 of the raw diff text (line numbers in hunk headers change on every clean merge), the server computing it]
  - id: D2
    question: From which earlier head do answers carry?
    answer: "Only from the current head's stored previous_head (the head its first report replaced, kept on re-reports), comparing the two heads' git facts for the change request's current target branch, and never when the current head's report was a retarget. A carried answer is a current answer at its head, so it can carry again on the next identical push."
    by: user
    why: "Accepted recommendation: the head just replaced is the one the reviewer last saw; reaching further back would carry answers across intermediate diffs nobody approved. The target-branch and retarget limits were added by agent after review, so approvals never cross a change of target."
    rejected: [the latest answer at any earlier head with the same fingerprint]
  - id: D3
    question: Which answers carry?
    answer: "Current approve and choose answers. Not reject or request_change, and not answers on scenario_set_approval or diff_set_weakened items, whose decisions already carry by their set digest, nor on diff_only_set items, which the durable spec says MUST NOT be re-applied to a later head. Not an answer whose member has since left the account."
    by: user
    why: "Accepted recommendation: a reject or request_change creates a task, and carrying it would duplicate the task; set approvals already have their own carry. diff_only_set and the departed-member rule were added by agent after review."
    rejected: [carry every answer kind]
  - id: D4
    question: When is an item unchanged?
    answer: "When the item at the new head has the same id and the same content as when the answer was given. Content is the item's message and the parts of its data a reviewer judges; for each kind, data that only records which run, index version, set version or policy produced it, and presigned URLs, are left out. Answers stored before this change have no recorded content and never carry."
    by: user
    why: "Accepted recommendation: an item id covers only its rule and subject, so an open item's location or affected list, a question's text or options, or a sensitive path item's decisions can change while the id stays the same. Leaving provenance out was raised after review and accepted by tbrewer (Q1): otherwise run-based items (failed_scenario, not_run) and unmapped_area could never carry, because a clean merge brings a new run or index version with the same findings."
    rejected: [match by id only, compare the whole data including run ids and versions]
  - id: D5
    question: How is a carried answer stored and shown?
    answer: "As a new answer at the new head with the earlier answer's answer, option, note and membership, channel `carried`, and `carried_from` {answer_id, head, answered_at, push_key_id}: the answer it copied, that answer's head, the time the person gave the original answer (kept through repeated carries), and the key that reported the new head's git facts. Its answer_recorded event has `carried_from_head`; other answers have null for both."
    by: user
    why: "Accepted recommendation, confirmed by tbrewer on its own: Crediting the original person keeps who decided; channel and carried_from keep A2; push_key_id names whose push carried it, since a client could report a false fingerprint. The released goodflows CLI does not decode an answer's channel and reads review JSON loosely, so the new value and field do not break it."
    rejected: [credit the key that pushed, keep channel unchanged and add only carried_from]
  - id: D6
    question: How do old clients and the rollout work?
    answer: "diff.patch_id is optional in git-facts/1, so no format bump. A report without it carries nothing to or from its head. A re-report of a stored head that differs from the stored report only by having or lacking diff.patch_id is an equal report: it stores nothing and the stored value stays. The server ships first; the CLI sends the field once a server accepts it, since today's server refuses unknown keys."
    by: user
    why: "Accepted recommendation, confirmed by tbrewer on its own: Optional keeps every existing client working and fails safe (a full review). The re-report rule was added by agent after review, so a CLI upgraded mid-change does not get 409 on a head an older CLI reported."
    rejected: [git-facts/2, 409 when the fingerprint is added on re-report]
  - id: D7
    question: Does an item carry again after someone answered or withdrew it at the new head?
    answer: "No. Carrying happens at most once per item and head, and only to an item that has never had an answer stored at that head."
    by: agent
    why: "Otherwise withdrawing a carried approval would be undone by the next recompute, and a later answer could be overwritten by a carry."
    rejected: [carry whenever the item has no current answer]
  - id: D8
    question: When is a carried answer stored?
    answer: "In every verdict recompute at the new head once that head has both git facts and claims, for each item that meets the carry rules then, inside that recompute's transaction and before its verdict is computed, so the verdict counts it and a verdict_changed event reflects it."
    by: agent
    why: "Items and their content arrive in steps: a sensitive path item exists from the git facts but gets its claims decisions only with the claims, and run-based items appear with later runs. Waiting for claims means a carry never sees content the claims later change (claims are fixed per head), and costs nothing because the verdict is pending without claims."
    rejected: [carry once at the first recompute where the item exists, carry before the claims arrive]
  - id: D9
    question: Does the durable rule that git facts are reported once per head say that a re-report only adding or dropping diff.patch_id is equal?
    answer: "Yes. The change MODIFIES \"Git facts are reported once per head and target branch\": an equal report is one with the same canonical JSON digest, or one that differs from the stored report only by having or lacking `diff.patch_id`, whose stored value stays; any other different report for a stored pair gets `409`."
    by: user
    why: "Found while building, answered by tbrewer on change request 18: D6 made such a re-report equal, but the durable requirement still said any different report gets 409."
    rejected: [leave the durable requirement as it is]
  - id: D10
    question: What does a carried answer name when the key that reported the new head was since deleted?
    answer: "`carried_from.push_key_id` is null when that key no longer exists, and the `answer_recorded` event's `actor` is built from what remains of the reporting membership and key."
    by: user
    why: "Found while building, answered by tbrewer on change request 18: the git-facts row nulls its key and membership on delete, so this is what the code does, and it is a wire field under a one-way door."
    rejected: [leave the requirement silent]
left_to_builder:
  - "How item content is recorded on an answer (for example a digest) and exactly which data fields each kind leaves out as provenance, as long as any change a reviewer could judge in the item's message or data stops the carry and a new run, index version, set version or policy version alone does not."
  - "The dashboard's wording for a carried answer, as long as it says it was carried, names the person who gave it, the time they gave the original answer, and the short head it came from."
  - "Wording of errors a person reads for an invalid diff.patch_id, with the bar that each error names the key at fault and what a valid value looks like."
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test."
---

## Why

tbrewer approved the review items on change request 8, then approved them again after a fix, then again after merging main into the branch. Answers bind to one head, so every push resets every item. When a push only rebases on or merges the target branch cleanly, the branch's own change is byte for byte what he already reviewed, and asking again is busywork. He asked that answers survive a push when the diff did not change.

## Context

An answer stores its item id, kind, rule, head, answer, option, note, membership, key and channel (`cli` or `dashboard`); only answers at the current head count (`change-request-review`: `Answers bind to the head`, `A new head starts a full review`). Each git-facts row already stores `previous_head` and `head_kind` (`first`, `fast_forward`, `target_merged`, `rebase`, `rewrite`, `retarget`), but `git-facts/1` carries only file paths and line counts, so the server cannot tell whether two heads have the same diff. Scenario set and weakened diff set approvals already carry while their digest is unchanged. `withdraw-review-answers` lets a member end an approval at the head without storing a new one. Removing a member nulls the membership on their answers.

## Approaches

1. Carry an answer when the item's own files did not change. Rejected in the earlier OpenSpec proposal: a change elsewhere in the branch can change an item's risk, and a wrong carry is silent.
2. Carry every answer when the branch's whole diff against the target is identical, by a client-reported fingerprint. Picked: the reviewer approved exactly this change; what the target changed underneath is still checked by CI and merge-result grading at the new head.

Manual re-apply for pushes that change the diff is a separate change because carry is small, covers the common case, and each needs its own CLI work.
