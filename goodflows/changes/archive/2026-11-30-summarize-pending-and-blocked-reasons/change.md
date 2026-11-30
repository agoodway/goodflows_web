---
format: goodflows-change/1
id: summarize-pending-and-blocked-reasons
status: archived
size: small
door: two_way
capabilities: [change-request-dashboard]
depends_on: [summarize-verdict-reasons]
goals:
  - {id: G1, text: "The Verdict reasons panel is a short summary for every outcome, not only needs review: a reader sees in one line per outcome what stands between the change request and merging"}
  - {id: G2, text: "A person who is not a goodflows developer understands each reason without knowing internal terms such as verify run, intent set, Must, head, Git facts, claims, merge result or a rule name"}
  - {id: G3, text: "A reader who wants the detail of a blocked or pending reason, or wants to act on it, finds it one click away"}
non_goals:
  - {id: N1, text: "Changing the verdict reasons the server computes, their stored message, or what the API and the CLI print"}
  - {id: N2, text: "Rewording the needs-review counts, the review items, or the labels of the QA scenarios and Workflow runs panels"}
anti_goals:
  - {id: A1, text: "A blocked or pending reason that the page no longer shows, even collapsed"}
  - {id: A2, text: "A summary phrase or sentence that says something the reason does not, such as a failed scenario read as skipped"}
decisions:
  - id: D1
    question: What does the Verdict reasons panel show for blocked and pending reasons on an active change request?
    answer: "One line per outcome, blocked before pending, above the needs-review line. Each line holds short plain phrases, one per kind of reason; several reasons of one kind may share a phrase with a count, such as 3 required scenarios failed. Each phrase links to where a person acts on it when the page has such a place: the workflow's row in Workflow runs, the scenario or scenario set in QA scenarios, the set approval's review item, or the parent change request."
    by: user
    why: "tbrewer asked for the verdict reasons to be a summary; the earlier redesign summarized only needs review."
    rejected: [list each blocked and pending reason in full with its rule, as summarize-verdict-reasons did]
  - id: D2
    question: Where does the detail of each blocked and pending reason go?
    answer: "A list below the summary lines, closed until the reader opens it, with one plain sentence per blocked or pending reason naming what it is about (the commit, the workflow, the scenario and its name, the parent) and a link to where to act when there is one. The rule name is not shown."
    by: user
    why: "Accepted recommendation: keeps the panel short while every reason stays on the page (A1)."
    rejected: [link to other panels only, show the list open by default]
  - id: D3
    question: What does a merged change request show under Verdict at merge?
    answer: "The same summary lines, including a needs-review line with counts from the stored reasons that are plain text, not links, and a list closed by default with one sentence for every reason at merge. Sentences use the past tense and name the merged commit."
    by: user
    why: "Accepted recommendation: a merged change request has no review items for the counts to link to."
    rejected: [keep listing every reason at merge grouped by rule]
  - id: D4
    question: Where does the plain wording come from?
    answer: "The page writes each phrase and sentence from the reason's rule and subject, with the scenario names, the head and the target branch it already has. The stored reason message, the API and the CLI do not change, so change requests merged before this change read the same way."
    by: user
    why: "Accepted recommendation: rewording the stored messages would change the API and the CLI and would not reach older merges."
    rejected: [reword the messages in the verdict rules]
  - id: D5
    question: Which words does the panel use?
    answer: "Plain words with no internal terms, following gs-unslop: the planned QA scenarios (intent set), the QA scenarios written with the change (diff set), required scenario (Must), was skipped (not run), the latest commit (head), merging into the target branch (merge result), the commit details (Git facts), the change description (claims), the feature list (feature index). No rule names or digests."
    by: user
    why: "tbrewer asked to rewrite each phrase with gs-unslop and remove internal terms and jargon; he approved the reworded table."
    rejected: [keep the stored reason messages]
  - id: D6
    question: Does this change reword the needs-review counts?
    answer: "No. The needs-review line keeps its count wording, such as 8 changed files without a feature, and its cleared count."
    by: user
    why: "tbrewer: keep the needs-review counts as they are."
    rejected: [reword the counts, such as 8 files outside any feature]
  - id: D7
    question: Where does a needs_review reason that no review item holds appear on an active change request?
    answer: "As a phrase on the needs-review line, not linked, and as a sentence in the closed list, which then counts it."
    by: agent
    why: "summarize-verdict-reasons listed these in full; keeping them on the needs-review line and in the list keeps them visible (A1) without a second list."
    rejected: [drop them from the panel]
  - id: D8
    question: What does the page show for a rule it has no wording for, such as one a newer server adds?
    answer: "Its stored message, as both phrase and sentence."
    by: agent
    why: "The stored message is always accurate (A2), and a new rule must not disappear (A1)."
    rejected: [hide the reason]
  - id: D9
    question: Does the closed list stay open when the page refreshes itself after a project event?
    answer: "Yes, a list the reader opened stays open across live refreshes."
    by: agent
    why: "The page refreshes on every project event, and a list that closes under the reader while they read it is a bug."
    rejected: []
  - id: D10
    question: "How does this change keep the rule, added on main while it was built, that a mergeable merge folds its cleared needs-review reasons into one 'Review cleared before merge' line naming each rule?"
    answer: "It keeps the folded line, with a Cleared badge and the review count, but names the cleared reasons as plain item counts by kind (such as 1 one-way door) instead of rule names, and leaves them out of the closed list."
    by: agent
    why: "Found while building: main's fix 5bdceae landed after this change was approved. Keeping the fold respects that fix; naming rules would break G2 and D5, which tbrewer set."
    rejected: [name each rule as main did, drop the folded line]
left_to_builder:
  - "Exact wording of each phrase and sentence, as long as it follows D5, uses no internal term, and says no more than the reason (A2). The table tbrewer approved in the thread is the starting point."
  - "When reasons of one kind share a phrase with a count and when each gets its own phrase, as long as a reader can tell how many there are."
  - "The title of the closed list, such as Why it cannot merge yet (N) or Every reason at merge (N), as long as it shows how many sentences it holds."
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test."
---

## Why

On change request 2 the Verdict reasons panel showed two pending reasons in full, each with a workflow or set label and a `Rule required_workflow_missing` tag, above a one-line needs-review summary. tbrewer expected the whole panel to be a summary after summarize-verdict-reasons, and asked for plain, human wording without goodflows internals: "Required workflow ci has no clean, finished run on the head" and "No counted verify run grades the intent scenario set at the head" mean little to someone who did not build goodflows.

## Context

`GoodFlowsWeb.ChangeRequestLive.Show` lists every blocked and pending reason (and every needs-review reason no item holds) grouped by rule and outcome, with the stored message, its subject lines and the rule name, and summarizes the rest as item counts by kind linking to Review items. A merged change request lists every reason at merge the same way. The messages come from `GoodFlows.ChangeRequests.Rules` and are part of the API's reason objects and the CLI's output.

It depends on summarize-verdict-reasons, archived, whose two verdict panel requirements it modifies. The active change reword-scenario-and-claim-review-items edits the same capability and page, but only adds review item requirements, so the two land in either order.

## Approaches

1. Summary lines per outcome with a closed list of plain sentences, worded by the page from rule and subject. Picked: shortens the panel, keeps every reason one click away, and leaves the API and CLI as they are.
2. Reword the stored messages in the rules and keep the rows. Rejected: changes what the API and CLI return, does not reach older merges, and keeps the long panel.
3. Summary lines only, linking to other panels for the detail. Rejected: reasons such as missing commit details or a dependency have no panel to link to.
