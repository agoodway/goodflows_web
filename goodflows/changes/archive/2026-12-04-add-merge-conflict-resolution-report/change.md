---
format: goodflows-change/1
id: add-merge-conflict-resolution-report
status: archived
size: project
door: one_way
capabilities: [merge-coordination, change-requests, change-request-review, change-request-dashboard, project-events]
depends_on: []
goals:
  - {id: G1, text: "A client that resolves a merge conflict inside its merge commit tells the server, under its lease, which paths the resolution touched, and the verdict asks a person only when those paths need one"}
  - {id: G2, text: "Required workflows pass on the merged commit itself before a merge with a reported resolution reads mergeable"}
  - {id: G3, text: "An approval of a resolution keeps counting when the same resolution is re-made on a newer base at the same head"}
non_goals:
  - {id: N1, text: "A merge queue or ordering of waiting change requests (deferred: add-merge-slot-queue, tbrewer Q7)"}
  - {id: N2, text: "Re-grading only the scenarios whose features the target's new commits touch (deferred: narrow-merge-result-regrade, tbrewer Q8)"}
  - {id: N3, text: "The client side: resolving conflicts, running the check gate on the merged commit, and calling the new route; that is a companion change in agoodway/goodflows"}
  - {id: N4, text: "Detecting a conflict resolution the client did not report; the server trusts the report"}
  - {id: N5, text: "Carrying answers from one head to another; that stays with the answer-carry work (Review.carry/4, uncarried kinds, path_match ids)"}
anti_goals:
  - {id: A1, text: "A resolution that touches a review-gated path merges as mergeable without a person's answer"}
  - {id: A2, text: "A client holds the merge slot while it waits for a person"}
decisions:
  - id: D1
    question: How does the client report a conflict resolution?
    answer: "PUT /api/v1/projects/:project/merge-leases/:lease_id/resolution with body {commit, paths, patch_id}. The server stores it for the lease's head and base, so it outlives the lease."
    by: user
    why: "Accepted recommendation, confirmed by tbrewer on its own: a lease route keeps the report under the lease that made it and works for projects that grade with CI only."
    rejected: ["a resolution key inside the verify-run merge_result, which changes the verify-run/1 format and leaves CI-only projects blind"]
  - id: D2
    question: Which features make a resolved path need review?
    answer: "A feature a resolved path maps to that a verify run counted for the change request at its head drove with result passed."
    by: user
    why: "Accepted recommendation, confirmed by tbrewer on its own: intent scenarios carry no feature link, and a feature a counted run drove is the closest stored fact to 'a feature a graded Must scenario covers'."
    rejected: ["every feature the change request's diff maps to", "only [[paths]] globs"]
  - id: D3
    question: What are the new reason rules and their outcomes?
    answer: "merge_conflict_resolved, with the matching [[paths]] entry's outcome (needs_review or blocked) or needs_review for a driven feature; merge_result_workflow_missing (pending) and merge_result_workflow_failed (blocked) for required workflows on the resolution's commit. merge_conflict_resolved is also the item kind."
    by: user
    why: "Accepted recommendation, confirmed by tbrewer on its own: reusing required_workflow_* with a merge-commit subject would confuse readers of the existing rules."
    rejected: [reuse required_workflow_missing and required_workflow_failed with the merged commit in the subject]
  - id: D4
    question: How does an answer to a resolution item survive a new base at the same head?
    answer: "Through item identity, not a carry step: the subject is [<glob or feature:<id>>, <key>, <paths>], where <key> is the patch_id, or commit:<commit> when patch_id is null. The base is left out, so the same resolution at a new base has the same item id when it has a patch_id, and the answer stored at the head applies."
    by: user
    why: "Accepted recommendation, confirmed by tbrewer on its own and agreed with the answer-carry coordinator: answers already bind to item id and head, so no second carry path is needed in review code. Changed by tbrewer on CR #34 (answer to Q3): keying a null patch_id on base:<base> let a different merge commit at the same head and base reuse an approval nobody gave it (A1), so a null patch_id keys on the merge commit, and an approval covers that commit only."
    rejected: ["answers valid only for the same head and base", "a carry step in Review.carry/4", "base:<base> as the key when patch_id is null"]
  - id: D5
    question: When does the required-workflow gate on the merged commit apply?
    answer: "Only while a reported resolution applies, not on every merge where the base moved."
    by: user
    why: "Accepted recommendation, confirmed by tbrewer on its own: the brief asks for it when a resolution was reported; a clean merge is already covered by the merge-result check."
    rejected: [gate every leased merge whose base moved]
  - id: D6
    question: How does the server keep a lease from being held across a wait on a person?
    answer: "A heartbeat on a lease whose change request's verdict is needs_review releases the lease with release_reason needs_review and responds 409 needs_review. pending and blocked keep the lease. The default lease TTL stays 10 minutes."
    by: user
    why: "Accepted recommendation, confirmed by tbrewer on its own: a shorter TTL does not help, because a client that keeps heartbeating holds the slot however short the TTL is."
    rejected: ["a shorter default merge.lease_ttl", "keep heartbeats working whatever the verdict"]
  - id: D7
    question: What does the server record about a resolution beyond the verdict?
    answer: "A merge_resolution_reported project event, and conflict_resolved plus resolution on the merge record."
    by: user
    why: "Accepted recommendation, confirmed by tbrewer on its own: agents can watch for the report, and calibration can count merges that needed a resolution."
    rejected: []
  - id: D8
    question: When does a stored resolution stop applying?
    answer: "A change request has at most one stored resolution; a new report replaces it. It applies while the change request is draft or open at the resolution's head and no lease was acquired after the report. A new head, a retarget, a close or any later acquire stops it applying."
    by: agent
    why: "Keeps the resolution through the release a person-wait needs (D6), so its items can be answered, and drops it before the next merge attempt, which reports its own. A retarget makes the base meaningless. One row per change request is enough because a newer resolution always supersedes an older one."
    rejected: ["keep every resolution per head and base", "drop the resolution when its lease ends", "keep it through an acquire at the same base"]
  - id: D9
    question: Which merge-result verify runs count once a resolution applies?
    answer: "Only runs whose merge_result.commit is the resolution's commit, besides the existing base rule."
    by: agent
    why: "Without it, a run on an earlier merge commit at the same base, before the client re-resolved, would grade code that is not the one being merged."
    rejected: [keep matching on merge_result.base alone]
  - id: D10
    question: What recomputes the verdict when CI finishes on the merged commit?
    answer: "Storing a workflow run whose source.commit is the commit of a resolution that applies recomputes that change request."
    by: agent
    why: "Stored runs recompute only change requests whose head is the run's commit today, and the merged commit is never a head, so the gate would never clear."
    rejected: []
  - id: D11
    question: What do merges recorded before this change show?
    answer: "merge.conflict_resolved and merge.resolution are null."
    by: agent
    why: "Matches how head_count and fix_iterations read for older merges: the server does not know whether those merges had a resolution."
    rejected: [false for older merges]
  - id: D12
    question: How does the rollout work for older clients and servers?
    answer: "The server ships first. An older CLI never reports a resolution, so its verdicts are unchanged. The CLI calls the route only once /api/v1/openapi describes it; on an older server it must ask a person before merging a resolution."
    by: agent
    why: "A newer CLI calling the route on an older server would get 404 and the server would be blind to the resolution. D6 applies to every lease, so an older CLI whose verdict turns needs_review while leased gets a heartbeat 409 with error needs_review it has not seen; it must treat any heartbeat 409 as a lost lease and abort the merge, which the companion change confirms for the released CLI."
    rejected: []
  - id: D13
    question: What does the route refuse?
    answer: "A lease that is not active and unexpired (409 lease_not_active), and a lease whose head is no longer the change request's head (409 stale_head with the current head)."
    by: agent
    why: "Uses the lease route's existing error and the acquire route's stale_head shape, so clients handle both already."
    rejected: []
  - id: D14
    question: What limits apply to the report body?
    answer: "paths holds 1 to 10,000 unique repo-relative paths of 1 to 4,096 bytes without control characters, the same limits as git-facts paths; commit and patch_id are 40 or 64 lowercase hex characters, patch_id may be null. Unknown keys return 422."
    by: agent
    why: "Reuses the git-facts path rules, so any path the client could report there it can report here."
    rejected: []
  - id: D15
    question: How does a change request acquire a lease again while its resolution keeps the verdict from being mergeable?
    answer: "Acquire checks the verdict recomputed without the applying resolution and without a lease, and a successful acquire ends the resolution. The client reports again under the new lease; an approval of the same resolution keeps counting through item identity (D4)."
    by: agent
    why: "Acquire refuses a verdict that is not mergeable, so a resolution that leaves it pending, blocked or answered request_change would otherwise lock the change request out until a new push, which is the redo G1 removes. Between the acquire and the new report the verdict does not show the resolution; the client reports before it merges (N4)."
    rejected: ["a route to discard a resolution", "require a new head", "drop the resolution only on an acquire at another base"]
  - id: D17
    question: What does the merge record hold when the merged commit is not the resolution's commit?
    answer: "conflict_resolved is true and resolution is recorded whenever a resolution applied at merge; readers compare resolution.commit with merged_commit."
    by: agent
    why: "No extra field is needed: both commits are on the record, so calibration can tell a mismatch apart."
    rejected: ["record false on a mismatch", "add a mismatch flag"]
  - id: D16
    question: What does patch_id identify?
    answer: "The git patch-id --stable of the diff from the automatic merge result to the merged commit, limited to the resolved paths, or null when the client cannot compute it. The server treats it as opaque."
    by: agent
    why: "D4's guarantee that a different resolution of the same paths cannot reuse an answer holds only if client and server agree that patch_id identifies the resolution itself, not the whole merge diff."
    rejected: ["patch-id of the whole merge commit against its first parent"]
  - id: D18
    question: What does the resolution route do with a body larger than the Git facts body limit?
    answer: "It returns 413, as the Git facts route does. The largest body the field limits allow (10,000 paths of 4,096 bytes, about 41 MB) is larger than that limit."
    by: user
    why: "tbrewer on CR #34 (answer to Q1): no merge resolves anywhere near that many long paths, and reusing the Git facts limit keeps one body limit for path lists."
    rejected: ["raise the route's body limit to fit the largest legal body"]
  - id: D19
    question: What does a pk_ key see of a merge record's resolution?
    answer: "merge.resolution with paths null; commit, base and patch_id stay."
    by: user
    why: "tbrewer on CR #34 (answer to Q2): paths are redacted from pk_ keys everywhere else (diff files, changed files, reason subjects), so the resolution's paths are too."
    rejected: ["keep the paths visible to pk_ keys"]
  - id: D20
    question: Where does the 422 go for an unknown key that is not a plain name?
    answer: "On body when the key is not 1 to 64 letters, digits or underscores; on the key itself otherwise. No submitted value is echoed."
    by: user
    why: "tbrewer on CR #34 (answer to Q4): an arbitrary key could carry a submitted value or an unbounded string into the error map."
    rejected: ["leave the requirement as written"]
  - id: D21
    question: What do this change's MODIFIED project-events requirements keep from add-change-approved-intent-sets, which landed on main while this change was built?
    answer: "Its text: the change channel on scenario_set_approved and the 'Scenario set approved with the change' scenario, next to this change's additions."
    by: agent
    why: "Found while building: after rebasing onto 043a9c5, the MODIFIED copies of 'Events have a fixed shape' and 'Each event type carries its change' still held the older durable text, so archiving would have reverted that change's requirements. This keeps both changes' text and changes no behavior of this change."
    rejected: []
left_to_builder:
  - "Allowing release_reason needs_review wherever lease release reasons are constrained in storage."
  - "Storage of the resolution and how it links to the lease and change request, as long as 'applies' can be read in the verdict's recompute without a query per path."
  - "How resolved paths are matched against [[paths]] globs and feature globs, as long as the result is the same as path_match and the feature-index mapping give for the same paths."
  - "The dashboard's text for the new rules and item kind, as long as each names the resolved paths or the workflow and says what to do next."
  - "Wording of errors a person reads, with the bar that each names the input or state at fault and what to do next (for example, the verdict needs review: release, get the items answered, then acquire again)."
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test."
---

## Why

`gf-change-merge` used to abort on any merge conflict. Someone then merged main into the branch, which made a new head and redid CI, verify, claims and every approval: 9 times in the bottleneck report, 4 of them for CR #8 alone because other change requests kept merging first. A companion change in agoodway/goodflows makes the client resolve the conflict inside its temporary merge commit, run the check gate on that commit, and ask a person only when the resolution touches a review-gated path. The server cannot see any of that today, so a resolution in a migration would read `mergeable`, and nothing checks CI on the commit that actually lands.

## Context

The merge-result check (`merge_result_input` in `app/lib/good_flows/change_requests.ex`, `merge_result_reasons` in `change_requests/rules.ex`) applies while a lease is held, `merge.regrade_merge_result` is on, and the lease's base differs from the head's Git facts merge base. It needs a final, clean verify run whose `merge_result.base` is the lease base. Required workflows are checked only on the head. Answers bind to an item id (`<rule>:<sha256 of subject>`) together with the head. A held lease survives any verdict change, and heartbeats have no cap.

No goodflows change is in flight on origin/main. The answer-carry work (bottleneck a1) is planned in another thread and will touch `GoodFlows.Review`, review items and the review packet. Neither change waits for the other; whichever lands second rebases.

For N1 and N2: now that conflicts resolve inside the merge commit, losing the race costs one merge-result run, not a full redo; per-scenario narrowing would need a feature link in qa-scenarios/2.

## Approaches

1. A lease route that reports the resolution, with verdict rules that read it. Picked: it works whether a project grades with verify runs or CI only, and the report sits under the lease that produced it.
2. A `resolution` key on the verify-run `merge_result`. Rejected: it changes the verify-run/1 format and a CI-only project never uploads a verify run.
3. The server diffs the merged commit itself. Rejected: the server has no repository access and serves no diff content.
