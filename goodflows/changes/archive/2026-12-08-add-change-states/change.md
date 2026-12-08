---
format: goodflows-change/1
id: add-change-states
status: archived
size: project
door: one_way
capabilities: [stored-changes, change-artifacts, qa-scenario-sets, project-events, stored-changes-dashboard, change-request-dashboard]
depends_on: []
goals:
  - {id: G1, text: "The server owns each stored change's state, from Backlog to Done, and a person or agent moves it there"}
  - {id: G2, text: "Moving a change into Ready for agent is the approval, and an intent set built from that approved version needs no second approval"}
  - {id: G3, text: "No content edit is lost to a concurrent edit, and none slips past an approval"}
non_goals:
  - {id: N1, text: "Moving a change into or out of In progress, In review or Done; change 3 (drive-change-state-from-change-requests) automates those from change requests"}
  - {id: N2, text: "Assignee, priority, labels and board order; add-change-work-fields adds them"}
  - {id: N3, text: "Validating a change on the server; add-server-change-validation adds it"}
  - {id: N4, text: "Any dashboard action that writes: creating, editing, moving or approving a change from the browser; add-change-board-and-editing adds them"}
  - {id: N5, text: "The goodflows CLI and the gf-* skills, which live in agoodway/goodflows"}
anti_goals:
  - {id: A1, text: "An approval standing on a version other than the one the mover named"}
  - {id: A2, text: "A push accepted on top of a version its writer never saw"}
  - {id: A3, text: "An intent set approved from bytes no approval covers"}
decisions:
  - id: D1
    question: How is a change created, and where do pushes go?
    answer: "POST /api/v1/projects/:project/changes with {id, title} creates a change in Backlog with no content version. Pushes move to POST /changes/:change_id/versions. A push to an id that was never created is 404, and the id in change.md must equal the id in the URL (422 otherwise). Ids keep today's rule and stay unique per project, abandoned changes included"
    by: user
    why: "Accepted recommendation (Q1): one route that both creates and pushes lets a typo in an id silently create a new item on the board"
    rejected: ["a push to an unknown id creates the change"]
  - id: D2
    question: How does a push say which version it was written against?
    answer: "Every push sends base_version: the latest version number the writer started from, or 0 for a change with no version yet. A base that is not the latest is 409 with errors.error version_conflict and the latest version's number, files and artifacts. A push whose bytes equal the latest version answers 200 duplicate whatever its base"
    by: user
    why: "Accepted recommendation (Q2): the server is the authority, so last-push-wins would silently drop someone's edit; a retried push stays harmless"
    rejected: ["last push wins, as in the mirror model"]
  - id: D3
    question: Which moves may a person make?
    answer: "Backlog and Ready for human move to each other. Ready for agent moves back to Backlog or Ready for human. Ready for agent is entered only by the approving move of D4, from Backlog or Ready for human. Ready for human needs at least one content version. Abandon from Backlog, Ready for human or Ready for agent; restore takes an abandoned change to Backlog. No one moves a change into or out of In progress, In review or Done. Moves are made with POST /changes/:change_id/state and {to}"
    by: user
    why: "Accepted recommendation (Q3), and the board columns tbrewer named, with Backlog as the default state"
    rejected: []
  - id: D4
    question: What is the approval?
    answer: "Moving the change into Ready for agent. The move names a version, which must be the latest (409 version_conflict otherwise), and sets the change's approved_version to it. approved_version stays set through In progress, In review and Done, and is cleared only by a move back to Backlog, Ready for human or Abandoned and by the push of D6. There is no separate approval record, approvals route or request-changes decision; sending a change back is a move to Backlog or Ready for human"
    by: user
    why: "tbrewer: \"ready for agent is the approval\"; the version guards against approving a version pushed a moment earlier that the mover never saw (Q21)"
    rejected: ["a separate approvals table and route with approve and request_changes"]
  - id: D5
    question: Who may make the approving move?
    answer: "The project's current scenarios.approver applied to the key's membership: any allows any member, admin allows owners and admins, other_member allows anyone but the member who pushed the version being approved. A refused key gets 403 and nothing is recorded. Every other move is open to any sk_ key of the account"
    by: user
    why: "Accepted recommendation (Q5, Q22): the pusher plays the part the change request opener plays for intent sets"
    rejected: []
  - id: D6
    question: What does a push to a change in Ready for agent do?
    answer: "It stores the version and moves the change to Ready for human in the same transaction, clearing approved_version. A push in Backlog or Ready for human leaves the state as it is"
    by: user
    why: "tbrewer: \"editing in ready for agent puts it back in ready for human\"; R4: an edit in an earlier state keeps the change there"
    rejected: ["any edit keeps the state", "an edit after approval sends the change to Backlog"]
  - id: D7
    question: Which states refuse content pushes?
    answer: "In progress, In review, Done and Abandoned refuse every push with 409 and errors.error change_locked naming the state, except the archive push of D8"
    by: user
    why: "R4: edits are blocked once in progress. Accepted recommendation (Q7): Abandoned too, so a change is restored before it is edited"
    rejected: ["Abandoned changes accept pushes"]
  - id: D8
    question: How does a build store the archived change through the lock?
    answer: "A push with \"archive\": true is accepted only while the change is In progress or In review, must carry verification.md, and must carry a qa-scenarios.md byte-equal to the approved version's. Other files may differ. It does not change the state. After it, the change's content is frozen and every later push is 409 change_archived"
    by: user
    why: "tbrewer: \"archive push is allowed through the lock\". Accepted recommendation (Q8): matching qa-scenarios.md keeps the intent set approved, and Done comes from the merge in change 3"
    rejected: []
  - id: D9
    question: What happens to status in change.md?
    answer: "The server accepts only format goodflows-change/2, which is goodflows-change/1 without status. A goodflows-change/1 file, or a status key, is 422"
    by: user
    why: "R1 and accepted recommendation (Q9): the server's state is the status, so a status in the file can only disagree with it; no skill pushes today, so refusing /1 strands nothing"
    rejected: ["accept both formats"]
  - id: D10
    question: Which bytes may approve an intent set from the change?
    answer: "An intent upload with approval change is approved only when its content equals byte for byte the qa-scenarios.md of the change's approved_version or of its archived version (D8 makes them equal)"
    by: user
    why: "Accepted recommendation (Q10, Q25a): approval follows the bytes the person approved"
    rejected: []
  - id: D11
    question: What state do changes stored before this change get?
    answer: "Latest status proposed becomes Backlog, approved becomes Ready for human (there is no move to carry over as approval), archived becomes Done with that version marked archived. The title starts as the id. approved_version starts null. Nothing is deleted"
    by: user
    why: "Accepted recommendation (Q11): the server holds real stored changes even though the project is greenfield"
    rejected: []
  - id: D12
    question: What does the dashboard show in this change?
    answer: "The Changes list filter becomes Open (Backlog through In review, the default), Done, Abandoned and All. The overview card counts Backlog, Ready for human and Ready for agent. List rows show state and title. The detail page shows state, title and the standing approval (version, mover, time), and History marks each version approved or archived. Nothing on these pages writes"
    by: user
    why: "Accepted recommendations (Q12, Q20)"
    rejected: ["Approve and Request changes buttons in this change"]
  - id: D13
    question: Which response fields replace status?
    answer: "status leaves every response. The change read and list rows gain state, title and approved_version (null when no approval stands). Versions, listed and read one by one, gain archived (true only on the archive push's version) and approved (true when the version is the change's approved_version). The single-version read's latest_status becomes the change's state"
    by: user
    why: "Accepted recommendation (Q13)"
    rejected: []
  - id: D14
    question: How is the list filtered?
    answer: "GET /changes takes state, one or more comma-separated states. status, and an unknown state, are 422"
    by: user
    why: "Accepted recommendation (Q14)"
    rejected: []
  - id: D15
    question: What may a pk_ key see?
    answer: "List rows with state and title, as other list fields today. The move history is 403 for a pk_ key whether or not the id exists, as change reads are"
    by: user
    why: "Accepted recommendation (Q15)"
    rejected: []
  - id: D16
    question: How are pending artifact pushes treated?
    answer: "The base version, the lock and the archive rules are checked when the push arrives and again at commit. A commit that fails one gets the same 409 (version_conflict, change_locked, change_archived) and ends the pending push"
    by: user
    why: "Accepted recommendation (Q16), as change_archived already ends a pending push"
    rejected: []
  - id: D17
    question: How do concurrent writes to one change interleave?
    answer: "Creates, pushes, commits, moves, deletes and change request opens of one id run one at a time. An approving move of version N that commits after version N+1 is 409 version_conflict. A push that commits after an approving move sends the change to Ready for human. No interleaving loses a version or leaves approved_version on a version other than the one its move named"
    by: user
    why: "Accepted recommendation (Q17)"
    rejected: []
  - id: D18
    question: What does delete do now?
    answer: "Unchanged: allowed in any state while no change request has ever linked the change, otherwise 409. It removes the change's move history with it"
    by: user
    why: "Accepted recommendation (Q18): abandon is the soft way out"
    rejected: []
  - id: D19
    question: Which events are recorded?
    answer: "change_created with change_id and title; change_state_changed with change_id, from, to, cause and version; change_pushed gains archived. Each has number null and the acting key and its membership as actor, and is selectable in webhook types as every feed type is"
    by: user
    why: "Accepted recommendation (Q19), without the approval event dropped with D4"
    rejected: ["a change_approval_recorded event"]
  - id: D20
    question: Can a move carry a note, and what are the text limits?
    answer: "Any move may carry an optional note of 1 to 4,000 characters without U+0000. A title is 1 to 200 characters after trimming, with no control characters. The dashboard shows both as escaped plain text"
    by: user
    why: "Accepted recommendation (Q23): \"sending it back because...\" stays possible without a request-changes action"
    rejected: []
  - id: D21
    question: How is the move history read?
    answer: "GET /changes/:change_id/transitions lists moves newest first, paged with limit, cursor and next_cursor like the versions list. Each entry has from, to, cause, version, note, member, key and time"
    by: user
    why: "Accepted recommendation (Q24): without it nobody can see who approved a change"
    rejected: []
  - id: D22
    question: Who is credited with an intent set approved from the change?
    answer: "The membership and key that made the approving move, with channel change and a link to the change and the approved version. Not the pusher or the uploader"
    by: user
    why: "Accepted recommendation (Q25b): fixes the mirror model's pusher-stands-in-for-approver weakness"
    rejected: ["the pusher of the matching version"]
  - id: D23
    question: What if the mover can no longer approve when the set is uploaded?
    answer: "The change keeps its state. The intent set is checked against the project's scenarios.approver at upload time: when the mover's membership fails it, was deleted, or the key was revoked or expired, nothing is recorded and the reason is approver_forbidden"
    by: user
    why: "Accepted recommendation (Q25c), today's rule"
    rejected: ["trust the move unconditionally"]
  - id: D24
    question: What do retries do?
    answer: "Creating an existing id is 409 change_exists with that change's state and title. A move to the state the change is already in, with the same version for Ready for agent, answers 200 and records nothing"
    by: user
    why: "Accepted recommendation (Q22 of round 3, Q26)"
    rejected: []
  - id: D25
    question: How do the new errors identify themselves?
    answer: "Each new 409 and 422 carries errors.error: version_conflict, change_locked, change_exists, transition_not_allowed (naming the from and to states), archive_not_allowed (naming the state); a move the approver policy refuses is 403 with errors.error approver_forbidden"
    by: user
    why: "Accepted recommendation (Q26); archive_not_allowed was added by D30"
    rejected: []
  - id: D26
    question: How fast must the filtered list be?
    answer: "Listing 50 rows with a state filter from a project with 10,000 changes takes under 100 ms, measured as the API's median response time over 5 calls on the isolated server the verify skill launches. The automated test checks that the query uses an index instead of timing it"
    by: user
    why: "Accepted recommendation (Q26, Q29): a wall-clock check inside CI tests would be flaky, and the CI database is not where scenario 15 measures"
    rejected: []
  - id: D27
    question: Is an agent's move marked as an agent's?
    answer: "No new field. An agent moves a change, including the approving move, with the user's key on the user's behalf; the move is credited to the key and its membership, and the agent explains itself in the note. Under other_member it cannot approve a version that member pushed"
    by: user
    why: "tbrewer: \"an agent can approve on behalf of the user\"; accepted recommendation (Q27)"
    rejected: ["an agent flag on moves"]
  - id: D28
    question: In what order are a push's checks applied?
    answer: "413, 415 and 400 on the request; 404 for an id never created; 422 on the body, including a missing verification.md on an archive push; a push identical to the latest version, counting its archive flag, answers 200 duplicate; a change with an archived version answers 409 change_archived; the lock (change_locked) or, for an archive push, archive_not_allowed; a stale base answers 409 version_conflict; last, for an archive push, 422 when its qa-scenarios.md differs from the approved version's"
    by: agent
    why: "Duplicate first keeps a retried push harmless in every state, as today's code checks duplicates before the archived check; the lock before the base tells a writer the change cannot take edits at all before telling it to merge"
    rejected: ["version_conflict before the lock"]
  - id: D29
    question: Which causes does a move record in this change?
    answer: "person for a move made through the state route, push for the move a push makes in Ready for agent. Creation is recorded as a move from null to backlog with cause person. The archive push moves no state and records no move. Changes stored before this change get no backfilled moves"
    by: agent
    why: "D8 says the archive push does not change the state, so an archive cause would describe no move; change 3 adds change_request"
    rejected: ["an archive cause"]
  - id: D30
    question: How is an archive push refused outside In progress and In review?
    answer: "409 with errors.error archive_not_allowed naming the state. An archive push missing verification.md, or whose qa-scenarios.md differs from the approved version's, is 422 on that file"
    by: agent
    why: "change_locked would say the reverse of the truth in Backlog, where ordinary pushes are allowed"
    rejected: ["409 change_locked", "transition_not_allowed"]
  - id: D31
    question: Where does a change with no version sort, and what does it show?
    answer: "Lists order a change with no version by its creation time where others use their latest push time. Its detail page shows the id, title and state and says it has no content yet"
    by: agent
    why: "D1 creates changes with no content, and today's ordering and detail page assume a version"
    rejected: ["leave contentless changes out of lists"]
  - id: D32
    question: What about an archived change with no approving move, as D11 leaves migrated ones?
    answer: "An intent upload matching its archived version's qa-scenarios.md records nothing, with reason no_approved_change_version, since no move can be credited"
    by: agent
    why: "D22 credits the mover, and D11 records no move for migrated changes"
    rejected: ["credit the pusher of the archived version"]
  - id: D33
    question: What does scenarios.approver other_member compare when an intent set is approved from the change?
    answer: "The mover's membership against the membership that pushed the approved version, as D5 does for the move, not against the change request's opener"
    by: agent
    why: "D27 lets an agent open the change request with the same user's key that approved, so comparing with the opener would refuse every change approval under other_member and defeat G2; D5 already settled what other_member means for a change"
    rejected: ["compare with the change request's opener, as for manual approvals"]
  - id: D34
    question: What happens to pending artifact pushes that exist when the migration runs?
    answer: "The migration ends every pending push not yet committed; a later commit of one answers 404 like any ended push, and the writer pushes again. A push already committed keeps answering a repeated commit as it did"
    by: agent
    why: "Their bodies hold a goodflows-change/1 change.md and no base_version, which the new checks refuse, and they expire within the cache reservation TTL anyway"
    rejected: ["commit them under the old rules"]
  - id: D35
    question: What happens to goodflows CLI 0.15.0's change list, show, versions and pull?
    answer: "They break until the CLI change (sync-changes-with-server) ships: responses no longer carry status or latest_status, and ?status= is 422. No compatibility field is kept"
    by: agent
    why: "tbrewer: greenfield, rip the bandaid; keeping status would keep the field this change removes"
    rejected: ["keep status as a deprecated field"]
  - id: D36
    question: Does withdrawing an approval undo intent-set decisions already recorded from it?
    answer: "No. A decision recorded on a digest stays; withdrawing the approval only stops new uploads from being approved from it"
    by: agent
    why: "A recorded decision covers the bytes approved when it was recorded, and a person can still reject the set on its change request"
    rejected: ["revoke the recorded decisions"]
  - id: D37
    question: Can a version without qa-scenarios.md be approved?
    answer: "No. The approving move is 422 naming qa-scenarios.md when the version has none"
    by: agent
    why: "D8's archive push must match the approved version's qa-scenarios.md, so such an approval could never be archived"
    rejected: []
  - id: D38
    question: Is a title stored as sent, and can it change?
    answer: "It is stored trimmed. No route in this change renames a change; renaming comes with the work fields or the editor"
    by: agent
    why: "D1 creates with a title and D20 bounds it after trimming; renaming belongs to the field-editing changes"
    rejected: []
  - id: D39
    question: What does the empty Changes page tell users now?
    answer: "That a change is created through the API (POST /changes) and then pushed, with no goodflows release named, since no released CLI can create a change yet"
    by: agent
    why: "D1 makes create a step before any push, and the old text points at a CLI that cannot do it"
    rejected: []
  - id: D41
    question: In what order is a move decided, and what does it answer?
    answer: "404 for an unknown id; 422 on the body (an unknown to, a malformed note, a move to ready_for_agent without version); 409 transition_not_allowed for a move this change does not allow, including any into or out of in_progress, in_review or done, even to the same state; 200 recording nothing for a move to the state the change is in, with the same version as approved_version for ready_for_agent; 403 approver_forbidden for an approving move the policy refuses; 409 version_conflict when version is given and is not the latest; 422 when an approving move's version has no qa-scenarios.md. version is optional on moves to backlog, ready_for_human and abandoned and checked the same way when given. A move answers 200 with the change's state, title and approved_version"
    by: agent
    why: "D24 needs a retry to answer 200 before the approver check, so a retry after someone else's approval does not look refused; checks that need no change state come first, as D28 orders a push"
    rejected: ["approver check before the retry check"]
  - id: D42
    question: Does a push tell the writer what it did to the change's state?
    answer: "Yes. Every push response, duplicate and committed pending push included, carries the change's state and approved_version after the push"
    by: agent
    why: "D6 can un-approve a change on push, and the writer must see that without a second read"
    rejected: []
  - id: D43
    question: What do responses give for a change with no version?
    answer: "Its version fields are null in list rows and reads alike. A push with a base other than 0 to such a change is 409 version_conflict with latest version 0 and no files or artifacts"
    by: agent
    why: "One shape for clients and the OpenAPI document"
    rejected: ["leave the version fields out of the read"]
  - id: D44
    question: What does other_member do when the pusher's membership was deleted, and whose membership must still exist for an intent set?
    answer: "A deleted pusher is not the mover, so other_member allows the move and the intent set. For the intent set, the mover's membership must still exist and the mover's key must be neither revoked nor expired"
    by: agent
    why: "D22 and D23 make the mover the one credited and checked; a deleted pusher cannot be the mover"
    rejected: ["refuse when the pusher is gone, as today's code does for a nil pusher"]
  - id: D45
    question: What does a repeated intent upload report once its digest was approved from the change?
    answer: "When the digest's latest decision is a change approval of this change, the upload records nothing and reports recorded true, after the rejection check and before any other, whether or not an approval of the change still stands"
    by: agent
    why: "D36 keeps that decision, so reporting recorded false would make a build stop on a set that is approved"
    rejected: ["report no_approved_change_version after the approval was withdrawn"]
  - id: D46
    question: Who adds the verify skill launch mode scenario 13 needs?
    answer: "This change: the verify-goodflows skill gains a way to keep a run database from a launch at one commit and launch another commit on it after migrating"
    by: agent
    why: "Scenario 13 is the only Must for the migration, the skill lives in this repository, and no other change owns it"
    rejected: ["demote scenario 13 to Should"]
  - id: D47
    question: What does a commit of a pending archive push answer when its qa-scenarios.md no longer equals the approved version's?
    answer: "422 on files.qa-scenarios.md, as the same push answers when it arrives, storing nothing; the pending push stays pending, as a commit refused for missing uploads does"
    by: agent
    why: "Found while building: D16 lists only the 409s that end a pending push, and D30 makes this check a 422 on the file, so the requirement was silent on what the commit does when the approval changed between push and commit"
    rejected: ["end the pending push with the 422"]
  - id: D48
    question: For an intent set approved from an archived version, whose push does other_member compare the mover with?
    answer: "The membership that pushed the version the approving move named, as for the move itself, not the membership that made the archive push"
    by: agent
    why: "Found while building: in the archived-version path the requirement's \"approved version\" read as the archive push's version, whose pusher is usually the build's key, often the mover's own under D27, so other_member would refuse every such approval and defeat G2; D5 and D33 compare with the pusher of the version being approved"
    rejected: ["compare with the archive push's pusher"]
  - id: D49
    question: Which move bodies are malformed?
    answer: "A move body is exactly to, an optional version that is a positive integer, and an optional note. Any other key, a null version or note, or a version of 0 is 422 on the body"
    by: user
    why: "Confirmed by tbrewer (Q5): the move body is exactly to, an optional positive-integer version and an optional note"
    rejected: ["accept version 0 on a change with no version"]
  - id: D50
    question: Does the migration drop the old status columns?
    answer: "The migration keeps stored_changes.status and stored_change_versions.status, nullable and unused by the new code, and a later migration drops them"
    by: user
    why: "Accepted recommendation (Q1): Fly runs the migration while the old release serves, and a rollback must work on the migrated schema; dropping the columns now 500s every stored-change read on the old release"
    rejected: ["drop the status columns in this migration"]
  - id: D51
    question: Whom does the change request page name for an intent set approved with the change?
    answer: "The member who made the approving move (the move into Ready for agent), labelled \"moved to Ready for agent by\", not the member who pushed the version, with the change id and version; without a change id or version it still names the member who made the approving move"
    by: user
    why: "Accepted recommendation (Q2)"
    rejected: ["keep naming the member who pushed the version"]
  - id: D52
    question: What does a repeated commit of a committed pending push answer?
    answer: "That commit's status, version and replaced_version, carrying the change's current state and approved_version, and nothing new is stored; a commit after a resend that stored the version answers the same way"
    by: user
    why: "Accepted recommendation (Q3)"
    rejected: ["store the first answer's state and approved_version with the pending push and return them"]
links:
  threads: ["https://ampcode.com/threads/T-01a247d3-57a7-72de-aed3-6517c67221e3"]
left_to_builder:
  - "Table and column layout, the state values' storage and the indexes, as long as D26's bar holds and the filtered list query uses an index and the state values on the wire are backlog, ready_for_human, ready_for_agent, in_progress, in_review, done and abandoned"
  - "How the migration of D11 runs, as long as it changes no stored file bytes and every existing change reads back with its mapped state"
  - "Dashboard layout of the state, title, standing approval and History marks"
  - "How each new route is described in the OpenAPI document, under the existing rule that every stored-change route is described with every status it returns"
  - "How an open detail page notices its change was deleted and created again, as long as it then redirects as for a delete within the existing 2-second refresh bar"
  - "Wording of every error a person reads, with the bar that each names the input or state at fault and what to do next"
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test, including the accept paths in In progress and In review, which no route in this change reaches and change 3's scenarios drive end to end"
---

## Why

tbrewer wants goodflows changes to work as project-management items, with the server as the source of truth instead of a read-only mirror of the repo. This is the first change of the approved plan.

## Context

Today `GoodFlows.StoredChanges` stores each push as a new version (`stored_changes`, `stored_change_versions`), and the last push wins. A change's `status` (proposed, approved, archived) comes from `change.md`. An archived status freezes the change with `409 change_archived`. `GoodFlows.ScenarioSets` approves an intent set with `approval: "change"` from the newest approved or archived version whose `qa-scenarios.md` matches, credited to that version's pusher. The Changes list filters Active/Archived/All by status, and the overview card counts proposed and approved.

tbrewer chose to keep this as one change and accept the requirement count over 20.

## Approaches

- **A, picked:** the state, title and approved version live with the change itself, and a push and a move lock the same change, so a push cannot slip past a lock and an approval cannot land on a replaced version. It reshapes today's push code, tables and pages at once.
- **B:** a separate work-item row next to the content store. Every push would read and lock a second row, and a change could half-exist as content without an item or the reverse.
- **C:** state derived from a log of moves. Every list, filter and lock check would read the log.
