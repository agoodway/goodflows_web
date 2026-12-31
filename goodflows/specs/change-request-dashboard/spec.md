# change-request-dashboard Specification

## Purpose

Gives account members a change request list and detail page per project in the dashboard, showing each change request's verdict and why, its review packet, evidence, merge status and history, kept current by project events, and lets members answer review items there under the same rules as the API.

## Requirements

### Requirement: Change request pages are scoped to the account's projects
The dashboard SHALL serve a change request list at `/dashboard/accounts/:account_slug/projects/:slug/change-requests` and a detail page at `/dashboard/accounts/:account_slug/projects/:slug/change-requests/:number`. Both MUST require a signed-in user who is a member of the account; every member, whatever their role, SHALL see them.

#### Scenario: Member opens the list
- **WHEN** a signed-in member with role `member` opens the change request list of project `web` in their account
- **THEN** the page shows `web`'s change requests

### Requirement: Unknown projects and change requests redirect
A slug that names no project of the account, a number that names no change request of the project, or a number that is not a positive integer MUST redirect to the account's Projects page with the error flash `Change request not found` or `Project not found`, and MUST NOT show another account's data.

#### Scenario: Project of another account
- **WHEN** a signed-in user opens the change request list with their own account's slug and the slug of a project that belongs only to another account
- **THEN** they are redirected to their account's Projects page with the flash `Project not found`

#### Scenario: Unknown number
- **WHEN** a member opens change request 999 of a project that has 3 change requests
- **THEN** they are redirected to the account's Projects page with the flash `Change request not found`

### Requirement: Change request pages are reached from the Projects page
The Projects page SHALL link each project's slug to the project overview, which links to the change request list. The pages SHALL keep the Projects item active in the sidebar and show the breadcrumbs Dashboard, Projects, the project slug linking to the project overview, Change requests and, on the detail page, `#<number>`.

#### Scenario: Projects page links to the overview
- **WHEN** a member views the Projects page
- **THEN** each project slug links to that project's overview

#### Scenario: Projects page links to the list
- **WHEN** a member opens a project's overview from the Projects page
- **THEN** the overview links to that project's change request list

#### Scenario: Breadcrumb links to the overview
- **WHEN** a member opens change request 42 of project `web`
- **THEN** the breadcrumb `web` links to `web`'s overview

### Requirement: The list pages and filters change requests
The list SHALL show the project's change requests by `number` descending, 50 per page, with a Load more button while more exist. A filter SHALL select Active (state `draft` or `open`, the default), Merged, Closed or All, and the filter MUST be kept in the URL as `?state=active|merged|closed|all`. Each row SHALL link to the change request's detail page. When the filter matches nothing, the page SHALL show an empty state naming the filter.

#### Scenario: Default filter
- **WHEN** a project has change requests 41 (closed), 44 (merged), 45 (open) and 47 (draft) and a member opens the list
- **THEN** the rows are 47 then 45

#### Scenario: More than one page
- **WHEN** a project has 51 active change requests and a member presses Load more
- **THEN** the list shows all 51, and the Load more button is gone

#### Scenario: Filter in the URL
- **WHEN** a member opens the list with `?state=closed`
- **THEN** the Closed filter is selected and only closed change requests are listed

### Requirement: The list shows change requests with their verdicts
Each row SHALL show the number, title, source and target branch, the state when it is not `open`, the verdict state, the review count as `<cleared> of <items>`, and the update time as `YYYY-MM-DD HH:MM UTC`. A closed change request SHALL show no verdict. A change request with no stored verdict SHALL show `Pending` and `0 of 0`.

#### Scenario: Review count
- **WHEN** change request 45's stored verdict has `review` `{"items": 4, "cleared": 2}`
- **THEN** its row shows `2 of 4`

### Requirement: Merged rows show the verdict at merge
For a merged change request the verdict SHALL be the verdict state at merge, and the row MUST say `Merged without a mergeable verdict` when the merge report says so.

#### Scenario: Verdict of a merged change request
- **WHEN** change request 43 was merged while its verdict was `blocked`, and its stored verdict was later recomputed
- **THEN** with the Merged filter its row shows `Blocked` and `Merged without a mergeable verdict`

### Requirement: The detail page shows the change request and its verdict
The detail page SHALL show the change request's number, title, state, verdict state, source branch, target branch and head (the first 7 characters, or `No head yet` when it has none). It SHALL show the verdict's policy version and computed time. A change request with no stored verdict MUST say that the verdict has not been computed.

#### Scenario: No head yet
- **WHEN** a member opens a change request that has no head
- **THEN** the page shows `No head yet` as its head

### Requirement: The detail page explains the verdict
The detail page SHALL explain every reason of the stored verdict as "The verdict panel summarizes an active verdict" and "The verdict at merge is summarized the same way" require. A merged change request SHALL show the reasons stored with the merge report, not the stored verdict.

#### Scenario: Needs review
- **WHEN** change request 46's verdict is `needs_review` with reasons `one_way_door` (subject `[]`) and `path_match` (subject `["priv/repo/migrations/**"]`)
- **THEN** the page shows `Needs review` and summarizes the reasons as 1 one-way door and 1 sensitive path, each linking to its review item group, where the sensitive path item shows `priv/repo/migrations/**` and its matched files

#### Scenario: Mergeable with no reasons
- **WHEN** change request 46's verdict is `mergeable` with no reasons
- **THEN** the page shows `Mergeable` and says that nothing blocks merging at the head

### Requirement: The detail page shows the review packet
For a change request in state `draft` or `open`, the detail page SHALL show the review packet at the current head, grouped by kind as "Review items are grouped by kind and show their subject" requires: each item's kind as a readable name, its message (for `diff_only_set` and `unproven_claim`, the explanation their own requirements give instead), its subject, and its current answer at the head with who gave it, when, and the option and note. A carried answer SHALL also say that it was carried and from which short head. An item with no answer at the head MUST say so, as "An unanswered review item reads as needing an answer" requires. The page MUST NOT show answers given at other heads as the item's answer. A merged or closed change request SHALL show no review items.

#### Scenario: Answered and unanswered items
- **WHEN** change request 46 has a `one_way_door` item approved by member T at the current head and a `sensitive_path` item with no answer at the head
- **THEN** the page shows `1 of 2 cleared`, the one-way door item as approved by T with the time, and the sensitive path item as having no answer at this head

#### Scenario: Answer at an earlier head
- **WHEN** an item was approved at head `a1b2c3d…`, head `d4e5f6a…` is now current, and its diff differs
- **THEN** the item shows no answer at this head

#### Scenario: Carried answer
- **WHEN** T's approval at `a1b2c3d…` carried to `d4e5f6a…`
- **THEN** the item shows it as approved by T and carried from `a1b2c3d`

### Requirement: The verdict panel summarizes an active verdict
For a change request in state `draft` or `open` with a stored verdict, the verdict panel SHALL show one summary line for `blocked` reasons and one for `pending` reasons, blocked first, each naming every kind of reason it holds in plain words without rule names or internal terms, with the number of reasons where several of one kind share a phrase, and linking a phrase to the place on the page or the parent change request where a person acts on it when there is one. A `pending` `scenario_set_approval` reason that is a review item SHALL link to its item. Below the lines, a list closed until the reader opens it SHALL hold one plain sentence per `blocked` and `pending` reason, naming what the reason is about, and a reader's open list SHALL stay open across live refreshes. The `needs_review` reasons SHALL be summarized as one count of review items per item kind, each count linking to that kind's group in the review items, together with the change request's review count (items cleared of the total); a `needs_review` reason no item holds SHALL appear on that line and in the closed list. The panel MUST NOT list a `needs_review` reason row by row, and its wording MUST NOT change the reason messages the API returns. A reason the page has no wording for SHALL show its stored message. With no reasons it SHALL say that nothing blocks merging at the head.

### Requirement: A draft's mergeable verdict reads Mergeable once ready
Wherever the dashboard shows the verdict of a `draft` change request (the change request list, the detail page header, and the project overview), a `mergeable` verdict SHALL read `Mergeable once ready`, because a merge lease needs the change request `open`. Every other verdict, and a `mergeable` verdict of an `open` change request, SHALL keep its usual name.

### Requirement: The verdict at merge is summarized the same way
For a merged change request, the verdict panel SHALL show the reasons stored with the merge report as the same summary lines per outcome, with the `needs_review` line counting the reasons' items by kind as plain text, and a list closed until the reader opens it with one plain sentence, in the past tense, for every reason at merge. When the verdict state at merge is `mergeable`, every `needs_review` reason was cleared by review, so the panel MUST NOT show them as a needs-review line or list them in the closed list; it SHALL instead show one line saying review was cleared before merge, counting their items by kind in the same plain words, with the review count (items cleared of the total). With no reasons at merge it SHALL say that nothing blocked the merge.

### Requirement: Review items are grouped by kind and show their subject
For a change request in state `draft` or `open`, the review items SHALL be grouped by item kind, each group showing its kind, the number of its items and how many are cleared. Each item SHALL show what it is about from its packet data: the path for `unmapped_area`; the feature and its changed paths for `undriven_feature`; the pattern and each matched file with its additions and deletions for `sensitive_path`; the door reason for `one_way_door`; the question text for `question`; the risk and location for `open_item`; the scenario and its result for `failed_scenario` and `not_run`; the claim and its proof level for `unproven_claim`; the capability, requirement and scenario for `spec_gap`; the scenario and how it changed for `diff_set_weakened`; the limit and the changed counts for `size`; the set version and digest for `diff_only_set` and `scenario_set_approval`; the outcome, reviewed commit, finding counts and self-reported reviewer for `code_review`, with a way to open that review; and the pattern or feature, each matched resolved path and the resolution's commit for `merge_conflict_resolved`. Each item SHALL keep its current answer at the head, who gave it and when, its note, and its answer actions.

### Requirement: Unmapped and undriven items can be approved in bulk
A member who may answer the items SHALL be able to approve, in one action, every unanswered `unmapped_area` item, or every unanswered `undriven_feature` item, at the head the page showed. Before storing anything the page MUST list the items the action will approve and take an optional note of at most 10,000 UTF-8 bytes; the list MUST NOT change while it is open. The action SHALL store one `approve` answer per listed item, through the dashboard channel, in one transaction, with the effects of answering each item through the API. It MUST store nothing and say why when the change request is no longer `draft` or `open`, its head is no longer the one the page showed, a listed item is no longer an item at the head, or a listed item has an answer at the head. Items that already had an answer at the head when the list opened MUST keep it. No other item kind SHALL offer a bulk approval, except the bulk re-apply that "Members re-apply earlier answers in the dashboard" requires.

### Requirement: Approve is one click with a note in its menu
On a `draft` or `open` change request, an item whose answers include `approve` and that has no current `approve` at the head SHALL offer Approve as a split button to a member who may answer it. Its main part MUST store `approve` with no note at the head the page showed without asking for confirmation, with the effects and refusals of a dashboard answer. Its menu SHALL offer Approve with note, which asks for an optional note and stores `approve` with it at the head the page showed. On `diff_only_set` and `unproven_claim` items the main part SHALL be named as their approve answer ("Confirm these scenarios", "Confirm the claim" or its plural) and the menu entry as that answer with a note.

### Requirement: An approved item offers Unapprove
On a `draft` or `open` change request, an item with a current `approve` at the head, of a kind other than `scenario_set_approval` and `diff_set_weakened`, SHALL offer Unapprove in place of Approve to a member who may answer it. On `diff_only_set` and `unproven_claim` items it SHALL be named "Withdraw confirmation". A `question` item with a current `choose` at the head SHALL likewise offer Withdraw choice in place of Choose, and MUST NOT offer Choose until the choice is withdrawn. Unapprove MUST withdraw the approval at the head the page showed without asking for confirmation. When the withdrawal is refused the page SHALL say why and show the item as it is at the current head. The item's other answers SHALL stay offered.

### Requirement: The detail page shows the review count and open tasks
For a change request in state `draft` or `open`, the detail page SHALL show the number of items cleared of the total, and every `open` task of the change request with its item, answer, note and creator.

#### Scenario: Open task
- **WHEN** change request 46 has an `open` task created by a `request_change` answer with note `split it`
- **THEN** the page lists the task with its item, the answer, the note `split it` and who created it

### Requirement: The detail page shows evidence
The detail page SHALL show:
- each of the policy's required workflows, with `passed`, `failed`, `missing` or `unqualified` at the head from the verdict's `workflow_evidence`, and, when the verdict has `resolution_workflow_evidence`, the same for the merge resolution's commit on a separate `On the merge resolution` row
- the intent and diff scenario sets the verdict graded, with version and approval
- the verify run IDs the verdict counted
- a claims summary: door, and the number of safe-because claims, questions and open risks
- the opener, the linked change, and the parent change request linked to its detail page

#### Scenario: Missing required workflow
- **WHEN** the policy requires workflow `ci` and the verdict has a `required_workflow_missing` reason with subject `["ci"]`
- **THEN** the evidence shows `ci` as `missing`

### Requirement: Required workflow evidence says why a run does not count and links the judged run
An `unqualified` required workflow MUST be shown with a neutral badge reading `Unqualified`, never as passed, with its `detail` in plain words. Every required workflow whose assessment names a `run_id` SHALL link to that run's detail page at `/dashboard/accounts/:account_slug/projects/:slug/runs/:run_id`, the run the gate was judged on. In the workflow runs panel, a required workflow that is `unqualified` with no judged run SHALL say no run can count and why instead of saying there is no clean run.

#### Scenario: Cancelled strict run
- **WHEN** the newest verified run of strict workflow `backend` on the head was cancelled
- **THEN** the evidence shows `backend` as `Unqualified` with `The newest run was cancelled.` and a link to that run

#### Scenario: No verified producer
- **WHEN** strict workflow `backend` has runs on the head but none from a verified producer
- **THEN** the evidence shows `backend` as `Unqualified` with `This server cannot verify who produced its runs.` and no run link, and the workflow runs panel says `No run that can count: this server cannot verify who produced its runs`

#### Scenario: Merge resolution
- **WHEN** the verdict has `resolution_workflow_evidence` in which `ci` qualified
- **THEN** the evidence shows `ci` as `Passed` on a separate `On the merge resolution` row with a link to its judged run

### Requirement: The detail page shows merge status
For an active change request, the merge status SHALL show the lease held on it (holding key name and expiry) or `No lease held`. For a merged change request it SHALL show the merged commit, target branch, merge time, the verdict state at merge, and `Merged without a lease` when the report says so. When `merged_without_mergeable_verdict` is true, the page MUST show a warning notice naming the verdict state at merge.

#### Scenario: Merged without a mergeable verdict
- **WHEN** change request 43 was reported merged while its verdict was `needs_review`, without a lease
- **THEN** the page shows a warning that it was merged without a mergeable verdict, with `Needs review` as the verdict at merge, and shows `Merged without a lease`

#### Scenario: Held lease
- **WHEN** change request 46 is mergeable and key `ci-merge` holds an active lease on it
- **THEN** the merge status names `ci-merge` and the lease's expiry time

### Requirement: The detail page shows the state history
The page SHALL list the state history oldest first, with each transition, who made it, and when.

#### Scenario: Draft marked ready
- **WHEN** change request 46 was opened as a draft and then marked ready
- **THEN** the history lists the move from `draft` to `open` with who made it and when, after the opening

### Requirement: Pages update on project events
While a member has a change request page open, a committed project event for that project SHALL refresh the page without a reload, within 2 seconds of the event. A refresh MUST keep the list's filter, the rows already loaded, and an answer dialog the member has open.

#### Scenario: Verdict changes while open
- **WHEN** a member has change request 46 open and a verify run moves its verdict from `needs_review` to `mergeable`
- **THEN** the page shows `Mergeable` without the member reloading

#### Scenario: Reasons change while the state holds
- **WHEN** a member has change request 46 open with reasons `one_way_door` and `should_not_run`, and a verify run clears `should_not_run`
- **THEN** the verdict summary shows only the one-way door count, without the scenario not run, without the member reloading

#### Scenario: Retarget while open
- **WHEN** a member has change request 46 open and it is retargeted from `main` to `release/2`
- **THEN** the page shows target `release/2` without the member reloading

#### Scenario: Task completed while open
- **WHEN** a member has change request 46 open with one open task, and the author agent completes it
- **THEN** the page no longer lists the task, without the member reloading

### Requirement: Members answer review items in the dashboard
On the detail page of a change request in state `draft` or `open`, each review item SHALL offer the answers its kind allows: Approve, Reject, Request change, and Choose with one of the question's options. Each answer SHALL open a dialog whose confirm button carries the answer's name. `diff_only_set` and `unproven_claim` items name their `approve` and `request_change` answers as their own requirements say; every other kind uses the names above. The note field is required for `reject` and `request_change` answers and optional otherwise, at most 10,000 UTF-8 bytes.

#### Scenario: Request change needs a note
- **WHEN** member M confirms Request change with an empty note
- **THEN** the dialog shows an error under the note field and nothing is stored

#### Scenario: Choose an option
- **WHEN** a question item has options `keep` and `drop` and M chooses `drop`
- **THEN** the stored answer is `choose` with option `drop`

### Requirement: Dashboard answers have the API's effects
A confirmed answer SHALL be stored for the head the page showed, by the signed-in member's membership, with the same effects as an API answer: it replaces the item's earlier answer at the head, makes that answer's open task stale, creates a task for Reject and Request change, records scenario set decisions for `scenario_set_approval` and `diff_set_weakened`, records events, and recomputes the verdict. The page SHALL then show the new answer and verdict.

#### Scenario: Approve an item
- **WHEN** member M approves change request 46's `one_way_door` item from the dashboard
- **THEN** the item shows as approved by M, the cleared count rises by one, and the stored answer has M's membership and the head the page showed

### Requirement: Dashboard answers follow the API's rules
The dashboard MUST apply the API's rules on who may answer: any member may answer an item, except that `scenario_set_approval` and `diff_set_weakened` follow the policy's `scenarios.approver`. When the signed-in member may not answer an item, the item MUST show no answer actions and SHALL say who may answer it (`Another member must approve this set` or `An owner or admin must approve this set`). When the member is the project's orchestrator, the limits of `orchestrator.answer_reviews` SHALL apply too, and an item they refuse MUST show no answer actions and SHALL say that the project's orchestrator limit refuses it. Withdrawing an answer stores none, so it is not an answer action here and the orchestrator's limits SHALL NOT apply to it: an item they refuse SHALL still offer the orchestrator Unapprove or Withdraw choice wherever it would offer them to another member.

#### Scenario: Author under other_member
- **WHEN** `scenarios.approver` is `other_member` and the member who opened change request 46 views its `scenario_set_approval` item
- **THEN** the item shows no answer actions and says that another member must approve the set

### Requirement: Dashboard answers need the shown head and an active change request
When the change request's head changed after the page was rendered, a confirmed answer MUST store nothing; the page SHALL show the error flash `A new head was reported. Review the items at the new head.` and show the new packet. A merged or closed change request MUST offer no answer actions.

#### Scenario: Head moved while the dialog was open
- **WHEN** member M opens the Approve dialog at head `a1b2c3d…`, head `d4e5f6a…` is then reported, and M confirms
- **THEN** no answer is stored, the flash says a new head was reported, and the page shows the packet at `d4e5f6a…`

#### Scenario: Merged change request
- **WHEN** a member views merged change request 44
- **THEN** no item offers answer actions

### Requirement: The detail page shows each graded scenario set
Below the evidence summary, the detail page SHALL show the intent and diff sets in the verdict, each with its version, digest prefix, `Approved`/`Not approved` (intent) or `Accepted`/`Not accepted` (diff), the uploader, and the verify run its results came from. A diff set SHALL also show its revision and baseline version. A set the verdict does not grade MUST say so and why.

#### Scenario: Graded sets
- **WHEN** change request 42's verdict grades intent version 3 (approved) and diff version 2 (not accepted, baseline version 1), with results from runs `7c1d…` and `3b9e…`
- **THEN** the page shows intent version 3 as `Approved` with run `7c1d…`, and diff version 2 as `Not accepted` with baseline version 1 and run `3b9e…`

#### Scenario: Intent set not approved
- **WHEN** the policy requires an approved intent set and change request 42's current intent version is not approved
- **THEN** the intent set shows `Not graded` with a note that no verify run counts until its current version is approved

### Requirement: The detail page lists each scenario's result
For each set in the verdict, the page SHALL list every scenario in front matter order with its ID, name, priority and result. The result SHALL be the one the verdict stores, from the newest counted run of that set: `Passed`, `Failed`, `Not run`, or `No result` when the set is not graded or no counted run has the scenario.

#### Scenario: Failed must scenario
- **WHEN** diff scenario `retry-backoff` is a `must` and the verdict stores result `failed` for it
- **THEN** its row shows ID `retry-backoff`, its name, `Must` and `Failed`

#### Scenario: No counted run
- **WHEN** the intent set is graded but no counted verify run grades it
- **THEN** each of its scenarios shows `No result`

### Requirement: The detail page lists decisions on each set
For each set in the verdict, the page SHALL list the approve and reject decisions recorded on its current digest, oldest first, with who made each (member email), its channel, its time and, for a rejection, its note. A set with none SHALL say so. A decision with channel `change` SHALL read as an approval with the change, naming the change id and version and the member who made the approving move (the move into Ready for agent), labelled "moved to Ready for agent by", not the member who pushed the version, and MUST NOT read as a dashboard approval by that member. When such a decision has no change id or version, it SHALL still read as an approval with the change, naming the member who made the approving move. When such a decision recorded added scenarios, it SHALL list their ids as added after the approval; a change approval with none SHALL show no such list.

#### Scenario: Rejection with a note
- **WHEN** member `ada@example.com` rejected intent version 3 in the dashboard with note `Check Retry-After`
- **THEN** the intent set lists `Rejected by ada@example.com` with channel `dashboard`, the time and the note

#### Scenario: Approval with the change
- **WHEN** the intent set's digest was approved through version 3 of change `add-x`, pushed by `ada@example.com` and moved to Ready for agent by `bob@example.com`
- **THEN** the intent set lists an approval with change `add-x` v3, moved to Ready for agent by `bob@example.com`, with channel `change`, and does not name `ada@example.com`

### Requirement: The detail page lists the change request's verify runs
The page SHALL list up to 50 of the change request's verify runs on the digests of its intent and diff set versions, newest finished first, each with its run ID prefix, set and version, commit prefix, finish time and result counts.

#### Scenario: Runs on two sets
- **WHEN** change request 42 has one final run on its intent digest and two on its diff digests
- **THEN** the page lists the three runs, newest finished first, each naming its set and version

### Requirement: The detail page explains each verify run
Each listed run MUST be marked `Counts` when the verdict counted it, or else with the first reason that applies: still uploading, dirty tree, merge-result run, older set version, intent set not approved, diff set does not name the head, no Git facts at the head, or commit does not count at the head.

#### Scenario: Dirty run
- **WHEN** a final verify run on the head grades the current diff digest from a dirty tree
- **THEN** it is listed with `Dirty tree`, not `Counts`

#### Scenario: Older set version
- **WHEN** a clean final run grades diff version 1 and the current diff version is 2
- **THEN** it is listed with `Older set version`

#### Scenario: Counted run
- **WHEN** the verdict's counted runs include run `3b9e…`
- **THEN** run `3b9e…` is listed with `Counts`

#### Scenario: Earlier commit that still counts
- **WHEN** a run on an earlier commit counts because every later commit changes only ignored paths
- **THEN** it is listed with `Counts`

### Requirement: The detail page shows the workflow runs at the head
The page SHALL list one row per workflow with a run on the verdict's head whose source is not dirty: for a required workflow, the run the verdict counted; for any other, the newest such run. Each row SHALL show the workflow, whether it is required, the outcome, start time, duration and trigger, and link to the CI run when the run has a CI URL. A required workflow the verdict found no run for MUST show `Missing`.

#### Scenario: Required and other workflows
- **WHEN** the policy requires `ci`, `e2e` and `lint`, and the head has clean runs of `ci`, `lint` and `nightly-perf`
- **THEN** the panel shows `ci` and `lint` as required with their runs, `e2e` as required and `Missing`, and `nightly-perf` as not required

#### Scenario: Retried workflow
- **WHEN** the head has a failed `ci` run and a later passed `ci` run, both clean
- **THEN** the panel shows one `ci` row, the passed run

#### Scenario: Dirty local run
- **WHEN** the newest `ci` run on the head is from a dirty tree and an older one is clean
- **THEN** the panel shows the older clean run

#### Scenario: CI link
- **WHEN** a shown run has `ci.url` `https://github.com/acme/web/actions/runs/1`
- **THEN** its row links to that URL

### Requirement: Merged and closed change requests show frozen evidence panels
For a merged or closed change request with a stored verdict, the scenario, verify run and workflow run panels SHALL show what the stored verdict saw, at the verdict's head, and MUST NOT give reasons for verify runs other than `Counts` and `Not counted`. The page MUST say that nothing updates them.

#### Scenario: Merged change request
- **WHEN** a member opens merged change request 43 whose stored verdict graded diff version 2 at head `H`
- **THEN** the panels show diff version 2's results and the workflow runs on `H`, marked as frozen

### Requirement: Evidence panels refresh on run events
While a member has the detail page open, a `workflow_run_stored` or `verify_run_stored` event for its change request SHALL refresh the panels without a reload, within 2 seconds, even when the verdict does not change.

#### Scenario: Workflow run that is not required
- **WHEN** a member has change request 46 open and a clean `nightly-perf` run on its head is stored
- **THEN** the workflow runs panel shows `nightly-perf` without the member reloading

#### Scenario: Verify run that does not count
- **WHEN** a member has change request 46 open and a dirty verify run on its current diff digest is finalized
- **THEN** the verify runs table lists it with `Dirty tree` without the member reloading

### Requirement: Scenario rows expand to show their details
Each row of a set's scenario table SHALL have a toggle that opens a details row directly below it and closes it again. The toggle MUST be a button that is reachable by keyboard, has an accessible name naming the scenario ID, and reports whether the row is open. A row a member opened SHALL stay open when the page refreshes on a project event, until the member closes it or leaves the page.

#### Scenario: Open a row
- **WHEN** a member clicks the toggle of diff scenario `3`
- **THEN** a details row for scenario `3` appears below its row and the toggle reports it is open

#### Scenario: Open row survives a refresh
- **WHEN** a member has opened diff scenario `3` and a project event refreshes the page
- **THEN** the details row for scenario `3` is still open

### Requirement: Details show the scenario's text from the set file
The details row SHALL show the scenario's section of the graded version's set file, without its heading line, rendered from Markdown. A section SHALL be the text under the body's `## Scenarios` heading from the scenario's `### <id>. <name>` or `#### <id>. <name>` heading to the next heading of the same or a higher level, ignoring headings in fenced code blocks.

#### Scenario: Steps and Expect lines
- **WHEN** diff scenario `2`'s section reads `### 2. Mark a todo done without changing its title (Must)`, a Why line and four numbered steps each with a nested `- Expect:` item, and its digest matches
- **THEN** the details row shows the Why line as a paragraph and the four steps as a numbered list, each with its Expect line nested under it, and not the heading

#### Scenario: Inline Markdown
- **WHEN** a step reads ``Click **Save** and enter `-1` in **Quantity**.``
- **THEN** `Save` and `Quantity` render bold and `-1` renders as code

#### Scenario: Scenario under a group heading
- **WHEN** a set groups scenarios under `### Signed in as admin` with scenario `4` under `#### 4. Revoke a key (Must)`, and its digest matches
- **THEN** scenario `4`'s details row shows the text under its `####` heading up to the next `####` or `###` heading

### Requirement: Rendered scenario text is sanitized
The rendered HTML MUST contain only the tags and attributes of the html_sanitize_ex Markdown allow list. Raw HTML in a section MUST NOT be passed through, links MUST allow only `http`, `https` and `mailto` URLs, and no script, style or event handler attribute may reach the page.

#### Scenario: Raw HTML in a section
- **WHEN** a section contains `<script>alert(1)</script>` and `<img src=x onerror=alert(1)>`
- **THEN** the details row has no `script` element, no `onerror` attribute, and runs no script

#### Scenario: Script link
- **WHEN** a section contains `[docs](javascript:alert(1))`
- **THEN** the rendered link has no `javascript:` URL

### Requirement: Scenario text is shown only when it matches its digest
The page MUST show a scenario's section only when the SHA-256 of the section, heading line included, equals the digest stored for that scenario in the version's `sections`. Otherwise the details row MUST say the scenario's text could not be matched to the set file and show no text.

#### Scenario: Digest does not match
- **WHEN** a version was uploaded by a client whose section for scenario `S2` hashes differently from the body the server splits
- **THEN** scenario `S2`'s details row says its text could not be matched to the set file and shows no text

### Requirement: Details show the run result of the scenario
The details row SHALL show, from the verify run the row's result came from, the result's failed step as `Failed at <step>` and its reason when either is set, and each artifact the result lists as evidence, unexpired images first and then the others, each group in evidence order, an image with the last segment of its path and any other with its whole path. An artifact whose object exists SHALL link to its download; an expired artifact MUST show `Expired` and no link. When the row has no result from a counted run, the details row SHALL say that no verify run result exists for the scenario.

#### Scenario: Failed scenario with evidence
- **WHEN** diff scenario `retry-backoff` failed in run `3b9e…` with failed step `3`, reason `Banner read "Saved"` and evidence `shot-3` (`image/png`, 120,000 bytes)
- **THEN** its details row shows `Failed at 3`, the reason, and `shot-3`'s file name, linking to its download

#### Scenario: Expired evidence
- **WHEN** a result's evidence artifact was deleted by retention
- **THEN** the artifact is listed with `Expired` and no download link

#### Scenario: No counted run
- **WHEN** the intent set is graded but no counted verify run grades it
- **THEN** each intent scenario's details row shows its text and says no verify run result exists for it

#### Scenario: Merged change request
- **WHEN** a member opens a details row on merged change request 43 whose stored verdict used run `3b9e…`
- **THEN** the row shows the text of the version and the result details of run `3b9e…` from the stored verdict

### Requirement: Members download verify run evidence from the dashboard
`GET /dashboard/accounts/:account_slug/projects/:slug/verify-runs/:run_id/artifacts/:artifact_id` SHALL redirect a signed-in member of the account to a short-lived presigned download URL for that artifact of a `final` run. The download links on the page SHALL make the object store serve the file as an attachment named by the last segment of its path, and no path may add to or end that header's file name. The route's plain address SHALL let the browser show the file. Presigned URLs MUST NOT appear in the detail page's HTML.

#### Scenario: Download evidence
- **WHEN** a member follows the download link of artifact `shot-3` of final run `3b9e…`
- **THEN** the server redirects to a presigned URL whose object has the artifact's declared SHA-256

### Requirement: Evidence downloads refuse what is not there or not theirs
The download route MUST respond `404` when the project, run or artifact does not exist in the account, the run is not `final`, or the artifact is expired. A user who is not a member of the account MUST be redirected to `/dashboard` and a signed-out user to log in, and nothing is presigned for either.

#### Scenario: Expired artifact
- **WHEN** a member requests an artifact that retention deleted
- **THEN** the server responds `404`

#### Scenario: Not a member
- **WHEN** a signed-in user who is not a member of the account requests an artifact URL of that account
- **THEN** the server redirects to `/dashboard` and presigns nothing

### Requirement: Workflow runs at head link to their runs
Each run in the detail page's workflow runs panel SHALL link to that run's detail page in the run history.

#### Scenario: Required workflow run
- **WHEN** change request 42's panel shows run X for required workflow `ci`
- **THEN** the `ci` row links to run X's detail page

### Requirement: The linked change id links to its stored change
On a change request's detail page, the change id SHALL link to the stored change's detail page at `/dashboard/accounts/:account_slug/projects/:slug/changes/:change_id` when the project has a stored change with that id, and SHALL stay plain text when it has none.

#### Scenario: Stored change
- **WHEN** a member opens change request 12, whose change id `add-login` is stored in project `web`
- **THEN** the change id links to `add-login`'s detail page

#### Scenario: No stored change
- **WHEN** a member opens a change request whose change id has no stored change in the project
- **THEN** the change id is plain text with no link

### Requirement: The verdict panel says when a reviewer's request blocks merging
For a `draft` or `open` change request whose stored verdict is `blocked` with `review.requested_changes` above 0, the verdict panel SHALL say that a reviewer asked for changes, give the number of items, and lead to those items, which stay listed after their tasks are marked done, in addition to what the panel shows today.

### Requirement: An unanswered review item reads as needing an answer
For every item kind, an item with no answer at the head SHALL show the state "Needs an answer", styled as a neutral state and not as a failure. Answered states of other kinds are unchanged; an answered `diff_only_set` or `unproven_claim` item SHALL read as being about the scenarios or the claim, not the change request.

### Requirement: The diff-only item says what the reviewer decides
The `diff_only_set` group SHALL be titled "Confirm scenarios written with the change" and its item SHALL explain, with the count of scenarios in the diff set version the verdict holds, that no scenarios were approved before the change was built, that those scenarios were written with the change and, when the set is graded at the head, that they grade it, and that a person decides whether they are enough. Its answer dialog SHALL show the same explanation, not the reason message. Its answer buttons, dialog and accessible names SHALL say "Confirm these scenarios" for `approve` and "Ask for more scenarios" for `request_change`; the answers stored and sent MUST stay `approve` and `request_change`. Answering it MUST NOT change the diff set's Accepted or Not accepted status.

### Requirement: The diff-only item shows the set it is about
The `diff_only_set` item SHALL show the diff set version and short digest, its number of scenarios and of Must scenarios, and a link to that set's scenarios on the same page. When the set is graded at the head, it SHALL also show how many passed, failed and were not run (a scenario without a result counts as not run). When it is not graded, it SHALL say the set does not name the head, show no result counts, and MUST NOT say the scenarios grade the change.

### Requirement: The unproven-claim item says what the reviewer decides
The `unproven_claim` group SHALL be titled "Check a claim yourself" and its item SHALL explain, with the number of claims and the right singular or plural, that those claims about why the change is safe have less proof than the policy asks for, what that proof is in plain words, and that a person decides whether the claims hold, one answer covering all of them. It MUST NOT say or imply that a claim is false. Its answer dialog SHALL show the same explanation, not the reason message. Its answer buttons, dialog and accessible names SHALL say "Confirm the claim", in a plural form when the item holds more than one claim, for `approve` and "Ask for stronger proof" for `request_change`; any action that re-applies an earlier answer to the item SHALL use the same verb; the answers stored and sent MUST stay `approve` and `request_change`.

### Requirement: Each unproven claim shows the proof it has and the proof wanted
For each claim, the `unproven_claim` item SHALL show the fact; the claim's proof level and the policy's minimum level, each with its plain meaning; the claim's location, marked as what the claim points at; and its evidence references when it has any. The item SHALL show once the meaning of all four levels in order: stated, pointed, walked, ran.

### Requirement: The unproven-claim item offers the files changed at the head
The `unproven_claim` item SHALL offer the list of every changed file in the head's Git facts, with the old path beside the path of a renamed or copied file, from the head the packet shows, closed until the reviewer opens it; until then the page MUST NOT carry the list's paths. Once opened it SHALL stay open when the page refreshes, until the reviewer closes it or leaves the page. The `unproven_claim` item data MUST NOT change.

### Requirement: The detail page shows earlier answers
When an item has an `earlier_answer`, the page SHALL show it apart from the current answer, with who gave it, the short head, the answer, the option and the note; whether the item's paths are unchanged or changed since, with the commit count, or the commit count alone when `item_paths_changed` is null, or that it cannot tell what changed when `changed_since` is null; and that the item itself changed when `content_changed` is true. A re-applied current answer SHALL show whose answer it re-applied and from which short head.

### Requirement: Members re-apply earlier answers in the dashboard
On the detail page of a change request in state `draft` or `open`, each item whose `earlier_answer.reapplicable` is true SHALL offer a re-apply action. The review panel SHALL offer a bulk re-apply when at least one item is re-applicable with `item_paths_changed` false and `content_changed` false, and it MUST NOT include any other item.

### Requirement: Dashboard re-apply has the API's effects
Each re-apply action SHALL open a confirm dialog listing the items it covers with their earlier answers; the list MUST NOT change while the dialog is open. Confirming SHALL store the answers as the reapply route does, for the head the page showed. It MUST store nothing and say why when the change request is no longer `draft` or `open`, the head moved, or a listed item is no longer re-applicable at the head.

### Requirement: Project members see the queue by target
The project change request list SHALL distinguish the active holder, the next CR and the remaining CRs with their one-based positions grouped by target branch. Notify the open page on join as well as promotion, removal and lease changes, without a reload by the member. Offer no controls to change the queue.

### Requirement: The detail page shows builders' questions and the orchestrator's decisions
The change request detail page SHALL show each question with its recommendation, whether it is risky, and its answer with who gave it, when and any note, and the merge approval with who gave it, when and any note. It SHALL show submitted text as plain text, never as markup, and SHALL show a new question, answer or merge approval without a reload.

### Requirement: Evidence files preview in a dialog
In a scenario's details row, each unexpired image, video or text artifact SHALL open in one dialog on the page. The dialog SHALL step through that scenario's previewable artifacts in the order the details row lists them, with its previous and next controls and with the left and right arrow keys, except that the arrow keys do not step away from a video. Stepping past the last artifact SHALL show the first, and stepping back from the first the last. The dialog SHALL link to the shown artifact's plain download address, opening in a new tab. Image and video artifacts are those whose content type is `image/*` or `video/*`, whatever their extension. Text artifacts are those that are not image or video artifacts and whose content type is `text/*`, any type ending in `+json`, `+xml` or `+yaml`, or `application/` followed by `json`, `jsonl`, `x-jsonlines`, `x-ndjson`, `xml`, `yaml`, `x-yaml`, `toml`, `sql`, `x-sh`, `javascript` or `typescript`; and those stored as `application/octet-stream` whose extension is `.txt`, `.log`, `.out`, `.err`, `.md`, `.markdown`, `.html`, `.htm`, `.css`, `.csv`, `.tsv`, `.json`, `.jsonl`, `.ndjson`, `.har`, `.xml`, `.yaml`, `.yml`, `.toml`, `.ini`, `.conf`, `.diff`, `.patch`, `.sql`, `.sh`, `.js`, `.jsx`, `.ts`, `.tsx`, `.ex`, `.exs`, `.py`, `.rb`, `.go` or `.rs`. No other artifact SHALL have a preview.

### Requirement: Text previews are inert and bounded
A text preview SHALL show the file's characters as text and MUST NOT render or run markup in it. It SHALL show at most the first 262,144 bytes and say so when the file is longer. A complete, valid JSON file, one stored with a JSON content type or as `application/octet-stream` with the extension `.json`, SHALL be indented by changing only its whitespace, or show as uploaded when nesting could make its indented text longer than 1,048,576 bytes; the server MUST NOT build text longer than that. A file is not text when the part read holds a NUL byte; other bytes that are not UTF-8 show as replacement characters, except that a character the size limit cuts in two is left out. JSON the server cannot decode, such as a string with half a surrogate pair, shows as uploaded. A file that is not text, and a file the object store does not return, whether it refuses or stops answering, SHALL get a message in place of the text, and the page SHALL keep working meanwhile. Text that arrives after the reader moved to another file MUST NOT show. The preview MUST read only an unexpired artifact of a `final` run of the page's project.

### Requirement: The detail page lists code reviews
The change request detail page SHALL list every code review of the change request, newest stored first, each with its outcome, its reviewer and model marked as self-reported, its commit, when it was stored, the number of findings per severity, and whether it covers the current head, covers another commit only, or read uncommitted code. A new review SHALL appear without a reload within 2 seconds of being stored. A merged or closed change request SHALL show its reviews the same way.

### Requirement: A listed code review opens to its findings and report
A member SHALL be able to open a listed review and read each finding with every field it has, and the whole report. Report and finding text SHALL follow the rules of *Rendered scenario text is sanitized*, except that raw HTML SHALL show as the text that was sent, so that nothing in a review is left out. A link whose address those rules do not allow, and every image, SHALL show as its text followed by its address. A page refresh caused by a project event SHALL keep an opened review open.

### Requirement: Code reviews do not slow the detail page
Opening the detail page of a change request with 100 reviews, each with a report of 1,048,576 bytes and 200 findings, SHALL take at most 200 ms longer than with none, each the median of 5 loads on the isolated server the verify skill launches. Whatever a review holds, its findings and whole report SHALL be readable within 2 seconds of a member opening it. The descriptions and suggested fixes of all findings together, and the report, SHALL each show as plain text, with a note that says so, when they have more than 100,000 lines, when formatting them fails, or when it takes longer than the limit. The limit SHALL be 1,500 ms for a review whose descriptions, suggested fixes and report hold at most 20,000 bytes together, and 500 ms for a larger one. The page SHALL keep answering clicks and showing new reviews within 2 seconds meanwhile.
