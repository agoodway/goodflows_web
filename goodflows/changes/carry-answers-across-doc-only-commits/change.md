---
format: goodflows-change/1
id: carry-answers-across-doc-only-commits
status: approved
size: small
door: two_way
capabilities: [change-request-review, review-policy]
depends_on: []
goals:
  - {id: G1, text: "Review answers survive an archive commit or any other push that only adds commits touching goodflows change and spec files or the policy's evidence.ignore_paths"}
non_goals:
  - {id: N1, text: "Carrying across a merge of the target branch, a rebase or a code change; the review.carry policy option (a separate change) covers those"}
  - {id: N2, text: "Changing how the CLI computes or sends diff.patch_id, or any git-facts/1 field"}
  - {id: N3, text: "Carrying size items whose counts grew because the docs commits added files to the diff"}
  - {id: N4, text: "Carrying open items or questions whose claims location moved because the docs commits renamed the file it points into"}
anti_goals:
  - {id: A1, text: "An approval that counts for code nobody approved: a later commit that touches any path outside the excluded ones, or an item whose content changed"}
decisions:
  - id: D1
    question: When does an answer carry to a head whose diff.patch_id differs from the previous head's?
    answer: "When the current head's git facts (current target branch, not a retarget) and the stored previous_head's git facts for the same target branch have the same target.merge_base, the commits after the previous head in the current head's commits form a chain from it (each has exactly one parent, the sha of the entry before it, the first's being the previous head), none of them has a changed_files path or old_path matching a policy paths glob whose outcome is not ignore, and each has only changed_files entries whose path, and old_path when present, match goodflows/changes/**, goodflows/specs/** or a glob of the effective evidence.ignore_paths (with the built-in ignore paths) of the policy D4 names."
    by: agent
    why: "From the brief relayed by thread T-35e12aad-6887-4fcb-b426-327dd3fba0aa for tbrewer's request; tbrewer has not confirmed it in his own words. Git facts carry no file contents, so the server cannot recompute a patch-id, but each commit's changed_files are against its first parent, so a linear run of commits that touch only excluded paths leaves every other file of the diff as the previous head had it. Merge commits list the target's incoming files against the first parent, so they never qualify. old_path is checked so a rename out of reviewed code into an excluded directory does not qualify. Checking the parent chain, not only the list order, keeps a side-branch commit listed after the previous head out. A file a paths glob sends to review stops the route because a sensitive_path item's content does not cover file contents, so an edit to an already-matched file would otherwise keep its approval. goodflows/changes/** and goodflows/specs/** are wider than the built-in *.md ignore paths on purpose: the brief names them, and the stored-changes format puts only Markdown there in practice."
    rejected: [have the CLI compute patch_id without the excluded paths, only the built-in *.md ignore paths]
  - id: D2
    question: Does this route need diff.patch_id on either head?
    answer: "No. It reads only merge_base, commits and changed_files, so it carries between heads reported without diff.patch_id (git older than 2.41) too."
    by: agent
    why: "The route does not depend on the fingerprint, and old git is when people most need it. The CLI spec's sentence that nothing carries to or from a head without patch_id must say it holds for the identical-diff route only; reported to the CLI thread."
    rejected: [require diff.patch_id on both heads]
  - id: D3
    question: Which answers carry by this route, and how are they recorded?
    answer: "Exactly those that \"Answers carry to a head with an identical diff\" carries, under the same per-item checks, stored the same way: channel carried and the same carried_from."
    by: agent
    why: "From the brief: the per-item content digest check stays. Reusing the storage keeps the dashboard, the API and events unchanged, so no public field is added; only the OpenAPI descriptions of channel carried and carried_from_head, which today name only an equal diff.patch_id, must name both routes."
    rejected: [a new channel or a carried_from field naming the route]
  - id: D4
    question: Which policy's ignore paths apply?
    answer: "The compiled policy the recompute computes the verdict with, the project's current policy."
    by: agent
    why: "That is the policy the verdict's evidence rules already read in the same recompute. A carried answer, once stored, is an answer at its head, so a later policy write that drops a glob does not take back answers already carried; it only affects carries not yet made. The route runs in the same recomputes as the identical-diff route, policy-write and deploy recomputes included, so the deploy of this change carries answers to open heads whose archive commit already reset them, and a policy write that widens evidence.ignore_paths can carry to a head nobody has answered yet; the carried answer still credits the original person and names the pushing key, as the identical-diff route does."
    rejected: [the policy version of the previous head's verdict]
  - id: D5
    question: Does the docs-only route carry when `previous_head` is not in the current head's commits, or when no commit follows it?
    answer: "No. `previous_head` must be the sha of an entry of the current head's commits, and at least one entry must follow it."
    by: agent
    why: "Found while building: the requirement said only that the commits after previous_head form a chain from it. When previous_head is missing from the list, that set of commits is empty, and a reader could take an empty chain to meet every condition. That reading would carry approvals across rewritten history with the same merge base, which A1 forbids. The code already refuses both cases, so the requirement now says so."
    rejected: [leave the requirement as written]
  - id: D6
    question: Answers now carry across commits that touch only evidence.ignore_paths, which widens what that setting means. Document it, or drop evidence.ignore_paths from the route?
    answer: "Keep the route and document it: the review-policy spec says evidence.ignore_paths and the built-in ignore paths also decide whether review answers carry, and the OpenAPI descriptions of evidence.ignore_paths and builtin_ignore_paths say so."
    by: user
    why: "Accepted recommendation: tbrewer answered review item Q1 on change request 31 (\"approve all CR #31 items with your recommendations\"). A project that lists a path as needing no evidence also accepts that a push touching only that path keeps its approvals, unless a paths glob sends the path to review."
    rejected: [drop evidence.ignore_paths from the route]
left_to_builder:
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test."
  - "How the carry code is split between the two routes, as long as a head that meets either route's conditions carries and the per-item checks are the same for both."
---

## Why

Review answers reset whenever a change request gets a new head. Between 11-22 and 12-04 that happened at least 25 times, and the most common cause, 9 times, was the archive commit: `gf-change-build` archives the change, which moves the change's Markdown into `goodflows/changes/archive/` and merges its deltas into `goodflows/specs/`. The reviewer had already approved the code, and nothing they reviewed changed, but every item needed their approval again.

## Context

`GoodFlows.Review.carry/4` runs in every verdict recompute once the head has claims. It carries only between heads with the same `diff.patch_id`, and an archive commit changes that diff, so it never carries. `git-facts/1` reports each commit's `sha`, `parents` and `changed_files` (against the first parent, with `old_path` for renames), and `ChangeRequests.head_kind` already classifies a new head whose commits include the previous one and whose merge base is unchanged as `fast_forward`. `Grading.counts?` uses the same commit-list idea to let a run on an earlier commit count when later commits only touch ignored paths. The built-in ignore paths (`ReviewPolicies.Document.builtin_ignore_paths/0`) cover only `*.md` under `goodflows/changes/` and `goodflows/specs/`.

## Approaches

1. Have the CLI compute `patch_id` without the excluded paths. Needs a CLI release and a policy-aware client, and old CLIs would still reset.
2. Decide on the server from the commit list it already gets. Picked: no wire change, and it works for any client that reports commits.
