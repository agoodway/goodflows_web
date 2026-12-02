---
format: goodflows-change/1
id: add-review-answer-reapply
status: archived
size: project
door: one_way
capabilities: [change-request-review, change-request-dashboard, project-events]
depends_on: [carry-review-answers-on-identical-diff]
goals:
  - {id: G1, text: "A reviewer sees, on every item, the answer given at an earlier head and whether the item's files changed since"}
  - {id: G2, text: "After a push that changed the diff, re-answering the items whose files did not change takes one confirmed action, every other earlier answer takes one action per item, and every answer still comes from a person at the new head"}
  - {id: G3, text: "The audit trail shows that an answer was re-applied, by whom, and from which answer"}
non_goals:
  - {id: N1, text: "Counting an earlier answer without a person's action; automatic carry is only for an identical diff (carry-review-answers-on-identical-diff)"}
  - {id: N2, text: "Re-applying scenario_set_approval or diff_set_weakened answers, which already carry by their digest, or diff_only_set answers, which the durable spec and archived reword-scenario-and-claim-review-items D14 forbid moving to a later head"}
  - {id: N3, text: "Re-applying reject or request_change, which create tasks"}
  - {id: N4, text: "A semantic diff of an item's content; only path-level change is reported"}
  - {id: N5, text: "The CLI commands; they are a companion change in agoodway/goodflows"}
anti_goals:
  - {id: A1, text: "A re-apply that counts without a person confirming it at the new head"}
  - {id: A2, text: "A bulk re-apply that includes an item whose files changed or whose change is unknown"}
decisions:
  - id: D1
    question: Which earlier answer does an item show?
    answer: "The most recently stored current answer to the same item id at any head other than the current one."
    by: agent
    why: "Carried over from the earlier OpenSpec proposal. Latest at any head covers a push that briefly removed an item and a re-report of an older head; previous-head links do not exist for older rows."
    rejected: [walk previous_head links to the nearest answered head]
  - id: D2
    question: When can an earlier answer be re-applied?
    answer: "When the item's kind is none of scenario_set_approval, diff_set_weakened and diff_only_set, the earlier answer is approve or choose, a chosen option is still offered, and no answer to the item has ever been stored at the head (a carried or withdrawn answer counts). Otherwise the first failing check is reported as kind, answer, option_removed or answered_at_head."
    by: user
    why: "Accepted recommendation: manual re-apply stays as in the earlier proposal, and an item whose answer carried is already answered, so it offers no re-apply. Counting a withdrawn answer was added by agent after review, so a member's Unapprove is not undone by a colleague's re-apply, matching carry's rule; the item can still be answered normally."
    rejected: [re-apply over an existing answer at the head, re-apply after a withdrawal]
  - id: D3
    question: How is 'what changed since' computed?
    answer: "From the current head's stored git facts and the item's recorded content. When the earlier head is one of the current head's commits, changed_since holds the number of later commits and whether their changed paths (including old_path) touch the item's paths; otherwise it is null. The list of changed files is not returned. item_paths are an open_item's location without its line suffix or a sensitive_path item's matched paths, null for other kinds; an open_item location that names no path in the git facts gives item_paths_changed null. Separately, content_changed says whether the item's content (as carry-review-answers-on-identical-diff D4 defines it) differs from when the earlier answer was given, null when that answer has no recorded content."
    by: agent
    why: "Path membership is the rule the diff-set revision check already uses, so a rewrite gives null rather than a guess; a merge of the target overstates change (the CLI diffs each commit against its first parent), the safe direction. content_changed was added after review: an open item can move to another file while keeping its id, so paths alone could call it unchanged."
    rejected: [compare stored diff.files of both heads, return the changed file list on every item (up to 10,000 paths per item on every dashboard refresh), treat a location that is not a path as unchanged]
  - id: D4
    question: Which items does the bulk re-apply pick?
    answer: "Only re-applicable items whose item_paths_changed is false and whose content_changed is false. Items with true or null in either are left out and offer only their own re-apply."
    by: user
    why: "Accepted recommendation: a bulk action must never re-apply to code whose change the reviewer cannot see at a glance (A2). The content_changed condition was added by agent after review."
    rejected: [treat unknown change as unchanged]
  - id: D5
    question: What does the API look like?
    answer: "A separate route, POST .../review/reapply, with body {head, item_ids (1 to 200 unique)} and no other key. It is all or nothing, recomputes the verdict once, and returns 201 with the stored answers in item_ids order; a refused id's 422 error names its not_reapplicable_reason, so a retry after a stored re-apply reads as answered_at_head. Each stored answer copies the earlier answer's answer, option and note, is made by the caller's membership with its own channel, and has reapplied_from {answer_id, head, answered_by {user_id, key_id}, answered_at}: the row it copied and its head, and the person and time of the original decision, followed back through carried answers. Other answers have reapplied_from null."
    by: user
    why: "Accepted recommendation, confirmed by tbrewer on its own: Naming the original person and time through carries keeps the audit trail true when the earlier answer was itself carried."
    rejected: []
  - id: D6
    question: How are re-applied answers stored and audited?
    answer: "Each re-applied answer keeps a reference to the answer it copied; answer_recorded events gain reapplied_from_head, null for other answers."
    by: user
    why: "Accepted recommendation, confirmed by tbrewer on its own: Keeping the copied note on the new row lets readers that ignore reapplied_from still see the reason."
    rejected: [store only the earlier head]
  - id: D7
    question: How does the rollout work?
    answer: "The server ships first; the CLI (agoodway/goodflows) calls the reapply route only once a server describes it in /api/v1/openapi."
    by: agent
    why: "A new CLI calling the route on an older server would get 404."
    rejected: []
  - id: D8
    question: What does the reapply 422 name for an item at the head that has no earlier answer?
    answer: "That the item has no earlier answer, alongside the not_reapplicable_reason and not-an-item cases."
    by: user
    why: "Found while building: the requirement's 422 clause named no reason for this case. tbrewer chose the recommended option on CR 25 (open item question 1)."
    rejected: [keep the requirement and change the message]
  - id: D9
    question: May an earlier answer whose member has left the account be re-applied?
    answer: "Yes. Its reapplied_from.answered_by.user_id is null when the member has left, and key_id is null when that key no longer exists."
    by: user
    why: "Found while building: the code allows it, while carry refuses such answers. tbrewer chose the recommended option on CR 25 (open item question 2)."
    rejected: [refuse it, as carry does]
left_to_builder:
  - "Layout and wording of the earlier answer and changed-since lines; on unproven_claim items the earlier-answer line and re-apply action use that kind's Confirm verbs, as 'The unproven-claim item says what the reviewer decides' and archived reword-scenario-and-claim-review-items D13 require."
  - "Names of the dashboard actions and the confirm dialog's layout, as long as the bulk action shows how many items it covers and the dialog lists every item with its earlier answer before anything is stored."
  - "How the copied answer is referenced in storage, as long as reapplied_from can be returned for every re-applied answer after the source answer is replaced or withdrawn."
  - "Indexes and caching for the earlier-answer lookup and changed paths, as long as reading the packet stays one extra query and the changed paths are computed once per distinct earlier head, not per item."
  - "Wording of errors a person reads, with the bar that each names the input or state at fault and what to do next (for example, the head moved: review the items at the new head)."
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test."
---

## Why

Answers bind to one head, so every push resets every review item. `carry-review-answers-on-identical-diff` covers pushes that leave the branch's diff unchanged. When the diff did change, such as a fix commit or a merge of the target with a resolved conflict, tbrewer still re-approves each item by hand, without seeing what he decided before or whether the item's code moved. He asked for one-click re-apply for those cases.

## Context

This replaces the OpenSpec proposal of the same name (`openspec/changes/add-review-answer-reapply`, f7989dd), written before the repo moved to goodflows changes. Its design carries over; it builds on automatic carry, and its decisions are recorded here.

The packet today attaches only the current answer rows at the head. `answer/4` stores one answer under the change request's row lock, supersedes the item's earlier answer at the same head, records `answer_recorded` and recomputes. Git facts rows are immutable per head and hold `commits` (oldest first, ending at `head`) with per-commit `changed_files`.

## Approaches

1. Show earlier answers and changed-since, and let a person re-apply them per item or in bulk for untouched items, through one all-or-nothing route. Picked.
2. Carry answers automatically when the item's own files did not change. Rejected: a change elsewhere can change an item's risk, and a wrong carry is silent.
3. A reapply flag on the per-item answer route. Rejected: N requests and N recomputes, and a moved head can leave half the set applied.
