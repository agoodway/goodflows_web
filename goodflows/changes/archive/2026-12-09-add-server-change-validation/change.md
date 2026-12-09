---
format: goodflows-change/1
id: add-server-change-validation
status: archived
size: project
door: one_way
capabilities: [stored-changes, specs-snapshots, project-events, stored-changes-dashboard]
depends_on: [add-change-states]
goals:
  - {id: G1, text: "The server is the one place a goodflows change is validated"}
  - {id: G2, text: "No move a person makes from Backlog to Ready for human, no approval and no archive push passes without validation against the project's current specs"}
non_goals:
  - {id: N1, text: "The CLI calling the server to validate, uploading specs, or dropping its own validator; changes 5 to 7 in agoodway/goodflows do that"}
  - {id: N2, text: "Writing from the dashboard; add-change-board-and-editing adds the editor"}
anti_goals:
  - {id: A1, text: "A gate passing a change on a stored result that may be stale"}
  - {id: A2, text: "A validator failure losing a push"}
  - {id: A3, text: "A gate passing a change it could not check"}
decisions:
  - id: D2
    question: Which rules does the server enforce?
    answer: "Exactly goodflows 0.15.0's goodflows change validate rules, with goodflows-change/2 in place of goodflows-change/1 and its status key, and depends_on resolved against stored changes (D6). Every 0.15.0 error is an error and every 0.15.0 warning a warning. The Rust tests' fixtures become the server's tests, so the two validators agree until the Rust one is deleted"
    by: user
    why: "Accepted recommendation (Q1): new rules would make the port impossible to check"
    rejected: ["add new rules while porting"]
  - id: D3
    question: Where do the durable specs come from?
    answer: "PUT /api/v1/projects/:project/specs with {commit, files} sets the project's one current snapshot, keeping older ones by commit; every validation runs against the current snapshot and records its commit; GET /api/v1/projects/:project/specs returns the current snapshot"
    by: user
    why: "Accepted recommendation (Q2): the default branch has one set of specs and a change is planned against it; per-push snapshots would make clients track commits a server-only proposal does not have"
    rejected: ["each push names the snapshot it was written against", "read specs through a git host integration"]
  - id: D5
    question: What happens when the project has no snapshot?
    answer: "Whenever validation would read durable specs (a change with any delta, or a covers entry naming a capability the change has no delta for), it gets one error saying to upload the project's specs, the delta-target and covers checks are skipped, and every other rule runs; a change that reads no durable spec validates normally"
    by: user
    why: "Accepted recommendation (Q4): treating every capability as new would let a wrong MODIFIED name pass silently"
    rejected: ["treat every capability as new"]
  - id: D6
    question: How does depends_on resolve on the server?
    answer: "Each id must be a stored change of the project that is not abandoned; anything else is an error, and so is a cycle. The deltas of every dependency, direct or through others, archived or not, are applied in dependency order from its latest version before this change's targets are checked, as D31 refines; a delta that does not apply is skipped, as 0.15.0 does"
    by: user
    why: "Accepted recommendation (Q5), with the archived case changed by the review: a dependency archived on the server is not in the snapshot until its branch merges and the specs are uploaded again, so skipping archived dependencies would fail its dependents at every gate"
    rejected: []
  - id: D7
    question: What result is stored?
    answer: "Each stored version gets validation: valid, errors and warnings as lists of {path, message}, specs_commit (the snapshot used, or null) and validated_at. Pushes return it; the change read, version reads and list rows carry valid. No per-rule codes"
    by: user
    why: "Accepted recommendation (Q6): the Rust validator has no rule codes to port"
    rejected: []
  - id: D8
    question: Can validation refuse a save?
    answer: "No, except the archive push, which D9 gates. Any other push is refused only by today's push checks; a validation error is stored with the version, including when the push moves the change from Ready for agent to Ready for human"
    by: user
    why: "Accepted recommendation (Q7): a Backlog draft can be saved half-written"
    rejected: []
  - id: D9
    question: How do the gates use validation?
    answer: "Moving from Backlog to Ready for human, the approving move to Ready for agent, and the archive push each validate the latest version again, against the current snapshot, at that moment. An invalid version is 409 with errors.error change_invalid and the errors, changing nothing. The fresh result replaces the version's stored one"
    by: user
    why: "Accepted recommendation (Q8): a stored result can go stale when the snapshot or a dependency changes"
    rejected: ["gate on the stored result"]
  - id: D10
    question: Can files be checked without storing them?
    answer: "POST /api/v1/projects/:project/changes/validate takes the files and artifacts a push takes, for a change id that may or may not exist, answers 200 with the result, stores nothing and records no event. It needs an sk_ key"
    by: user
    why: "Accepted recommendation (Q9): change 5's goodflows change validate and change 4's editor call it"
    rejected: []
  - id: D11
    question: What happens to stored results when the snapshot or a dependency changes?
    answer: "Nothing in the background. A stored result keeps its specs_commit; only the gates and a new push validate again"
    by: user
    why: "Accepted recommendation (Q10): re-validating every change on every upload costs a lot for a result the gates recompute"
    rejected: ["re-validate every change on each snapshot upload"]
  - id: D12
    question: What does the dashboard show?
    answer: "The detail page shows whether the opened version is valid, invalid or not validated, its errors and warnings as escaped text, and the snapshot commit; list rows show a valid, invalid or not validated mark"
    by: user
    why: "Accepted recommendation (Q11)"
    rejected: ["leave validation display to change 4"]
  - id: D13
    question: What limits apply to a snapshot?
    answer: "At most 500 spec files and 8 MiB of text, each path goodflows/specs/<capability>/spec.md with the existing capability segment rule, and a body of at most 16 MiB; otherwise 422 or 413, storing nothing. Older snapshots are kept 90 days; the current one is kept while current"
    by: user
    why: "Accepted recommendation (Q12): this repository's specs are about 8,000 lines in 26 files"
    rejected: []
  - id: D14
    question: How fast must validation be?
    answer: "A change at the push limits (100 files, 2 MiB) against a snapshot at its limits validates in under 2 s on the verify server; a typical change, add-change-states' files against this repository's specs both as of commit 5b5e2a6, in under 200 ms median of 5. Validation runs inside the push request"
    by: user
    why: "Accepted recommendation (Q13)"
    rejected: []
  - id: D15
    question: What if validation crashes or times out?
    answer: "Past 5 s, or on a crash, the push is still stored with validation {valid: false} and one error saying validation could not finish, and the server logs it. A gate whose validation cannot finish answers 503 with retry-after and changes nothing"
    by: user
    why: "Accepted recommendation (Q14): a validator bug must never lose an edit, and a gate must never pass a change it could not check"
    rejected: []
  - id: D16
    question: How do uploads and gates interleave?
    answer: "A gate uses the snapshot current when it starts and records its commit. Of two concurrent uploads, the one that finishes last is current. An upload never waits on or blocks pushes and moves, apart from the project event feed's commit-order lock, which every recorded event takes. Re-uploading the current snapshot's commit and bytes answers 200 and changes nothing; the same commit with different bytes replaces it"
    by: user
    why: "Accepted recommendation (Q15); tbrewer accepted the event feed lock exception while building (Q2): specs_uploaded is written in the upload's transaction, and every recorded event takes that lock"
    rejected: []
  - id: D17
    question: Who may upload and read specs?
    answer: "Any sk_ key of the account uploads and reads the snapshot; a pk_ key gets 403 on both; the validate route is sk_ only"
    by: user
    why: "Accepted recommendation (Q16): specs are repository content, like change files"
    rejected: []
  - id: D18
    question: Which events are recorded?
    answer: "An upload that changes the current snapshot records specs_uploaded with commit and the file count. Validation records no event; change_pushed gains valid"
    by: user
    why: "Accepted recommendation (Q17)"
    rejected: []
  - id: D19
    question: What about versions stored before this change?
    answer: "validation null, meaning not validated, with no backfill; list rows show them as not validated; the gates validate them like any version"
    by: user
    why: "Accepted recommendation (Q18)"
    rejected: ["backfill results"]
  - id: D20
    question: Where does change_invalid fall among a move's and an archive push's other refusals?
    answer: "Last: after every check add-change-states orders for a move (D41 there) and for a push (D28 there), so a refusal that needs no validation is never hidden behind one that does"
    by: agent
    why: "Validation is the most expensive check and the only one that depends on the snapshot"
    rejected: ["validate first"]
  - id: D21
    question: What path does an error carry when it is about no single file?
    answer: "path null for an error or warning about no single file, as for the missing snapshot error of D5, the could-not-finish error of D15 and 0.15.0's too-many-requirements warning; otherwise the file's path within the change, such as specs/stored-changes/spec.md"
    by: agent
    why: "D7 keys errors by file within the change, and these errors belong to none"
    rejected: ["a made-up path such as goodflows/specs"]
  - id: D23
    question: Which of the 0.15.0 rules can a push already refuse, and what about them?
    answer: "The port matches 0.15.0 on every change that passes the push checks; 0.15.0's artifact folder case clash becomes a validation error built from the declarations"
    by: agent
    why: "Found in review: today's Push.validate already checks these, and 0.15.0's check() reads verification.md only for its format"
    rejected: []
  - id: D24
    question: Does withdrawing an approval need validation?
    answer: "No. Only a move from Backlog to Ready for human is gated; a move from Ready for agent back to Ready for human, and the move a push makes, are not"
    by: agent
    why: "Gating the withdrawal would leave a change approved on content that no longer validates, against A1 and A3"
    rejected: ["gate every move into Ready for human"]
  - id: D25
    question: How is the validate route's body checked, and what if it crashes?
    answer: "Exactly files and optional artifacts; any other key is 422. Only the push's 400, 413, 415 and 422 checks apply, never 404, change_locked or change_archived. Artifacts are checked against their declared path and SHA-256 whether or not their bytes are stored. A crash or timeout is 503 with retry-after"
    by: agent
    why: "Found in review: the route checks files, not a change's state, and must work before a change exists"
    rejected: []
  - id: D26
    question: How many errors and warnings are stored?
    answer: "At most 200 of each, in 0.15.0's order, with errors_total and warnings_total giving the full counts"
    by: agent
    why: "0.15.0 reports one error per placeholder line, so a 2 MiB push could store hundreds of thousands into every read and 409"
    rejected: []
  - id: D27
    question: What happens to snapshots when their project is deleted, and what may a snapshot file hold?
    answer: "Snapshots never block a project delete and are deleted with it. An upload with a spec file that has no ## Requirements heading is 422, so no validation reports an error on a snapshot file"
    by: agent
    why: "Like cache entries and policy versions; and an error on a file outside the change would have no path in it"
    rejected: []
  - id: D28
    question: What fixture does the agreement check use?
    answer: "D14's fixture. The expected 0.15.0 results for its broken copies are listed in qa-scenarios.md, recorded with goodflows 0.15.0, so verifying needs no 0.15.0 binary"
    by: agent
    why: "Found in review: once add-change-states is archived, its files no longer validate against the merged specs, and the orb installs only the latest goodflows release"
    rejected: ["validate against the specs at the commit under test"]
  - id: D29
    question: When is a push with missing artifacts validated?
    answer: "At commit, when the version is stored, against the snapshot current then; the 202 carries no result. For an archive push, change_invalid at commit ends the pending push like the other 409s, and a 503 leaves it committable"
    by: agent
    why: "add-change-states re-checks a pending push at commit, and a result must describe the snapshot when the version was stored"
    rejected: ["validate when the push arrives"]
  - id: D30
    question: Does validation hold the change's locks, and how many run at once?
    answer: "Validation runs outside the change's and the project's locks. A gate then takes the lock and, when the latest version changed meanwhile, answers 409 version_conflict without moving. A push stores its own result as computed. At most as many validations as the server has schedulers run at once; one that cannot start within its 5 s budget counts as could not finish (D15). One account holds at most half of those slots, and at least 1; a validation whose account holds that many waits for a slot, and counts as could not finish when it cannot start within its 5 s budget or when its account already has as many validations waiting as it may hold"
    by: user
    why: "A 5 s validation inside the locks would stall change request opens and artifact commits; re-checking the version under the lock keeps A3. tbrewer added the per-account cap while building (Q5): one account flooding the validate route starved every other account into could not finish and 503. tbrewer confirmed the waiting wording while building: an immediate refusal failed a team's second concurrent push on a small node, and an unbounded wait let one account fill the queue"
    rejected: ["validate inside the push transaction"]
  - id: D31
    question: Which dependencies count, and when does an archived one count as in the snapshot?
    answer: "The not-abandoned rule applies to every dependency, direct or through others; a dependency with no version is an error. A dependency whose archive push came before the current snapshot was uploaded is taken to be in the snapshot and its deltas are not applied; every other dependency's deltas are applied from its latest version"
    by: agent
    why: "Re-applying an old MODIFIED from a dependency already merged would overwrite newer snapshot text; an archive newer than the snapshot is not merged into it yet"
    rejected: ["apply every dependency's deltas whatever their age"]
  - id: D32
    question: What does change_invalid carry, and where do line numbers go?
    answer: "The 409 body is errors: {error: change_invalid, detail, validation}, with validation the full result. A line number stays in the message, as 0.15.0 writes it; path is only the file"
    by: agent
    why: "The editor and the CLI need the whole result from one response, and the existing 409s use errors: {error, detail}"
    rejected: []
  - id: D33
    question: How does a change in In progress get archived when a later specs upload breaks it?
    answer: "The archive gate passes a version that validates against either the current snapshot or the snapshot the approving move validated it against. That approval snapshot is kept, past the 90 days, while any change whose standing approval used it is in Ready for agent, In progress or In review, or in Done with a latest version that is not archived"
    by: user
    why: "Accepted recommendation (Q20); tbrewer widened the kept states while building, after drive-change-state-from-change-requests let an approval stand in Ready for agent and in Done before the archive push. Otherwise the archive push, which must carry the approved qa-scenarios.md and cannot be replaced by a locked ordinary push, could never pass"
    rejected: ["let a person move a change from In progress back to Ready for human"]
  - id: D34
    question: How do depends_on ids archived only in git resolve?
    answer: "PUT /specs also takes archived, the list of change ids under goodflows/changes/archive/ (0 to 10,000 ids, each under the change id rule). An id that names no stored change but is in the current snapshot's archived list counts as an archived dependency already in the snapshot; a stored change of that id takes precedence. GET /specs returns archived, and an identical re-upload compares it too"
    by: user
    why: "Accepted recommendation (Q21): matches 0.15.0, which accepts ids archived in the repository, without making unknown ids a warning"
    rejected: ["make an unknown depends_on id a warning"]
  - id: D35
    question: Does a move to the state the change is already in validate?
    answer: "No. It moves nothing and records nothing, so it answers 200 as add-change-states' D41 orders, without validating, even when the specs changed since the approval"
    by: agent
    why: "Found while building: the gates validate moves, and a retry of an approving move with the same version is not a move. Validating it would turn a harmless retry into a 409 that changes nothing"
    rejected: ["validate a retry and answer change_invalid"]
  - id: D36
    question: What does the detail page show for a list cut to 200, a finding with no path, and a version validated with no snapshot?
    answer: "The stored errors and warnings, and the full count of each when the server stored fewer than it found. A finding with a null path reads as about no single file. A null specs_commit reads as no specs uploaded"
    by: agent
    why: "Found while building: D26 stores at most 200 of each, and D21 and D5 store a null path and a null specs_commit, so the page cannot show every finding of a long list or a path and a commit for these"
    rejected: []
  - id: D37
    question: Which result does an archive push store when only the approval snapshot passes it?
    answer: "The result against the approval snapshot, with that snapshot's specs_commit and valid true, not the failing result against the current snapshot"
    by: user
    why: "Confirmed by tbrewer (Q6). Found while building: D33 lets the archive gate pass on the approval snapshot, but the requirement did not say which of the two results the stored version keeps. The passing result is the one the gate used, so the stored version reads valid"
    rejected: ["store the failing result against the current snapshot"]
  - id: D38
    question: What happens to a change approved before this server validated changes, when its archive push needs specs no one has uploaded?
    answer: "Nothing special: its archive push is validated like any other and is refused with 409 change_invalid while its project has no specs snapshot. Every project's specs are uploaded with PUT /specs right after this change deploys, before any archive push"
    by: user
    why: "Accepted recommendation (Q3): exempting those changes would let a gate pass a change it could not check (A3)"
    rejected: ["let the archive gate pass a change with no approval snapshot whose only error is the missing snapshot"]
  - id: D39
    question: What does an archive push do when the change's approval snapshot changes while it is being validated?
    answer: "It is validated again against the change and the specs snapshot current then, at most 3 runs in all; one still not settled counts as a gate whose validation cannot finish (503 with retry-after)"
    by: user
    why: "Accepted recommendation (Q7): the fallback to the approval snapshot must use the approval that stands when the gate takes effect, and a bounded retry cannot loop"
    rejected: ["answer 409 change_invalid on a snapshot read before the approval changed"]
  - id: D40
    question: Does this change's copy of the event types keep the types add-releases-and-deployments added?
    answer: "Yes: release_published and deployment_status_changed stay in the event type list and the null-number list, with specs_uploaded added beside them"
    by: user
    why: "Accepted recommendation (Q1): this delta was written before add-releases-and-deployments merged, and archiving it as written would drop two types the server still records"
    rejected: []
  - id: D41
    question: Are the start move and the moves a change request makes gated?
    answer: "No. The start move from Ready for agent to In progress and every move a change request makes, including one back to Ready for agent, are not validated"
    by: agent
    why: "Found while building: drive-change-state-from-change-requests added these moves after this delta was written. None of them approves anything, so G2 does not ask for them to be gated, and a change request closing a change back into Ready for agent could otherwise be read as the approving move"
    rejected: ["gate the moves a change request makes"]
  - id: D42
    question: Does this change's copy of the feed requirement keep the fields drive-change-state-from-change-requests added?
    answer: "Yes: change_state_changed keeps change_request_number and verdict_state, and a move whose cause is change_request keeps a null actor, with valid and specs_uploaded added beside them"
    by: user
    why: "Accepted recommendation while building: this delta predates drive-change-state-from-change-requests, and archiving it as written would drop fields the server still records"
    rejected: []
  - id: D43
    question: Do this change's copies of the requirements add-change-work-fields rewrote keep that change's text?
    answer: "Yes: each of the 8 MODIFIED requirements add-change-work-fields edited (Events have a fixed shape, the feed, the OpenAPI event list, the list row, the detail page, the changes list, reading a change, key access) starts from that change's durable text, and adds only this change's validation parts: valid, validation, specs_uploaded, the validity display and the pk_ validation 403"
    by: user
    why: "Accepted recommendation while building: this delta predates add-change-work-fields, and archiving it as written would drop assignee, priority, tags, rank, filters, sorts and the change_updated and tag events the server still has"
    rejected: []
links:
  threads: ["https://ampcode.com/threads/T-01a247d3-57a7-72de-aed3-6517c67221e3"]
left_to_builder:
  - "How snapshots and results are stored, as long as a version's stored result reads back exactly and old snapshots go after 90 days"
  - "How the port is organized and which Rust fixtures are ported, as long as every rule of 0.15.0 is covered by at least one ported fixture"
  - "Dashboard layout of the validity mark, the errors and warnings"
  - "How the new routes and fields are described in the OpenAPI document, under the rule that every route is described with every status it returns"
  - "Wording of every error a person reads, including the validator's messages, with the bar that each names the file or input at fault and what to do next"
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test, and that the validator crash and timeout paths, the gates' 503 and the archive push gate, which no Must scenario drives, each fail an automated test when broken"
---

## Why

tbrewer wants the server to be the source of truth for goodflows changes. Changes are now planned and edited on the server, so the server has to check them, and it has to refuse to approve a change that does not pass.

## Context

`goodflows change validate` lives only in the CLI (`check()` in `src/change_requests/changes.rs` of agoodway/goodflows, goodflows 0.15.0). It reads a change from disk, checks it against `goodflows/specs/`, and resolves `depends_on` against the changes under `goodflows/changes/` and `goodflows/changes/archive/`. The server today checks only what a push relies on: paths, sizes, that the `change.md` front matter parses with its format and id, the `qa-scenarios.md` header, artifact declarations, and each `qa-scenarios.md` citation against the declared artifacts.

This change depends on `add-change-states`, which adds `goodflows-change/2`, the moves to Ready for human and Ready for agent, and the archive push that this change gates.

## Approaches

- **A, picked:** port the validator to the server. One copy once the CLI asks the server; a one-time port, checked by the Rust fixtures.
- **B:** move the Rust validator into a shared crate and call it as a native extension. One copy and offline validation, but a Rust toolchain and a private cross-repository dependency in the server build, and native-code crash risk.
- **C:** run the goodflows binary on the server in a temporary directory. Cheapest, but a process per save, a pinned CLI in the server image, and the server bound to the CLI's output.
