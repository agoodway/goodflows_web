---
format: qa-scenarios/2
source: intent
change: "add-server-change-validation"
specs: "eea93593ef78de3e578fdad2e358e9e1d59a281e"
review: null
scenarios:
  - id: 1
    name: "Upload, read and re-upload the specs snapshot"
    priority: must
    covers:
      - capability: "specs-snapshots"
        requirement: "A project's specs snapshot is uploaded and read"
        implied: true
  - id: 2
    name: "Snapshot limits refuse oversized or malformed uploads"
    priority: must
    covers:
      - capability: "specs-snapshots"
        requirement: "A specs snapshot is limited in files, bytes and age"
        implied: true
  - id: 3
    name: "A push stores its validation result and is never refused for it"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Every stored version is validated with the server's change rules"
        implied: true
      - capability: "stored-changes"
        requirement: "A push stores a new version of a change"
        implied: true
      - capability: "stored-changes"
        requirement: "Reading a change returns its latest version and linked change requests"
        implied: true
  - id: 4
    name: "The server agrees with goodflows 0.15.0"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Every stored version is validated with the server's change rules"
        implied: true
  - id: 5
    name: "Without a snapshot only changes that read no spec validate"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A change with spec deltas needs the project's specs"
        implied: true
  - id: 6
    name: "Dependencies resolve against stored changes"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A change's dependencies resolve against stored changes"
        implied: true
  - id: 7
    name: "Moves validate the latest version again"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Gates validate the latest version again"
        implied: true
      - capability: "stored-changes"
        requirement: "Stored results are not refreshed in the background"
        implied: true
  - id: 8
    name: "Validate files without storing them"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Files can be validated without storing them"
        implied: true
      - capability: "stored-changes"
        requirement: "Key access to stored changes"
        implied: true
  - id: 9
    name: "List rows and versions carry validity"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Changes are listed page by page"
        implied: true
      - capability: "stored-changes"
        requirement: "A change's versions can be listed and read one by one"
        implied: true
  - id: 10
    name: "Uploads and pushes are recorded in the feed"
    priority: must
    covers:
      - capability: "project-events"
        requirement: "Stored change pushes and deletes are recorded in the project feed"
        implied: true
      - capability: "project-events"
        requirement: "Events have a fixed shape"
        implied: true
  - id: 11
    name: "The OpenAPI document describes the new routes, fields and event"
    priority: must
    covers:
      - capability: "project-events"
        requirement: "Stored change events are in the OpenAPI document"
        implied: true
      - capability: "specs-snapshots"
        requirement: "A project's specs snapshot is uploaded and read"
        implied: true
  - id: 12
    name: "Validation stays fast"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "Validation stays fast"
        implied: true
  - id: 13
    name: "The dashboard shows validity and its errors"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "List rows show each change and its linked change requests"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "The detail page shows the version it opens"
        implied: true
  - id: 14
    name: "Versions stored before this change read as not validated"
    priority: should
    covers:
      - capability: "stored-changes"
        requirement: "Every stored version is validated with the server's change rules"
        implied: true
---

# QA: add-server-change-validation

Run these against the isolated server the verify-goodflows skill launches, with the `verify-cli` key from `cli.env` unless a step names another key, in a project created for the run. "Push" means a `goodflows-change/2` push (no `status` key) to `/changes/<id>/versions` with the latest `base_version`. "The fixture specs" means every `goodflows/specs/**/spec.md` as of commit `5b5e2a6`, uploaded with that SHA; "the fixture change" means `goodflows/changes/add-change-states/` as of that commit, with `change.md` converted to `goodflows-change/2` (its `status` line removed) and its id replaced everywhere with the scenario's id. Both come from `git show 5b5e2a6:<path>`. Every `PUT /specs` sends `archived` `["add-stored-changes"]` unless a step names another list.

## Scenarios

### 1. Upload, read and re-upload the specs snapshot (Must)

1. `GET /specs` in the new project.
   - Expect: `404`.
2. `PUT /specs` with the fixture specs and `archived` `["add-stored-changes"]`.
   - Expect: `201` with that `commit` and a file count equal to the number of spec files sent.
3. `GET /specs`.
   - Expect: the same `commit`, `archived` `["add-stored-changes"]`, and every file equal byte for byte to what was sent.
4. Send the same `PUT` again.
   - Expect: `200` with `unchanged: true`, and the feed gains no `specs_uploaded` event.
5. Send the same `commit` with one spec file changed by one line.
   - Expect: `201`; `GET /specs` returns the changed file.
6. Create a `pk_` key on the API keys page and send `GET /specs` and the `PUT` with it.
   - Expect: `403` both times; the current snapshot is unchanged.

### 2. Snapshot limits refuse oversized or malformed uploads (Must)

1. `PUT /specs` with a path `goodflows/specs/Bad/spec.md`, then with `goodflows/other/spec.md`, then with an extra top-level key `branch`, then with `commit` `xyz`, then with a spec file that has no `## Requirements` heading, then with `archived` `["Bad_Id"]`.
   - Expect: `422` each time, naming the field at fault; the current snapshot is unchanged.
2. `PUT /specs` with 501 spec files.
   - Expect: `422`; nothing stored.
3. `PUT /specs` with one file of 8,388,609 bytes.
   - Expect: `422`; nothing stored.
4. `PUT /specs` with a body over 16 MiB.
   - Expect: `413`; nothing stored.

### 3. A push stores its validation result and is never refused for it (Must)

1. With the fixture specs current, create `good-one` and push the fixture change as `good-one`.
   - Expect: `201`; the response's `validation` has `valid` true, `errors` `[]`, `errors_total` 0, `specs_commit` the fixture commit and a `validated_at`; its `warnings` include one with `path` null about the requirement count.
2. Create `bad-one` and push the fixture change as `bad-one`, with a MODIFIED requirement named `No such requirement` added to `specs/stored-changes/spec.md` and the `Refs:` line removed from its first ADDED requirement.
   - Expect: `201`, version 1 stored; `validation.valid` is false, and `errors` includes one entry with `path` `specs/stored-changes/spec.md` naming `No such requirement` and one with the same path about the missing `Refs:`.
3. `GET /changes/bad-one`.
   - Expect: the latest version carries the same `validation`.

### 4. The server agrees with goodflows 0.15.0 (Must)

goodflows 0.15.0 gave these results for copies of the fixture change against the fixture specs. Every copy also had two warnings: one on `specs/project-events/spec.md` and one about the requirement count with no single file.

| Copy | Edit to the fixture change | 0.15.0 result | Error files |
|---|---|---|---|
| `fx-ok` | none | passes | none |
| `fx-uncovered` | an ADDED requirement in `specs/stored-changes/spec.md` that no scenario covers | fails | `specs/stored-changes/spec.md` |
| `fx-uncited` | a `by: user` decision `D99` that no requirement cites | fails | `change.md` |
| `fx-cover` | a `covers` entry naming `No such requirement anywhere` | fails | `qa-scenarios.md` |
| `fx-nowhy` | the `why` line of decision `D1` removed | fails | `change.md` |

1. With the fixture specs current, push each copy under its id.
   - Expect: each copy's `validation.valid` matches the table, the files its errors name equal the table's error files, and its warnings name `specs/project-events/spec.md` and one null path.

### 5. Without a snapshot only changes that read no spec validate (Must)

1. In a second new project with no specs uploaded, push `no-delta` with only `change.md` and a `qa-scenarios.md` whose `covers` name only capabilities of a spec delta it does not have, then remove its `covers` so it reads no durable spec and push again.
   - Expect: the first push is invalid with exactly one error with `path` null saying to upload the project's specs; the second is valid.
2. Push `with-delta` as the fixture change.
   - Expect: invalid, with the upload-specs error and no error about any delta target or `covers` entry; errors from rules that need no specs still appear.

### 6. Dependencies resolve against stored changes (Must)

1. Push `dep-base`, which ADDs requirement `Base rule` to capability `stored-changes`. Push `dep-user`, whose `depends_on` is `[dep-base]` and which MODIFIES `Base rule`.
   - Expect: `dep-user` is valid.
2. Push `dep-user` again with `depends_on` `[dep-missing]`.
   - Expect: invalid, with an error on `change.md` naming `dep-missing`.
3. Push `dep-user` again with `depends_on` `[dep-base]`, then move `dep-base` to `abandoned` and push a changed `dep-user`.
   - Expect: the last push is invalid, with an error naming `dep-base`.
4. Restore `dep-base` and push it with `depends_on` `[dep-user]`.
   - Expect: `dep-base` is invalid, with an error naming the cycle through `dep-base` and `dep-user`.
5. Push `dep-old` with `depends_on` `[add-stored-changes]`, which is in the current snapshot's `archived` list and is not a stored change, then push it with `depends_on` `[add-nothing]`.
   - Expect: the first is valid; the second is invalid with an error naming `add-nothing`.

### 7. Moves validate the latest version again (Must)

1. Move `bad-one` to `ready_for_human`.
   - Expect: `409` with `errors.error` `change_invalid` and `errors.validation` holding the errors of scenario 3; the state stays `backlog`.
2. Move `good-one` to `ready_for_human`.
   - Expect: `200`; the version's `validation.validated_at` is now later than in scenario 3.
3. Upload a snapshot in which `stored-changes/spec.md` lacks a requirement `good-one` MODIFIES, then read `good-one`.
   - Expect: its stored `validation` is unchanged, still `valid` true with the fixture `specs_commit`.
4. Move `good-one` to `ready_for_agent` with its latest `version`.
   - Expect: `409` `change_invalid` naming the missing requirement; the state stays `ready_for_human`, and the stored `validation` is now `valid` false with the new `specs_commit`.
5. Upload the fixture specs again and repeat the move.
   - Expect: `200`; `approved_version` is set and the stored `validation` is valid.
6. Upload the snapshot of step 3 again, then move `good-one` back to `ready_for_human`.
   - Expect: `200`; the withdrawal is not refused although the version no longer validates.

### 8. Validate files without storing them (Must)

1. `POST /changes/validate` with `bad-one`'s files.
   - Expect: `200` with `valid` false and the errors of scenario 3; `bad-one` still has one version and the feed gains no event.
2. `POST /changes/validate` with the files of a change id `never-made`.
   - Expect: `200` with a result; `GET /changes/never-made` answers `404`.
3. `POST /changes/validate` with a file at path `notes.txt`, then with `bad-one`'s files plus a `source` key.
   - Expect: `422` both times, naming the field at fault.
4. Create `gone-one`, move it to `abandoned`, then `POST /changes/validate` with files whose `change.md` id is `gone-one`.
   - Expect: `200` with a result; no `change_locked`.
5. Send the request of step 1 with the `pk_` key.
   - Expect: `403`.

### 9. List rows and versions carry validity (Must)

1. `GET /changes`.
   - Expect: `good-one` has `valid` true, `bad-one` `valid` false, and a change created with no version has `valid` null.
2. `GET /changes/bad-one/versions` and `GET /changes/bad-one/versions/1`.
   - Expect: the list entry has `valid` false; the single read has the full `validation`.
3. With the `pk_` key, `GET /changes/bad-one/versions`.
   - Expect: each entry carries `valid`.

### 10. Uploads and pushes are recorded in the feed (Must)

1. Read the project event feed after scenarios 1 to 3.
   - Expect: one `specs_uploaded` event per upload that changed the snapshot, each with `number` null, `data` `commit` and `files`, and the uploading key as actor; the `change_pushed` events of `good-one` and `bad-one` carry `valid` true and false.

### 11. The OpenAPI document describes the new routes, fields and event (Must)

1. Read the OpenAPI document.
   - Expect: it describes `PUT /specs`, `GET /specs` and `POST /changes/validate` with every status they return, the `409` `change_invalid` on moves, and `validation` and `valid` on change, version and push responses.
   - Expect: the project event types include `specs_uploaded` with `commit` and `files`, and `change_pushed` lists `valid`.

### 12. Validation stays fast (Must)

1. With the fixture specs current, push the fixture change five times as new versions of one change (changing one line each time), timing each push.
   - Expect: the median push takes under 200 ms.
2. Upload a snapshot of 500 files totalling just under 8 MiB, and push a change of 100 files totalling just under 2 MiB whose deltas target capabilities of that snapshot.
   - Expect: the push answers within 2 seconds with a stored `validation` that is not the could-not-finish error.

### 13. The dashboard shows validity and its errors (Must)

1. Push `html-err`, whose delta MODIFIES a requirement named `<b>gone</b>` that the snapshot lacks. Sign in as `user@example.com` and open the Changes list.
   - Expect: `good-one`'s row shows valid, `bad-one`'s and `html-err`'s show invalid, and a change with no version shows not validated.
2. Open `html-err`'s detail page.
   - Expect: it shows invalid, the snapshot commit, and an error at `specs/stored-changes/spec.md` whose text shows `<b>gone</b>` literally, with no bold element on the page from it.

### 14. Versions stored before this change read as not validated (Should)

This is a Should because it needs the upgrade launch mode `add-change-states` adds to the verify skill; scenario 9 covers the field.

1. Launch at this change's merge base, create and push `old-1`, then migrate and launch this change's head on the same database and read `old-1`.
   - Expect: `validation` is null, the list row's `valid` is null, and the dashboard shows it as not validated.
2. Move `old-1` to `ready_for_human`.
   - Expect: the move validates it; the stored `validation` is no longer null.
