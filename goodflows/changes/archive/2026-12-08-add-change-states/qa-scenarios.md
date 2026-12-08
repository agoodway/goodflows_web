---
format: qa-scenarios/2
source: intent
change: "add-change-states"
specs: "4302213e3aa53c8fc8e05e49d61192839c3aa206"
review: null
scenarios:
  - id: 1
    name: "Create a change and push its first version"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A change is created in Backlog before it has content"
        implied: true
      - capability: "stored-changes"
        requirement: "A push stores a new version of a change"
        implied: true
      - capability: "stored-changes"
        requirement: "A push is checked only for what the server relies on"
        implied: true
      - capability: "stored-changes"
        requirement: "The push source is stored as given"
        implied: true
      - capability: "stored-changes"
        requirement: "An identical push stores no version"
        implied: true
      - capability: "stored-changes"
        requirement: "Size, door, capabilities and depends_on are read when well formed"
        implied: true
  - id: 2
    name: "A stale base version is refused"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A push names the version it was written against"
        implied: true
      - capability: "stored-changes"
        requirement: "An identical push stores no version"
        implied: true
  - id: 3
    name: "Concurrent pushes from one base store one version"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Concurrent pushes never lose a version"
        implied: true
      - capability: "stored-changes"
        requirement: "A push names the version it was written against"
        implied: true
  - id: 4
    name: "A person moves a change by hand and abandoned changes are locked"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A person moves a change among the states before In progress"
        implied: true
      - capability: "stored-changes"
        requirement: "Changes in progress and later take no ordinary pushes"
        implied: true
      - capability: "stored-changes"
        requirement: "A change's moves can be read"
        implied: true
  - id: 5
    name: "Moving to Ready for agent approves the latest version"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Moving a change into Ready for agent approves its latest version"
        implied: true
      - capability: "stored-changes"
        requirement: "Reading a change returns its latest version and linked change requests"
        implied: true
      - capability: "stored-changes"
        requirement: "A change's versions can be listed and read one by one"
        implied: true
  - id: 6
    name: "The approver policy decides who may approve"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Only a member the approver policy allows approves a change"
        implied: true
      - capability: "stored-changes"
        requirement: "Key access to stored changes"
        implied: true
  - id: 7
    name: "A push in Ready for agent sends the change back to Ready for human"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A push in Ready for agent sends the change back to Ready for human"
        implied: true
      - capability: "stored-changes"
        requirement: "A change's moves can be read"
        implied: true
      - capability: "project-events"
        requirement: "Stored change pushes and deletes are recorded in the project feed"
        implied: true
  - id: 8
    name: "An archive push outside a build is refused"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "An archive push stores the build's final version"
        implied: true
      - capability: "stored-changes"
        requirement: "Changes in progress and later take no ordinary pushes"
        implied: true
  - id: 9
    name: "A pending artifact push is checked again at commit"
    priority: must
    covers:
      - capability: "change-artifacts"
        requirement: "A pending push is checked again when it commits"
        implied: true
  - id: 10
    name: "The list filters by state and public keys see only list rows"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Changes are listed page by page"
        implied: true
      - capability: "stored-changes"
        requirement: "Key access to stored changes"
        implied: true
      - capability: "stored-changes"
        requirement: "A change's moves can be read"
        implied: true
  - id: 11
    name: "Delete removes the change and its moves"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A delete removes the change unless a change request links it"
        implied: true
      - capability: "project-events"
        requirement: "Stored change pushes and deletes are recorded in the project feed"
        implied: true
  - id: 12
    name: "An intent set is approved from the approving move"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "A change approval follows the approved change's bytes"
        implied: true
      - capability: "qa-scenario-sets"
        requirement: "A change approval respects earlier decisions on the digest"
        implied: true
      - capability: "project-events"
        requirement: "Events have a fixed shape"
        implied: true
  - id: 13
    name: "Changes stored before this change get a state"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Changes stored before states existed get a state"
        implied: true
      - capability: "stored-changes"
        requirement: "An archived change takes no further pushes"
        implied: true
      - capability: "qa-scenario-sets"
        requirement: "A change approval follows the approved change's bytes"
        implied: true
  - id: 14
    name: "The OpenAPI document describes the new routes and events"
    priority: must
    covers:
      - capability: "project-events"
        requirement: "Stored change events are in the OpenAPI document"
        implied: true
      - capability: "project-events"
        requirement: "Events have a fixed shape"
        implied: true
  - id: 15
    name: "The filtered list stays fast at 10,000 changes"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "The filtered change list stays fast"
        implied: true
  - id: 16
    name: "The Changes list and overview show states"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "The Changes list filters and pages changes"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "List rows show each change and its linked change requests"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "The overview shows a Changes card"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "The list has empty states"
        implied: true
  - id: 17
    name: "The detail page shows state, title and the standing approval"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "The detail page shows the version it opens"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "The History panel lists versions"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "A change deleted while open redirects"
        implied: true
  - id: 18
    name: "A revoked mover's key does not approve an intent set"
    priority: should
    covers:
      - capability: "qa-scenario-sets"
        requirement: "A change approval follows the approved change's bytes"
        implied: true
  - id: 19
    name: "The change request page names the member who moved the change to Ready for agent"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "The detail page lists decisions on each set"
        implied: true
  - id: 20
    name: "A repeated commit answers with the first commit's version and the change's current state"
    priority: must
    covers:
      - capability: "change-artifacts"
        requirement: "Missing artifacts upload before the version exists"
        implied: true
---

# QA: add-change-states

Run these against the isolated server the verify-goodflows skill launches, with the `verify-cli` key from `cli.env` (the teammate, an admin of Acme Corp) unless a step names another key, in a project created for the run. "Push" means `POST /api/v1/projects/<slug>/changes/<id>/versions` with a `goodflows-change/2` `change.md` (no `status` key), `source` `{"commit": null, "branch": null, "dirty": true}` and the `base_version` the step gives.

## Scenarios

### 1. Create a change and push its first version (Must)

1. `POST /changes` with `{"id": "add-login", "title": "Sign in with a magic link"}`.
   - Expect: `201`; the change has `state` `backlog`, that `title` and `approved_version` null; `GET /changes/add-login` returns no files.
2. Create `add-login` again with another title.
   - Expect: `409` with `errors.error` `change_exists`, `state` `backlog` and the first title; the title is unchanged.
3. Push to `add-login` with base 0 a `change.md` with `format: goodflows-change/1`, then one with `format: goodflows-change/2` and a `status: proposed` key.
   - Expect: `422` both times; `GET /changes/add-login/versions` lists no version.
4. Push with base 0 a body that has an extra top-level key `foo`, then one without `base_version`.
   - Expect: `422` both times, naming the field at fault.
5. Push to `/changes/add-logout/versions` (never created), then push to `add-login` a `change.md` whose `id` is `add-logout`.
   - Expect: `404`, then `422`; nothing is stored for either id.
6. Push a valid `change.md` with `size: small` and `door: two_way`, and a `qa-scenarios.md`, to `add-login` with base 0.
   - Expect: `201`, version 1, `replaced_version` null; the stored files equal the sent bytes, and the version reads `size` `small` and `door` `two_way`.
7. Send the same push again with base 0.
   - Expect: `200` with `duplicate: true` and version 1; the versions list still has one version.

### 2. A stale base version is refused (Must)

1. Push a changed `change.md` to `add-login` with base 1.
   - Expect: `201`, version 2.
2. Push different bytes with base 1.
   - Expect: `409` with `errors.error` `version_conflict`, the latest version number 2 and version 2's files; no version 3 exists.
3. Push version 2's exact bytes with base 1.
   - Expect: `200` with `duplicate: true` and version 2.

### 3. Concurrent pushes from one base store one version (Must)

1. Create `race` and push version 1. Then send 10 pushes at once, each with base 1 and a different `change.md` body.
   - Expect: exactly one answers `201` with version 2 and nine answer `409` `version_conflict`.
2. List `race`'s versions.
   - Expect: exactly versions 1 and 2, with version 2's files equal to the push that got `201`.

### 4. A person moves a change by hand and abandoned changes are locked (Must)

1. Create `empty-one` and move it to `ready_for_human`.
   - Expect: `409` `transition_not_allowed` naming `backlog` and `ready_for_human`; the state stays `backlog`.
2. Push version 1 to `empty-one`, then move it to `ready_for_human` with note `ready for review`.
   - Expect: `200`; `state` is `ready_for_human`.
3. Send the same move again.
   - Expect: `200`; the moves list gains no entry.
4. Move it to `in_progress`, then to `done`.
   - Expect: `409` `transition_not_allowed` each time; the state stays `ready_for_human`.
5. Move it to `abandoned`, then push a changed `change.md` with base 1.
   - Expect: the move answers `200`; the push answers `409` `change_locked` naming `abandoned` and stores no version.
6. Move it to `backlog` (restore), then read `GET /changes/empty-one/transitions`.
   - Expect: `state` is `backlog`; the moves list, newest first, is `abandoned`→`backlog`, `ready_for_human`→`abandoned`, `backlog`→`ready_for_human` with note `ready for review`, and the creation `null`→`backlog`, each with cause `person` and the teammate's membership and key.

### 5. Moving to Ready for agent approves the latest version (Must)

1. With `add-login` at version 2 in `backlog`, move it to `ready_for_agent` without `version`.
   - Expect: `422`; the state stays `backlog`.
2. Move it to `ready_for_agent` with `version` 1.
   - Expect: `409` `version_conflict` with latest version 2; the state stays `backlog` and `approved_version` stays null.
3. Move it to `ready_for_agent` with `version` 2.
   - Expect: `200` with `state` `ready_for_agent` and `approved_version` 2; `GET /changes/add-login` has `state` `ready_for_agent` and `approved_version` 2, and the versions list marks version 2 `approved: true` and version 1 `approved: false`.
4. Read `GET /changes/add-login` and `GET /changes/add-login/versions/2`.
   - Expect: neither carries `status`; the version read has `state` `ready_for_agent`, `approved` true and `archived` false.
5. Move it to `backlog`.
   - Expect: `200`; `approved_version` is null and version 2 reads `approved: false`.
6. Create `no-qa`, push version 1 with only `change.md`, and move it to `ready_for_agent` with `version` 1.
   - Expect: `422` naming `qa-scenarios.md`; the state stays `backlog` and `approved_version` stays null.

### 6. The approver policy decides who may approve (Must)

1. Set the project's review policy to `scenarios.approver = "other_member"` with `goodflows policy set`. Create `policy-one` and push version 1 with the teammate's `verify-cli` key.
   - Expect: version 1's pusher is the teammate.
2. With the teammate's key, move `policy-one` to `ready_for_agent` with `version` 1.
   - Expect: `403` with `errors.error` `approver_forbidden`; the state stays `backlog` and the moves list has only the creation.
3. Signed in as `user@example.com`, create an `sk_` key on the API keys page, and with it make the same move.
   - Expect: `200`; `approved_version` is 1 and the move is credited to `user@example.com`'s membership and that key.
4. Create a `pk_` key on the API keys page and with it create a change, push to `policy-one`, and move it to `backlog`.
   - Expect: `403` each time; nothing changes.

### 7. A push in Ready for agent sends the change back to Ready for human (Must)

1. With `policy-one` in `ready_for_agent` at `approved_version` 1, push a changed `change.md` with base 1.
   - Expect: `201`, version 2, and the response carries `state` `ready_for_human` and `approved_version` null.
2. Read `GET /changes/policy-one/transitions`.
   - Expect: the newest move is `ready_for_agent`→`ready_for_human` with cause `push` and version 2, credited to the pushing key.
3. Read the project event feed.
   - Expect: a `change_pushed` event with `change_id` `policy-one`, `version` 2 and `archived` false, then a `change_state_changed` event with `from` `ready_for_agent`, `to` `ready_for_human`, `cause` `push` and `version` 2, both with `number` null.
4. Push a changed `change.md` to `add-login` while it is in `backlog`.
   - Expect: `201`; the state stays `backlog` and no `change_state_changed` event is recorded for it.

### 8. An archive push outside a build is refused (Must)

1. Push to `add-login` (in `backlog`) with `"archive": true`, its latest base, a `verification.md` and its current `qa-scenarios.md`.
   - Expect: `409` with `errors.error` `archive_not_allowed` naming `backlog`; no version is stored.
2. Move `empty-one` to `abandoned` and send it the same kind of archive push.
   - Expect: `409` `archive_not_allowed` naming `abandoned`; no version is stored.
3. Send `empty-one` an ordinary push.
   - Expect: `409` `change_locked`.

### 9. A pending artifact push is checked again at commit (Must)

1. Create `with-shot` and push version 1. Push with base 1 a version that declares one new artifact under `artifacts/`.
   - Expect: `202` with a `push_id` and one upload.
2. Before uploading, push with base 1 a version without artifacts.
   - Expect: `201`, version 2.
3. Upload the artifact and commit the pending push.
   - Expect: `409` `version_conflict` with latest version 2; no version 3 exists.
4. Commit the same `push_id` again.
   - Expect: `404`; the pending push has ended.

### 10. The list filters by state and public keys see only list rows (Must)

1. `GET /changes?state=backlog,abandoned`.
   - Expect: `200`; every row has `state` `backlog` or `abandoned`, a `title` and `approved_version`, and no row carries `status`; `policy-one` (in `ready_for_human`) is not listed.
2. `GET /changes?status=proposed`, then `GET /changes?state=bogus`.
   - Expect: `422` both times.
3. With the `pk_` key, list changes and read `GET /changes/add-login/transitions` and `GET /changes/no-such/transitions`.
   - Expect: the list answers `200` with `state` and `title` on each row; both moves reads answer `403`.

### 11. Delete removes the change and its moves (Must)

1. Delete `empty-one`, which has recorded moves and no change request.
   - Expect: `204`; `GET /changes/empty-one/transitions` answers `404`, and the feed gains one `change_deleted` event with `change_id` `empty-one`.
2. Create `empty-one` again.
   - Expect: `201` in `backlog` with no version, and its moves list holds only the new creation.
3. Open a change request with `goodflows cr open --change add-login`, then delete `add-login`.
   - Expect: `409` listing that change request; `add-login` still reads back with its versions.

### 12. An intent set is approved from the approving move (Must)

1. With the policy's `scenarios.approver` still `other_member` from scenario 6, create `approve-me`, push version 1 with a `qa-scenarios.md` for it using the teammate's key, and move the change to `ready_for_agent` with `version` 1 using `user@example.com`'s `sk_` key from scenario 6.
   - Expect: `approved_version` is 1.
2. With `user@example.com`'s `sk_` key, the same key that made the move, open a change request with `goodflows cr open --change approve-me` and upload version 1's `qa-scenarios.md` bytes as its intent set with `"approval": "change"`.
   - Expect: the response's `change_approval` has `recorded` true, and the intent digest is approved, although the opener and the mover are the same member.
3. Read the project event feed.
   - Expect: the `scenario_set_approved` event has `via` `change`, `change_id` `approve-me`, `change_version` 1, and an `actor` with `user@example.com`'s `user_id`, the key that made the move and `channel` `change`, not the teammate who pushed the version.
4. Upload version 1's `qa-scenarios.md` again on the same change request with `"approval": "change"`.
   - Expect: `200`; `change_approval` has `recorded` true and no new `scenario_set_approved` event is recorded.
5. Upload a `qa-scenarios.md` that differs from version 1's by one line, with `"approval": "change"`.
   - Expect: `change_approval` has `recorded` false and `reason` `content_differs`; the new digest is not approved.

### 13. Changes stored before this change get a state (Must)

This scenario uses the verify skill launch mode this change adds: launch at this change's merge base from a worktree, stop its server keeping the database, then migrate and launch this change's head on that database.

1. Launch the server at this change's merge base. Through the old `POST /changes` push, push three changes with `goodflows-change/1` statuses `proposed` (`old-p`), `approved` (`old-a`) and `archived` (`old-x`), and leave one artifact push pending (`202`) for `old-p`. Then run this change's migrations on the same database and start the server at this change's head.
   - Expect: the migration finishes without error.
2. Read each change.
   - Expect: `old-p` is `backlog`, `old-a` is `ready_for_human`, `old-x` is `done` with its latest version `archived: true`; each has `title` equal to its id, `approved_version` null and no recorded moves, and every version's files equal what was pushed.
3. Push a changed `change.md` to `old-x` with its latest base.
   - Expect: `409` with `errors.error` `change_archived`.
4. Open a change request linked to `old-x` and upload `old-x`'s `qa-scenarios.md` with `"approval": "change"`.
   - Expect: `change_approval` has `recorded` false and `reason` `no_approved_change_version`.
5. Commit the pending push left in step 1.
   - Expect: `404`; `old-p` has no new version.

### 14. The OpenAPI document describes the new routes and events (Must)

1. Read the OpenAPI document.
   - Expect: it describes `POST /changes` (create), `POST /changes/{change_id}/versions`, `POST /changes/{change_id}/state` and `GET /changes/{change_id}/transitions` with each status they return, including `409` for `version_conflict`, `change_locked`, `change_exists`, `transition_not_allowed` and `archive_not_allowed`.
   - Expect: the project event types include `change_created`, `change_pushed`, `change_state_changed` and `change_deleted`, with the payload fields of each.

### 15. The filtered list stays fast at 10,000 changes (Must)

1. Create 10,000 changes in one project through `POST /changes` with a script, and abandon 100 of them.
2. Call `GET /changes?state=abandoned&limit=50` and `GET /changes?state=backlog&limit=50` five times each, timing each with curl's `time_starttransfer`.
   - Expect: the median of each set is under 100 ms, and each response holds 50 rows of the requested state.

### 16. The Changes list and overview show states (Must)

1. Create a change with id `html-title` and title `<b>bold</b>`. Sign in as `user@example.com` and open the project's Changes page.
   - Expect: the default filter is Open; rows for `add-login`, `policy-one` and `html-title` show their state and title; `html-title`'s title shows the literal text `<b>bold</b>` and says it has no content yet; `empty-one`, created again in scenario 11, is listed in Backlog; `race`, after you move it to `abandoned` through the API, is absent.
2. Open the Abandoned filter, then the Done filter.
   - Expect: the URL carries `?state=abandoned` and lists only abandoned changes; `?state=done` lists `old-x` when scenario 13 ran on the same database, and otherwise shows the empty state naming the filter.
3. Open the project overview.
   - Expect: the Changes card shows the counts of changes in Backlog, Ready for human and Ready for agent matching `GET /changes?state=...`, and lists at most 5 of them.
4. Create a second project with no changes and open its Changes page.
   - Expect: the empty state explains creating a change through the API and then pushing it, and names no goodflows release.

### 17. The detail page shows state, title and the standing approval (Must)

1. Open `approve-me`'s detail page.
   - Expect: it shows the title, state Ready for agent, and the standing approval: version 1, `user@example.com`, and the move's time; the History panel marks version 1 approved.
2. Open `policy-one`'s detail page, which has no standing approval.
   - Expect: it says no approval stands, and no version in History is marked approved.
3. Open `html-title`'s detail page.
   - Expect: it shows the id, the literal title text and the state, says the change has no content yet, and shows no file or History panel.
4. With `html-title`'s detail page still open, delete `html-title` and create it again through the API.
   - Expect: within 5 seconds the page redirects to the Changes list with a flash saying the change was deleted.

### 18. A revoked mover's key does not approve an intent set (Should)

This is a Should because it revokes a member's own key partway through and depends on scenario 12's data; scenario 12 covers the requirement's Must path, and an automated test covers this reason.

1. Revoke the `user@example.com` key that made `approve-me`'s approving move. Open a second change request linked to `approve-me` and upload version 1's `qa-scenarios.md` with `"approval": "change"`.
   - Expect: `change_approval` has `recorded` false and `reason` `approver_forbidden`; `approve-me` stays in `ready_for_agent`.

### 19. The change request page names the member who moved the change to Ready for agent (Must)

1. Signed in as `user@example.com`, open the page of the change request linked to `approve-me` from scenario 12.
   - Expect: the intent set lists an approval with change `approve-me` v1, moved to Ready for agent by `user@example.com`, with channel `change`; it does not say the teammate, who pushed version 1, approved it or pushed it.

### 20. A repeated commit answers with the first commit's version and the change's current state (Must)

1. Create `shot-two` and push version 1 with a `qa-scenarios.md`. Push with base 1 a version that declares one new artifact under `artifacts/`.
   - Expect: `202` with a `push_id` and one upload.
2. Upload the artifact and commit the pending push.
   - Expect: `201` with version 2, `replaced_version` 1, `state` `backlog` and `approved_version` null.
3. Move `shot-two` to `ready_for_human` with `version` 2, then commit the same `push_id` again.
   - Expect: `201` with version 2 and `replaced_version` 1, carrying `state` `ready_for_human` and `approved_version` null; the versions list still holds only versions 1 and 2.
