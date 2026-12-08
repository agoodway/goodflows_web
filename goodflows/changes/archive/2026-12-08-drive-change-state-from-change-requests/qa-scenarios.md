---
format: qa-scenarios/2
source: intent
change: "drive-change-state-from-change-requests"
specs: "404be2dc812b2ec8cc43e3db852a60b5fb5390bc"
review: null
scenarios:
  - id: 1
    name: "A change request opens only for an approved change"
    priority: must
    covers:
      - capability: "change-requests"
        requirement: "A change request links only an approved change"
        implied: true
      - capability: "change-requests"
        requirement: "Change request fields are validated"
        implied: true
  - id: 2
    name: "Start and the refused manual moves"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A person moves a change among the states before In progress"
        implied: true
  - id: 3
    name: "A change follows one change request through its verdicts to Done"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Every verdict rule is an agent's or a person's"
        implied: true
      - capability: "stored-changes"
        requirement: "A change's state follows its change requests"
        implied: true
      - capability: "stored-changes"
        requirement: "The state is set in the transaction that changes a change request"
        implied: true
      - capability: "stored-changes"
        requirement: "A move made by a change request is recorded"
        implied: true
      - capability: "stored-changes"
        requirement: "A change's moves can be read"
        implied: true
      - capability: "stored-changes"
        requirement: "A person moves a change among the states before In progress"
        implied: true
      - capability: "project-events"
        requirement: "Stored change pushes and deletes are recorded in the project feed"
        implied: true
  - id: 4
    name: "Closing and reopening a change request"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Every verdict rule is an agent's or a person's"
        implied: true
      - capability: "stored-changes"
        requirement: "A change's state follows its change requests"
        implied: true
      - capability: "change-requests"
        requirement: "A change request links only an approved change"
        implied: true
      - capability: "change-requests"
        requirement: "Change request states and transitions"
        implied: true
  - id: 5
    name: "Two change requests on one change"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A change's state follows its change requests"
        implied: true
      - capability: "stored-changes"
        requirement: "A move made by a change request is recorded"
        implied: true
      - capability: "change-requests"
        requirement: "A change request links only an approved change"
        implied: true
  - id: 6
    name: "Concurrent events leave the implied state"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Concurrent change request events leave the implied state"
        implied: true
      - capability: "stored-changes"
        requirement: "The state is set in the transaction that changes a change request"
        implied: true
  - id: 7
    name: "Archive pushes before and after Done"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "An archive push stores the build's final version"
        implied: true
      - capability: "stored-changes"
        requirement: "An archived change takes no further pushes"
        implied: true
      - capability: "stored-changes"
        requirement: "A push names the version it was written against"
        implied: true
      - capability: "stored-changes"
        requirement: "Concurrent pushes never lose a version"
        implied: true
---

# QA: drive-change-state-from-change-requests

Run these against the isolated server the verify-goodflows skill launches, with the `verify-cli` key from `cli.env` (the teammate, an admin of Acme Corp) unless a step names another key, in a project created for the run with the default review policy. "Approve" a change means: create it with `POST /changes`, push version 1 with a `goodflows-change/2` `change.md` the server accepts and a `qa-scenarios.md`, with no spec deltas and no `covers` entries, and move it to `ready_for_agent` with `version` 1. A change request is opened with `POST /api/v1/projects/<slug>/change-requests` and the `change_id` the step gives, for a branch of the scratch checkout the Change requests API feature describes, and driven with `goodflows cr push`, `cr claims`, `cr ready`, `cr answer` and `cr merged` with `-n <number>`. "Moves" means `GET /changes/<id>/transitions`. An intent set is uploaded with `POST /api/v1/projects/<slug>/change-requests/<number>/scenario-sets`, whose JSON body carries the file as `content` and, where a step says so, `"approval": "change"`.

## Scenarios

### 1. A change request opens only for an approved change (Must)

1. Open a change request with `change_id` `ghost`, which the project never created.
   - Expect: `404` with `errors.error` `change_not_found`; no change request exists.
2. Create `plan-me` and leave it in `backlog`, then open a change request with `change_id` `plan-me`.
   - Expect: `409` with `errors.error` `change_not_approved` naming `backlog`; no change request exists.
3. Push version 1 to `plan-me`, move it to `ready_for_human`, and open the change request again; then move it to `abandoned` and try once more.
   - Expect: `409` `change_not_approved` naming `ready_for_human`, then `abandoned`.
4. Open a change request with no `change_id`.
   - Expect: `201` with `number` 1, showing the refused creates used no number.
5. Restore `plan-me` to `backlog`, move it to `ready_for_agent` with `version` 1, and open a change request with `change_id` `plan-me` and `links` `{"tickets": ["GOO-291"]}`.
   - Expect: `201` with `number` 2, `state` `draft`, that `change_id` and those `links`.

### 2. Start and the refused manual moves (Must)

1. Create `start-me`, push version 1, move it to `ready_for_human`, then move it to `in_progress`.
   - Expect: `409` `transition_not_allowed` naming `ready_for_human` and `in_progress`; the state stays `ready_for_human`.
2. Move it to `ready_for_agent` with `version` 1, then to `in_progress` with note `claimed by build`.
   - Expect: `200` with `state` `in_progress` and `approved_version` 1; the newest move is `ready_for_agent`→`in_progress` with cause `person`, that note, and the teammate's membership and key.
3. Send the same start move again.
   - Expect: `200`; the moves list gains no entry.
4. Move it to `in_review`, then to `done`.
   - Expect: `409` with `errors.error` `state_derived` each time; the state stays `in_progress`.
5. Push a changed `change.md` with base 1.
   - Expect: `409` `change_locked` naming `in_progress`; no version 2 exists.
6. Move it to `abandoned`, then to `backlog`.
   - Expect: both `200`; `approved_version` is null after the first, and the state is `backlog`.

### 3. A change follows one change request through its verdicts to Done (Must)

1. Approve `flow`, start it, and open a change request for it (number N).
   - Expect: `201` with `state` `draft`; `flow` stays `in_progress` and its moves list has no entry with cause `change_request`.
2. Report Git facts with `goodflows cr push`, then upload claims for that head with one open question and one fact proved only `stated`.
   - Expect: the verdict is `needs_review` with `open_items` and `proof_below_minimum`; `flow` stays `in_progress`, because N is a draft.
3. Run `goodflows cr ready -n N`.
   - Expect: `flow` is `in_review`; the newest move is `in_progress`→`in_review` with cause `change_request`, `change_request_number` N, `verdict_state` `needs_review`, `version` null and no membership or key.
4. Push a changed `change.md` to `flow`, then move `flow` to `abandoned`.
   - Expect: the push is `409` `change_locked` naming `in_review`; the move is `409` with `errors.error` `change_request_active` listing N as `open`; nothing changes.
5. Answer the question item with `request_change`.
   - Expect: the verdict is `blocked`; `flow` is `in_progress` with a newest move `in_review`→`in_progress`, cause `change_request`, `change_request_number` N and `verdict_state` `blocked`.
6. Answer the proof item with `approve`, then the question with `choose`.
   - Expect: after the first answer the verdict stays `blocked` and `flow` stays `in_progress`; after the second the verdict is `mergeable`; `flow` is `in_review` with a newest move whose `verdict_state` is `mergeable`.
7. Take the merge lease, merge the branch, and run `goodflows cr merged -n N --commit HEAD --lease <id>`.
   - Expect: `flow` is `done` with `approved_version` still 1; the newest move is `in_review`→`done` with cause `change_request`, `change_request_number` N and `verdict_state` `mergeable`.
8. Read the project event feed.
   - Expect: one `change_state_changed` event for each move of steps 3, 5, 6 and 7 and none for steps 1 and 2; each has `number` null, `actor` null, and `data` with `change_id` `flow`, `from`, `to`, `cause` `change_request`, `version` null, `change_request_number` N and the move's `verdict_state`. The start move's event has `cause` `person` and `change_request_number` and `verdict_state` null.
9. Move `flow` to `in_progress`, `ready_for_agent` and `abandoned`.
   - Expect: `409` `transition_not_allowed` each time; `flow` stays `done`.
10. Read the OpenAPI document.
    - Expect: the `change_state_changed` payload and the moves list entries list `change_request_number` and `verdict_state`.

### 4. Closing and reopening a change request (Must)

1. Approve `close-me` at version 1 with a `qa-scenarios.md` holding one Must and one Should scenario, start it, and open a change request (number N) for it. Report Git facts, upload claims for that head that leave nothing open and prove every fact `ran`, upload version 1's `qa-scenarios.md` as N's intent set with `"approval": "change"`, upload a verify run of that set at the head that passes the Must and fails the Should, and run `goodflows cr ready -n N`.
   - Expect: the verdict is `needs_review` with a `should_failed` reason; `close-me` is `in_progress`, because `should_failed` is an agent's rule.
2. Answer the `should_failed` item with `approve`.
   - Expect: the verdict is `mergeable`; `close-me` is `in_review` with a newest move whose `verdict_state` is `mergeable`.
3. Close N.
   - Expect: `close-me` is `ready_for_agent` with `approved_version` 1; the newest move has cause `change_request` and `change_request_number` N.
4. Reopen N.
   - Expect: N is `open` again and `close-me` is `in_review`.
5. Close N, move `close-me` to `backlog`, and reopen N.
   - Expect: the reopen is `409` with `errors.error` `change_not_approved` naming `backlog`; N stays `closed` and `close-me` stays `backlog` with `approved_version` null.

### 5. Two change requests on one change (Must)

1. Approve `pair`, start it, open change request A for it and take A to an `open` `needs_review` verdict.
   - Expect: `pair` is `in_review`.
2. Open change request B for `pair`.
   - Expect: `201` with `state` `draft`; `pair` is `in_progress` with a newest move whose `change_request_number` is B's number.
3. Open change request C with no `change_id` and put `["pair"]` as its dependencies.
   - Expect: `pair` stays `in_progress` and gains no move.
4. Close B.
   - Expect: `pair` is `in_review`.
5. Report A merged without a lease while its verdict is still `needs_review`.
   - Expect: A is `merged` with `merged_without_mergeable_verdict` true; `pair` is `done` and its newest move has `verdict_state` `needs_review`.
6. Reopen B, then open change request D with `change_id` `pair`.
   - Expect: the reopen answers `200` with B `draft` and `pair` stays `done`; D's create is `409` with `errors.error` `change_done`, creating nothing.

### 6. Concurrent events leave the implied state (Must)

1. Approve `race` at version 1. Send at once the start move and five pushes of different `change.md` bodies with base 1.
   - Expect: every request answers within 10 seconds. Either the start answers `200` and every push answers `409` `change_locked`, or a push answers `201` first and the change ends in `ready_for_human`, with the start `409`; no version's push time is later than a recorded move into `in_progress`.
2. Approve `race-two`, start it, open change requests A and B for it and take both to `open` `needs_review` verdicts. Send at once `close` for A, `draft` for B, an answer on A's question item and a move of `race-two` to `abandoned`, and repeat this step three times, each time with a new change and new change requests.
   - Expect: every request answers within 10 seconds and none fails with a server error; after each round, `race-two`'s state is the one scenario 3's rules give for the final states and verdicts of its change requests, and the abandon succeeded only when no linked change request was `draft` or `open` at the end of the round.

### 7. Archive pushes before and after Done (Must)

"Archive push" means a push with `"archive": true`, a `verification.md`, and the `qa-scenarios.md` bytes of the approved version.

1. Approve `arch` at version 1, start it, open change request A for it, and archive push with base 1.
   - Expect: `201`, version 2 with `archived` true; the state stays `in_progress` and no move is recorded.
2. Archive push again with base 2 and a changed `change.md`.
   - Expect: `201`, version 3 with `archived` true.
3. Close A.
   - Expect: `arch` is `ready_for_agent` with `approved_version` 1, while its latest version is 3.
4. Push a changed `change.md` without `archive`, with base 3.
   - Expect: `201`, version 4; `arch` is `ready_for_human` and `approved_version` is null.
5. Approve `arch` at version 4, start it, open change request B, report Git facts, merge the branch and run `goodflows cr merged -n <B> --commit HEAD` without a lease, then archive push with base 4.
   - Expect: `arch` is `done`; the archive push answers `201` with version 5 `archived` true, and the state stays `done` with no new move.
6. Archive push again with base 5 and a changed `change.md`, then send an ordinary push with base 5.
   - Expect: `409` with `errors.error` `change_archived` both times; no version 6 exists.
7. Send version 5's exact push again.
   - Expect: `200` with `duplicate: true` and version 5.
8. Approve `late` at version 1, start it, open change request C, push a changed `change.md` with base 1 and no `archive`, then merge C as in step 5 and archive push with base 1.
   - Expect: the ordinary push is `409` `change_locked`; after the merge `late` is `done`, and the archive push answers `201` with version 2 `archived` true.
