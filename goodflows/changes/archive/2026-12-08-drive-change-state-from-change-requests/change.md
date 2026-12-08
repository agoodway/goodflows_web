---
format: goodflows-change/1
id: drive-change-state-from-change-requests
status: archived
size: project
door: one_way
capabilities: [stored-changes, change-requests, project-events]
depends_on: [add-change-states]
goals:
  - {id: G1, text: "A change moves into In progress, In review and Done by itself as the work on its change requests moves, with no one moving it by hand"}
  - {id: G2, text: "The board shows a person which changes wait on them and which wait on an agent"}
  - {id: G3, text: "The edit lock and the archive gate always see the state the change requests imply"}
non_goals:
  - {id: N1, text: "Board and editing UI; add-change-board-and-editing adds them"}
  - {id: N2, text: "The goodflows CLI and the gf-* skills, which live in agoodway/goodflows; sync-changes-with-server and run-gf-skills-on-server-changes change them"}
  - {id: N3, text: "Backfilling states for change requests opened before this change"}
anti_goals:
  - {id: A1, text: "A push accepted after the change's work has started"}
  - {id: A2, text: "A change whose stored state differs from the one its change requests imply once their transaction commits"}
  - {id: A3, text: "A change request opened for a change no one approved"}
decisions:
  - id: D1
    question: How does the server tell an agent's verdict reason from a person's?
    answer: "A table on the server classes every verdict rule as agent or person, starting from the gf-change-build skill's lists. Every rule the verdict can produce is in the table, and an automated test fails when one is missing, so there is no runtime fallback for an unknown rule"
    by: user
    why: "Accepted recommendation (Q1): the server has no such split today, and the skill's list would drift from the server's rules"
    rejected: ["treat an unknown rule as a person's at runtime"]
  - id: D2
    question: Which state does one open change request imply?
    answer: "A pending verdict, or a verdict with any agent reason, means In progress. A verdict with only person reasons, or a mergeable verdict, means In review. Mixed agent and person reasons mean In progress"
    by: user
    why: "Accepted recommendation (Q2): while an agent still has work, the change is not waiting on a person"
    rejected: []
  - id: D3
    question: Which state wins when several change requests link one change?
    answer: "In order: any merged means Done; otherwise any open or draft change request that needs an agent means In progress; otherwise any open one means In review; when all are closed the change goes back to Ready for agent"
    by: user
    why: "Accepted recommendation (Q3)"
    rejected: []
  - id: D4
    question: Does a draft change request count?
    answer: "A draft change request counts as In progress whatever its verdict"
    by: user
    why: "Accepted recommendation (Q4): a draft is still being built"
    rejected: []
  - id: D5
    question: How does a build claim a change before it opens a change request?
    answer: "A start move: POST /changes/:change_id/state with {to: \"in_progress\"}, allowed only from Ready for agent, for any sk_ key of the account, recorded with cause person. gf-change-build makes it before it opens a change request"
    by: user
    why: "Accepted recommendation (Q5)"
    rejected: []
  - id: D6
    question: What happens to a change request opened for a change that is not approved or not stored?
    answer: "Creating a change request whose change_id names a stored change in Backlog, Ready for human or Abandoned is 409 change_not_approved. A change_id the project has no stored change for is 404 change_not_found. Both create nothing"
    by: user
    why: "Accepted recommendation (Q6, answered by number): the server is now the authority, so a change request starts only from an approved change"
    rejected: ["allow it and move the change to In progress", "allow it and leave the change alone"]
  - id: D7
    question: What does reopening a closed change request do?
    answer: "It works the change's state out again, so the change moves back to In progress or In review"
    by: user
    why: "Accepted recommendation (Q7)"
    rejected: []
  - id: D8
    question: Which states are final, and when may a change be abandoned?
    answer: "Nothing moves a change out of Done. A change may be abandoned only while none of its change requests is open or draft"
    by: user
    why: "Accepted recommendation (Q8)"
    rejected: []
  - id: D9
    question: May a person move a change into the derived states?
    answer: "No. A manual move into In review or Done, or between In progress and In review, is 409 state_derived. The only manual moves there are start (D5) and abandon (D8)"
    by: user
    why: "Accepted recommendation (Q9, answered by number): the change requests are the truth for these states"
    rejected: []
  - id: D10
    question: What does a move made by a change request store?
    answer: "cause change_request, change_request_number, the verdict state that caused it, and a null actor. It is listed with the other moves, and change_state_changed carries the same fields, so there is no new event type"
    by: user
    why: "Accepted recommendation (Q10, answered by number)"
    rejected: ["a new event type for automatic moves"]
  - id: D11
    question: What happens when the derived state equals the current one?
    answer: "No move is recorded and no event is written"
    by: user
    why: "Accepted recommendation (Q11)"
    rejected: []
  - id: D12
    question: What happens to change requests that exist before this change?
    answer: "Nothing is backfilled. A change takes its derived state at the next event on one of its change requests"
    by: user
    why: "Accepted recommendation (Q12): the project is greenfield"
    rejected: []
  - id: D13
    question: Where is the state worked out?
    answer: "In one place that runs at the end of every verdict recompute, every change request state change (draft, open, close, reopen), every merge report and every change request creation. Nothing else moves a change into In progress, In review or Done, apart from start"
    by: user
    why: "Accepted recommendation (Q13): verdicts are recomputed from about ten places, and one hook keeps them all in step"
    rejected: []
  - id: D14
    question: In what order are locks taken?
    answer: "The change id lock, then the change request rows, then the change row, before any event is recorded. Recompute paths that lock change requests without the change id lock lock the change row right after the change request rows too. Start, abandon and pushes take the change id lock before the change row"
    by: user
    why: "Accepted recommendation (Q14, Q19): a fixed order rules out deadlocks, and an abandon cannot race a change request being opened. Q19 moved the change row ahead of events, because events take a project feed lock that start, abandon and pushes take after the change row"
    rejected: ["lock the change row last, after events are recorded"]
  - id: D15
    question: Does a merge without a mergeable verdict move the change to Done?
    answer: "Yes. The merge really happened; the change request keeps its merged_without_mergeable_verdict flag"
    by: user
    why: "Accepted recommendation (Q15)"
    rejected: []
  - id: D16
    question: What about change requests for a Done change?
    answer: "Creating one is 409 change_done. Reopening a closed change request whose change is Done is allowed, and the change stays Done"
    by: user
    why: "Accepted recommendation (Q16, answered by number): Done is final"
    rejected: []
  - id: D17
    question: Does the approval survive every change request closing?
    answer: "Yes. When the change goes back to Ready for agent, approved_version stays, so an agent can build again without a new approval unless someone edits the change"
    by: user
    why: "Accepted recommendation (Q17)"
    rejected: []
  - id: D18
    question: How are the Must scenarios driven?
    answer: "Through the real API and CLI on the verify skill's isolated server: create, approve and start a change, open change requests, reach each verdict state with Git facts and claims, merge, close and reopen, checking the moves list and the event payloads, with one scenario of two change requests on one change"
    by: user
    why: "Accepted recommendation (Q18)"
    rejected: []
  - id: D19
    question: How are the rules the gf-change-build lists leave out classed?
    answer: "Agent: scenario_set_missing, merge_result_workflow_missing and merge_result_workflow_failed, besides the skill's agent rules (git_facts_missing, claims_missing, scenario_results_missing, should_not_run, required_workflow_missing, feature_index_missing, unmapped_area, must_failed, should_failed, required_workflow_failed). Person: proof_below_minimum, open_items, path_match, max_changed_files, max_changed_lines, spec_gap, diff_only_set and merge_conflict_resolved, besides the skill's person rules (scenario_set_approval, diff_set_weakened, diff_set_revision, one_way_door, undriven_feature, parent_not_merged, parent_closed, dependency_not_merged, merge_result_ungraded, merge_result_failed)"
    by: agent
    why: "A missing input or a failed workflow is something an agent supplies or fixes. should_failed, should_not_run and unmapped_area are needs_review review items a person can clear, so they stay an agent's work only until a person approves them (D28); every other needs_review rule is a person's review item, as cr review lists it"
    rejected: []
  - id: D20
    question: Does a verdict blocked only by a reviewer's request_change or reject answer need an agent?
    answer: "Yes. A current request_change or reject answer at the head counts as agent work, so the change is In progress"
    by: agent
    why: "The reviewer has asked for a fix, which gf-change-land hands back to the build; leaving the change In review would hide that work from the agent column"
    rejected: ["count it as In review because its reasons are all a person's"]
  - id: D21
    question: What does a change request with no verdict imply?
    answer: "A draft or open change request with no stored verdict counts as pending"
    by: agent
    why: "A missing verdict is a missing input"
    rejected: []
  - id: D22
    question: Can a closed change request be reopened when its change is no longer approved?
    answer: "No. Reopening while the linked change is in Backlog, Ready for human or Abandoned is 409 change_not_approved and changes nothing"
    by: agent
    why: "D6 refuses opening a change request for an unapproved change; reopening one would get around that"
    rejected: []
  - id: D23
    question: How is an abandon refused while a change request is active, and from which states?
    answer: "Abandon is allowed from Backlog, Ready for human, Ready for agent, In progress and In review; a change In review always has an open change request, so it gets change_request_active. While a linked change request is open or draft it is 409 change_request_active listing those change requests as number and state"
    by: agent
    why: "D8 allows abandon whenever no change request is active, which includes a started change with none; a code of its own tells the caller which change requests to close"
    rejected: ["409 transition_not_allowed", "transition_not_allowed from In review"]
  - id: D24
    question: Which change request and verdict state does an automatic move record?
    answer: "The change request whose create, state change, merge report or upload ran the hook, and that change request's verdict state after it (for a merge, the verdict at merge), or null when it has none. When a recompute of several change requests (a policy write, a parent's or dependency's merge, a lease) moves the change, the lowest-numbered of them that links the change. The move's version is null"
    by: agent
    why: "The event that caused the move is what a reader of the history needs, even when another change request decides the state"
    rejected: ["the change request that decides the state"]
  - id: D25
    question: In what order are a change request create's new checks made, and does a refused create use a number?
    answer: "After today's 422 checks on the body: 404 change_not_found, then 409 change_done or change_not_approved. A refused create uses no number"
    by: agent
    why: "Checks that need no stored state come first, as D28 of add-change-states orders a push; numbers are never reused, so a refusal must not take one"
    rejected: []
  - id: D26
    question: What happens to a started change with no change request?
    answer: "It stays In progress. The derivation runs only for a change with at least one linked change request. The way out is abandon and restore to Backlog"
    by: agent
    why: "D9 leaves start and abandon as the only manual moves in the derived states"
    rejected: ["move it back to Ready for agent after a timeout"]
  - id: D28
    question: Does an agent rule a person has cleared still need an agent?
    answer: "No. An agent rule counts only while its review item, when it has one, has no current approve or choose answer at the head. A mergeable verdict never needs an agent"
    by: agent
    why: "D2 says a mergeable verdict means In review, and a mergeable verdict keeps every reason it cleared; a should failure a person accepted leaves no agent work"
    rejected: ["an agent rule needs an agent cleared or not"]
  - id: D29
    question: Which code answers a move out of Done, and a repeated start?
    answer: "Every move out of Done, Done to Done included, is 409 transition_not_allowed, decided before state_derived. A start on a change already In progress answers 200 and records nothing"
    by: agent
    why: "D8 makes Done final, so a move out of it is not allowed rather than derived; D24 of add-change-states makes a retried move harmless"
    rejected: ["state_derived for moves out of Done"]
  - id: D30
    question: Does abandoning a started change withdraw its approval?
    answer: "Yes. A move from Ready for agent, In progress or In review to Backlog, Ready for human or Abandoned clears approved_version, so a restored change comes back unapproved"
    by: agent
    why: "add-change-states clears the approval on a move out of Ready for agent; a restored change that came back already approved would skip the person's look again"
    rejected: ["keep approved_version through an abandon"]
  - id: D32
    question: Which changes does the derivation move, and what happens to a change request linking a change that is not stored?
    answer: "The derivation moves only a change in Ready for agent, In progress or In review. A change in Backlog, Ready for human, Done or Abandoned keeps its state, which covers change requests opened before this change for unapproved changes. Reopening a change request whose change_id names no stored change succeeds and moves nothing"
    by: agent
    why: "Change requests opened before D6 can link unapproved or unstored changes, and a policy write's recompute would otherwise move an unapproved change into In progress, against A3"
    rejected: ["derive for every state other than Done and Abandoned"]
  - id: D33
    question: In what order are several change rows locked in one transaction?
    answer: "A transaction that sets the state of several changes locks their rows all together, in change id order, right after the change request rows and before any event is recorded"
    by: agent
    why: "Child, dependent and whole-project recomputes and a lease acquire can touch several changes in one transaction, and D14 orders only one"
    rejected: []
  - id: D27
    question: Which change requests count for a change?
    answer: "Only those whose change_id equals the change's id. A change request that lists the change in dependencies does not move it"
    by: agent
    why: "dependencies say what a change request waits for, not what it builds"
    rejected: []
  - id: D34
    question: What about a change request opened before this change that is still active when its change is approved or started?
    answer: "Neither the approving move nor start works the state out. The change takes its derived state at the next event on that change request"
    by: agent
    why: "D6 now refuses such change requests, so only ones opened before this change can be active then; N3 leaves those without a backfill"
    rejected: ["derive the state on the approving move and on start"]
  - id: D35
    question: How stale may the state be when a verdict is recomputed later by a job?
    answer: "A job recompute (dependents after a merge, a policy write over the inline limit) sets the state in the job's own transaction, so the state matches once the job commits. The job keeps its existing retries; no new time bar"
    by: agent
    why: "Those verdicts are already stale until the job runs, and the state follows the verdict"
    rejected: []
  - id: D36
    question: When does an archived version freeze the change?
    answer: "Only once the change is Done. Before Done, a later archive push in In progress or In review stores a new archived version, and the latest one counts; a change whose change requests all close goes back to Ready for agent and takes ordinary pushes again, as D6 of add-change-states says"
    by: user
    why: "Accepted recommendation (Q20, answered by number): freezing at the first archive push left a change that all its change requests closed on unable to push or archive again"
    rejected: ["refuse closing the last change request once the change has an archived version"]
  - id: D37
    question: Can a build archive after its change request merged?
    answer: "Yes. An archive push is also accepted once in Done while the change has no archived version. It moves no state"
    by: user
    why: "Accepted recommendation (Q21, answered by number): a merge reported before the archive push would otherwise leave the change unarchived forever"
    rejected: []
  - id: D38
    question: What about goodflows CLI 0.15.0's cr open --change?
    answer: "It breaks with 404 or 409 for any change not stored and approved on the server, with no compatibility mode. Until sync-changes-with-server ships, a person creates, pushes and approves each change through the API before cr open --change"
    by: user
    why: "Accepted recommendation (Q22, answered by number): greenfield, as add-change-states did for its own break"
    rejected: ["a compatibility mode that lets unstored changes link"]
  - id: D39
    question: Which change request does a move name when one transaction touches several that link the change?
    answer: "One whose create, state change or merge report ran in the transaction, over any that were only recomputed; among several of the same kind, the lowest-numbered"
    by: agent
    why: "Found while building: a lease or policy write recomputes several change requests in one transaction and records one move, and the requirement did not say which number it stores. The code picks it this way, as D24 says"
    rejected: []
  - id: D40
    question: Does the move body keep add-change-states' D49 rule, and what does a move from in_review to in_review answer?
    answer: "A move body is exactly to, an optional version that is a positive integer, and an optional note; any other key, or a null version or note, is 422 on the body. A move from in_review to in_review is 409 state_derived and records nothing"
    by: user
    why: "tbrewer accepted the recommendation (held question 1, answered by number): this delta was written before add-change-states archived D49 into the durable spec and must not drop it, and in_review is a state only change requests enter"
    rejected: []
  - id: D41
    question: Which done change refuses further pushes and further archive pushes?
    answer: "One whose latest version was stored by an archive push; a done change whose latest version is an ordinary push, after earlier archived versions, still takes one archive push"
    by: user
    why: "tbrewer accepted the recommendation (held question 2, answered by number): Must scenario 7 step 5 accepts an archive push in done after an ordinary version follows archived ones"
    rejected: ["any done change that has an archived version"]
links:
  threads: ["https://ampcode.com/threads/T-01a247d3-57a7-72de-aed3-6517c67221e3"]
left_to_builder:
  - "Where the reason table lives and how its test finds every rule the verdict can produce, as long as a rule added without a class fails the test suite"
  - "How the hook reads the linked change requests and their verdicts, as long as it reads only the change requests of that one change id, adds no query for a change request without change_id, and the filtered list bar of add-change-states still holds"
  - "Storage of change_request_number and verdict_state on moves, as long as both read back on the moves list and in change_state_changed"
  - "How each new route answer and field is described in the OpenAPI document, under the existing rule that every route is described with every status it returns"
  - "Updating the verify-goodflows feature files whose steps open a change request with a change_id for a change that is not stored and approved"
  - "Wording of every error a person reads, with the bar that each names the input or state at fault and what to do next"
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test"
---

## Why

tbrewer wants goodflows changes to work as project-management items with the server as the source of truth. With add-change-states a person moves a change up to Ready for agent.

## Context

add-change-states stores each change's state and refuses every manual move into or out of In progress, In review and Done, leaving them to this change. It locks ordinary pushes from In progress on and allows the archive push only in In progress and In review.

Today `GoodFlows.ChangeRequests` serializes creates and state changes of change requests that link one change id with an advisory lock (`lock_change_id`). A change request's `change_id` is fixed at create, any number of change requests may link one change, and creating one for a change that is not stored, or not approved, is allowed. Change requests are `draft`, `open`, `merged` or `closed`; verdicts are `pending`, `blocked`, `needs_review` or `mergeable`. Verdicts are recomputed inside many transactions (state changes, uploads, scenario sets, merge leases) and by `RecomputeJob` for dependents, and several of those paths lock change request rows without the change id lock. A merge report does not recompute the verdict. The only split of verdict reasons into an agent's and a person's is the list in the gf-change-build skill.

add-server-change-validation and add-change-work-fields also modify the stored change event requirement in project-events. Whichever of the three archives later merges the others' text into its delta.

## Approaches

- **A, picked:** work the change's state out again in the same transaction as every verdict recompute and change request event, from all its linked change requests, with a reason table on the server. The lock, the archive gate, the state filter and the history are exact at commit; every recompute path pays a small extra read.
- **B:** a background job that reacts to committed events. The state lags by a job cycle, so a push can slip past the lock after work started, and moves need their own ordering.
- **C:** derive the later states on every read. The list would join verdicts per row and break its speed bar, and no move or event would be recorded.
