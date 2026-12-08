## ADDED Requirements

### Requirement: Members edit a change's files in the dashboard
Refs: D2, D10, D21, D25, G1
The detail page SHALL offer Edit on the latest version of a change in `backlog`, `ready_for_human` or `ready_for_agent` to any member of the account, opening an editor on the same page that holds a draft of every file and artifact of that version. A change in another state, and a page showing a version other than the latest, SHALL offer no Edit and say why, the latter linking to the latest version. A change in `backlog` with no version SHALL offer Write the change, which opens the editor with a `change.md` in `goodflows-change/2` naming the change's id and a `qa-scenarios.md` intent set for that id, storing nothing until the member saves; an abandoned change with no version SHALL offer neither and say why.

### Requirement: A save stores the whole draft as one version
Refs: D1, D3, D23, D34, D36, A1, G1
Save SHALL send every file and artifact of the draft as one push through the server's push rules, with `base_version` the version the editor opened (or the version the member rebased onto) and `source` `{commit: null, branch: null, dirty: true}`. Saving a change the page last saw in `ready_for_agent` SHALL first ask the member to confirm that the save withdraws the approval of the approved version and moves the change back to `ready_for_human`, and send nothing until they do. A change approved after the page's last refresh SHALL be saved without that confirmation and move back to `ready_for_human` as any push in `ready_for_agent` does. For `scenarios.approver` `other_member`, the member who saved a version in the dashboard SHALL count as the member who pushed it.

### Requirement: A save never overwrites a newer version
Refs: D4, D19, D32, D33, A1, G2
When the server refuses a save with `version_conflict`, the editor SHALL keep the draft and show, for each file and artifact the latest version added, removed or changed since the draft's base, those changes next to the draft. Discard my draft SHALL load the latest version into the editor. Keep my draft SHALL keep the draft's files, take the latest version as its base and ask the member to save again. Nothing SHALL be merged automatically. Two pages of the same member SHALL be treated as two members. Once the page has seen the change deleted, including deleted and created again, it SHALL refuse to save and SHALL NOT offer Keep my draft.

### Requirement: Members add and remove files in the draft
Refs: D11
Add spec delta SHALL take a capability name and add `specs/<capability>/spec.md` with an `## ADDED Requirements` heading, refusing on its field a name whose path breaks the push path rule or already exists in the draft. Any file other than `change.md` and `verification.md` SHALL be removable. `verification.md` SHALL be shown read-only and SHALL NOT be addable.

### Requirement: Members add artifacts to the draft
Refs: D5, D6, D18, D29, G1
A member SHALL add files under `artifacts/` to the draft and remove them. The browser SHALL compute each added file's SHA-256 when it is added, show its citation `artifacts/<path>#sha256=<64 lowercase hex>` ready to copy, and declare the browser's content type when it is a valid `type/subtype` and `application/octet-stream` otherwise, and refuse before anything is sent a file over 52,428,800 bytes, a path the push rules refuse, or an artifact over the 200 a version may hold. At save, each artifact the project does not store SHALL be uploaded from the browser to the object store through the presigned uploads the push returns, and the pending push SHALL then be committed; no artifact byte SHALL pass through the app server. While no object store is configured, the artifact controls SHALL be disabled and say why.

### Requirement: A failed or refused save keeps the draft
Refs: D15, D16, D35, A2, G2
A refused save and a save whose upload failed SHALL store no version; when the connection drops, saving again SHALL store the draft at most once, the server answering an already-stored draft as a duplicate. In each case the draft SHALL be kept unchanged, and the page SHALL say which file failed or which rule refused it and what to do next, including for `413`, `422` on a field, `507`, `change_locked`, `change_archived` and `503`. Saving again SHALL send the same push, uploading only the artifacts the server still reports missing, or starting over when the pending push expired. The dashboard SHALL NOT retry a save on its own. While a save runs, Save SHALL be disabled, each upload's progress SHALL show, and an upload whose presigned URL expires SHALL fail as an upload failure.

### Requirement: The draft is validated while the member types
Refs: D7, D26, D31, G3
The editor SHALL validate the draft through the server's dry-run validation 1 second after the member stops typing and again before each save, run at most one validation at a time, show a result only for the draft text it validated, and show each error and warning with its path as escaped plain text. A `503` from validation SHALL show that validation is unavailable and SHALL NOT block the save. A `422` or `413` from the dry run SHALL show each field error with its path, marked as one that will refuse the save, and SHALL NOT disable Save.

### Requirement: The draft preview renders only safe content
Refs: D13, D17, D28, A3
The editor SHALL preview each file of the draft through the same Markdown parser, sanitizer and link and image rules as the detail page, with the same plain-text fallback for a file over 262,144 UTF-8 bytes. A Markdown image whose URL is exactly a citation of an artifact in the draft, with a matching digest and content type `image/png`, `image/jpeg`, `image/gif` or `image/webp`, SHALL show inline, from a short-lived presigned download or, while it is only in the draft, from the browser's copy; every other cited artifact, `image/svg+xml` and `text/html` included, SHALL show as a download link and never render inline, every other image SHALL follow the detail page's image rule, and a citation in plain text SHALL stay text. Presigned URLs SHALL never be logged.

### Requirement: Other members' actions never overwrite the draft
Refs: D8, D9, D30, D34, A2, G2
While the editor has unsaved edits, a project event for the change SHALL show a banner naming what happened and who did it. The draft SHALL survive a lost and restored connection of the same page, and while the editor is open the version panel SHALL show the draft's base version. When the change has moved into a state that refuses pushes, the banner SHALL say that save will be refused, and the draft SHALL stay readable and copyable. Leaving the page or closing the tab with unsaved edits SHALL ask the browser to confirm. No draft SHALL be stored on the server.

### Requirement: Editing stays fast
Refs: D14
For a change with add-change-states' files as of commit 5b5e2a6, validation results SHALL appear within 2 seconds of the member stopping typing, the preview SHALL update within 1 second of an edit, and a save without artifacts SHALL finish in under 2 seconds, each the median of 5 tries on the isolated server the verify skill launches.

## MODIFIED Requirements

### Requirement: The History panel lists versions
Refs: D12, D24
The detail page SHALL have a History panel listing the change's versions and recorded moves together, newest first, 50 entries at a time with Load more. A version entry SHALL show its number, whether it is approved or archived, whether it was saved in the dashboard (its key is null and its pusher's membership still exists), push time, pusher and source commit, mark the version being viewed, and link to that version with `?version=N`, except the latest, which SHALL link to the page without `?version`. A move entry SHALL show its from and to states, cause, note as escaped plain text, the member who made it or that the server made it, its time, and, for a move with cause `change_request`, the change request number linking to its page.

### Requirement: Dashboard writes are made as the signed-in member
Refs: D1
Every create, move, placement, field edit, tag change and save from the dashboard SHALL be allowed to any member of the account, whatever their role, except the approving move, which SHALL follow `scenarios.approver` applied to the signed-in member's membership. Each SHALL check the membership when it runs; a user no longer a member of the account SHALL have nothing written and be sent to their accounts page. Each SHALL be credited to the member's membership with no key: the move it records SHALL read `key` null on the change's moves list, a version it stores SHALL have the member as pusher and no key, and the event it records SHALL have `actor` with the member's `user_id`, `key_id` null and `channel` `dashboard`.

### Requirement: Pages update on project events
Refs: D8
While a member has a Changes page, the tags page or the project overview open, a committed project event for that project SHALL refresh it without a reload within 2 seconds of the event. A refresh MUST keep the board's or list's filters and the cards or rows already loaded, the version being viewed, which files are expanded, the contents of an open dialog, and an open editor's draft. A detail page opened without `?version` and with no editor open SHALL show the new latest version after a push; one opened with `?version=N` SHALL keep showing version N.

### Requirement: The detail page shows the version it opens
Refs: D25
The detail page SHALL show the change id, its title as escaped plain text, its state, its assignee's email or that it is unassigned, its priority, its tags each in its color with the name as escaped plain text, and the approval that stands: the `approved_version`, the membership that made the approving move and its time, or that no approval stands. For the version it opens it SHALL show the version number, whether it is archived and whether it is approved, whether it is valid, invalid or not validated, each of its validation errors and warnings with its path as escaped plain text, the snapshot commit it was validated against, size, door, capabilities, depends_on, the source commit, the source branch, whether the checkout was dirty, the pusher's email and the push time. A field stored as null SHALL be shown as not given, a capabilities or depends_on list stored empty as none, a null commit as no commit and a null branch as a detached HEAD. Each depends_on id SHALL link to that stored change when the project has it. A version that is not the latest SHALL say so and link to the latest. A change with no version SHALL show its id, title, state, assignee, priority and tags, say it has no content yet, and show its History panel and no file panel.

### Requirement: A change deleted while open redirects
Refs: D27
When the change a member has open on its detail page is deleted, the page SHALL redirect to the project's Changes board with a flash saying the change was deleted, unless an editor on the page has unsaved edits; then the page SHALL show that the change was deleted and save will be refused, keep the draft readable and copyable, and link to the board. A change deleted and created again before the page refreshes SHALL count as deleted.
