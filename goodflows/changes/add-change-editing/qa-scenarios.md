---
format: qa-scenarios/2
source: intent
change: "add-change-editing"
specs: "48c36b9a875de3d0789dae71e74c9d84c99ba6d6"
review: null
scenarios:
  - id: 1
    name: "Writing a new change and saving it"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "The detail page shows the version it opens"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "Members edit a change's files in the dashboard"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "A save stores the whole draft as one version"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "Dashboard writes are made as the signed-in member"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "Members add and remove files in the draft"
        implied: true
  - id: 2
    name: "Live validation and preview"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "The draft is validated while the member types"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "The draft preview renders only safe content"
        implied: true
  - id: 3
    name: "Where editing is offered and the approval warning"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "Members edit a change's files in the dashboard"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "A save stores the whole draft as one version"
        implied: true
  - id: 4
    name: "A conflict never overwrites the newer version"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "A save never overwrites a newer version"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "Other members' actions never overwrite the draft"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "Pages update on project events"
        implied: true
  - id: 5
    name: "Uploading, citing and removing artifacts"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "Members add artifacts to the draft"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "The draft preview renders only safe content"
        implied: true
  - id: 6
    name: "Refused and failed saves keep the draft"
    priority: must
    covers:
      - capability: "change-artifacts"
        requirement: "Missing artifacts upload before the version exists"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "A change deleted while open redirects"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "A failed or refused save keeps the draft"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "Other members' actions never overwrite the draft"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "Members add artifacts to the draft"
        implied: true
  - id: 7
    name: "History shows versions and moves"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "The History panel lists versions"
        implied: true
  - id: 8
    name: "Editing stays fast"
    priority: must
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "Editing stays fast"
        implied: true
  - id: 9
    name: "Leaving with unsaved edits asks first"
    priority: should
    covers:
      - capability: "stored-changes-dashboard"
        requirement: "Other members' actions never overwrite the draft"
        implied: true
---

# QA: add-change-editing

Run these against the isolated server the verify-goodflows skill launches with its object store configured to accept browser uploads, in a project of Acme Corp created for the run with the default review policy, signed in as `user@example.com` unless a step names `teammate@example.com`. API steps use the teammate's `verify-cli` key. "A valid version" means files that pass `goodflows change validate` with no spec deltas and no `covers` entries.

## Scenarios

### 1. Writing a new change and saving it (Must)

1. Create `ed-new` from New change, then open its detail page.
   - Expect: it offers Write the change and no Edit, shows no file panel, and its History panel lists the creation move.
2. Press Write the change.
   - Expect: the editor holds a `change.md` with `format: goodflows-change/2` and `id: ed-new` and a `qa-scenarios.md` whose `change` is `ed-new`; `GET /changes/ed-new` still has no version.
3. Add spec delta with capability `Bad Name`, then with `auth`.
   - Expect: the first is refused on its field; the second adds `specs/auth/spec.md` with an `## ADDED Requirements` heading.
4. Remove `specs/auth/spec.md`, try to remove `change.md`, and look for a way to add `verification.md`.
   - Expect: the spec file goes; `change.md` cannot be removed and `verification.md` cannot be added.
5. Fill both files so they validate and press Save.
   - Expect: `GET /changes/ed-new` has version 1 with exactly those two files byte for byte, `source` `{"commit": null, "branch": null, "dirty": true}` and `pushed_by.user_id` of `user@example.com`; History marks version 1 as saved in the dashboard; the project feed's `change_pushed` event has `actor` with `user@example.com`'s `user_id`, `key_id` null and `channel` `dashboard`.

### 2. Live validation and preview (Must)

1. Edit `ed-new`, delete the `id:` line of `change.md` and stop typing.
   - Expect: within 2 seconds an error naming `change.md` shows, marked as one that will refuse the save, and Save stays enabled; no version is stored.
2. Restore the line, then add `<script>alert(1)</script>` and `[x](javascript:alert(1))` to the body of `change.md`.
   - Expect: the error clears; the preview has no `script` element from the file and no link with a `javascript:` URL.
3. Paste a body over 262,144 bytes into `qa-scenarios.md`.
   - Expect: the preview shows it as escaped plain text and says why.

### 3. Where editing is offered and the approval warning (Must)

1. Through the API create `ed-flow`, push a valid version 1 and version 2, and open `?version=1`.
   - Expect: no Edit; a link to the latest version.
2. Approve `ed-flow` at version 2 from the dashboard, then press Edit, change `change.md` and Save.
   - Expect: a confirmation says the save withdraws the approval of version 2 and moves the change to Ready for human; nothing is stored before you confirm.
3. Confirm.
   - Expect: version 3 is stored; `ed-flow` is `ready_for_human` with `approved_version` null.
4. Approve version 3, start `ed-flow` with `POST /changes/ed-flow/state` and `to` `in_progress`, and reload its page; then abandon another valid change and open it.
   - Expect: neither offers Edit, and each says why.

### 4. A conflict never overwrites the newer version (Must)

1. Create `ed-race` with a valid version 1 through the API. Press Edit and change the goals in `change.md`.
2. Through the API push a version 2 that changes `qa-scenarios.md`.
   - Expect: within 2 seconds a banner names the save and the teammate; the draft text is unchanged.
3. Press Save.
   - Expect: no version 3 exists; the page shows version 2's change to `qa-scenarios.md` next to the draft and keeps the draft.
4. Press Keep my draft, then Save.
   - Expect: version 3 holds the draft's files, including its `qa-scenarios.md`, which replaces version 2's.
5. Open `ed-race` in two tabs, edit and save in the first, then edit and save in the second.
   - Expect: the second save shows the conflict view; Discard my draft loads the first tab's version.

### 5. Uploading, citing and removing artifacts (Must)

1. Edit `ed-new` and add `artifacts/login.png` (a small PNG) and `artifacts/evil.svg` (an SVG holding a `script` element).
   - Expect: each shows its citation with the SHA-256 that `sha256sum` gives for the file.
2. Cite both in `qa-scenarios.md` and look at the preview.
   - Expect: `login.png` shows inline; `evil.svg` shows as a download link and no `svg` or `script` from it is in the page.
3. Save while capturing the page's network traffic.
   - Expect: version 2 lists both artifacts with their digests; the HAR shows a PUT of each artifact to the object store's origin and no request or WebSocket frame to the app's origin carrying their bytes; `GET .../versions/2/artifacts/login.png` downloads the same bytes.
4. Remove `evil.svg` and its citation and save.
   - Expect: version 3 lists only `login.png`; version 2 still lists both.
5. Try to add a file of 52,428,801 bytes.
   - Expect: it is refused before anything is sent.

### 6. Refused and failed saves keep the draft (Must)

1. Edit `ed-race` and change `change.md`. Through the API approve and start `ed-race`.
   - Expect: a banner says save will be refused, and the draft is still readable.
2. Press Save.
   - Expect: the page shows `change_locked` naming `in_progress`; no version is stored and the draft is unchanged.
3. Edit `ed-new`, add an artifact, and press Save while the object store refuses uploads (stop the store).
   - Expect: no version is stored, the page names the file that failed, and the draft is kept.
4. Start the store again and press Save.
   - Expect: one new version is stored with the artifact, and the save reused the pending push rather than starting a new one.
5. With the teammate's key, commit that pending push's `push_id` through `POST /changes/pushes/:push_id/commit`.
   - Expect: `404`.
6. Create `ed-del` with a valid version through the API, press Edit on it and change a file, then delete `ed-del` through the API.
   - Expect: the page does not redirect; it says the change was deleted and save will be refused, the draft stays readable, and a link leads to the board.
7. On a server launched with no object store, open the editor.
   - Expect: the artifact controls are disabled and say why.

### 7. History shows versions and moves (Must)

1. Open `ed-flow`'s detail page.
   - Expect: History lists versions and moves newest first; versions saved in the dashboard are marked so and the API pushes are not; the approving and start moves show from, to, cause and who made them.
2. Open a change moved by a change request, as drive-change-state-from-change-requests' scenario 3 sets up.
   - Expect: its automatic moves show cause `change_request` and the change request number linking to its page.

### 8. Editing stays fast (Must)

1. Create `ed-big` and push add-change-states' files from `git show 5b5e2a6:<path>`, with `change.md` converted to `goodflows-change/2` (its `status` line removed) and its id replaced everywhere with `ed-big`, after uploading every `goodflows/specs/**/spec.md` as of that commit as the specs snapshot with that SHA and `archived` `["add-stored-changes"]`. Edit it and time 5 pauses until validation results show, 5 edits until the preview updates, and 5 saves without artifacts.
   - Expect: the medians are under 2 seconds, 1 second and 2 seconds.

### 9. Leaving with unsaved edits asks first (Should)

The browser's leave dialog is handled outside the page, so a person confirms it.

1. Edit `ed-new`, change a file, and close the tab.
   - Expect: the browser asks to confirm leaving.
