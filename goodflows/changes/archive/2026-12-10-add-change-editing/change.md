---
format: goodflows-change/1
id: add-change-editing
status: archived
size: project
door: two_way
capabilities: [stored-changes-dashboard, change-artifacts]
depends_on: [add-change-states, add-server-change-validation, drive-change-state-from-change-requests, add-change-board]
goals:
  - {id: G1, text: "A member writes and edits a change's files and artifacts in the dashboard and saves them as a version, without the CLI"}
  - {id: G2, text: "No save overwrites a version its writer never saw, and no unsaved edit is lost to another member's action"}
  - {id: G3, text: "A member sees whether the draft is valid while writing it"}
non_goals:
  - {id: N1, text: "Drafts stored on the server or saved while typing"}
  - {id: N2, text: "Merging two members' edits automatically"}
  - {id: N3, text: "Editing a change from In progress on, or writing verification.md, which only a build writes"}
  - {id: N4, text: "The goodflows CLI and the gf-* skills, which live in agoodway/goodflows"}
anti_goals:
  - {id: A1, text: "A save that replaces a version its writer did not see"}
  - {id: A2, text: "A member's unsaved draft overwritten by a refresh or lost by a refused save"}
  - {id: A3, text: "Script from a pushed file or artifact running in the dashboard"}
decisions:
  - id: D1
    question: What does a dashboard save store as its source and pusher?
    answer: "It goes through the push rules with source {commit: null, branch: null, dirty: true}. The pusher is the signed-in member's membership with no key, and a null key on a version marks it as saved in the dashboard; no new field is added. Its change_pushed event has key_id null and channel dashboard"
    by: user
    why: "Accepted recommendation (Q1, answered by number)"
    rejected: ["a new origin field on versions"]
  - id: D2
    question: Where is editing offered?
    answer: "An Edit button on the latest version of a change in Backlog, Ready for human or Ready for agent, for any member of the account. From In progress on and for Abandoned changes the page stays read-only and says why. A page showing an older version links to the latest instead of offering Edit"
    by: user
    why: "Accepted recommendation (Q2)"
    rejected: []
  - id: D3
    question: What happens before a save in Ready for agent?
    answer: "The member confirms a dialog saying the save withdraws the approval of version N and moves the change back to Ready for human"
    by: user
    why: "Accepted recommendation (Q3)"
    rejected: []
  - id: D4
    question: What happens when someone saved after the member opened the change?
    answer: "Save is refused and the draft is kept. For each file the other save changed, the member sees its changes from their base next to the draft. Discard my draft loads the latest version. Keep my draft rebases the draft onto the latest version and asks to save again, which replaces the other text with the member's. Nothing merges automatically"
    by: user
    why: "Accepted recommendation (Q4)"
    rejected: ["merge each file automatically"]
  - id: D5
    question: How do artifacts reach the object store?
    answer: "At save, the browser uploads each new artifact straight to the store through the presigned URLs the push flow returns, then the pending push is committed. The bucket must allow uploads from the dashboard's origin. While no object store is configured, the artifact controls are disabled with a message"
    by: user
    why: "Accepted recommendation (Q5, answered by number): no artifact bytes pass through the app server"
    rejected: ["upload through the app server"]
  - id: D6
    question: When is an artifact hashed and checked?
    answer: "The browser computes its SHA-256 when the member adds it, so its citation artifacts/<path>#sha256=<hex> can be copied at once, and checks the push limits (50 MiB each, 200 per version) before anything is sent"
    by: user
    why: "Accepted recommendation (Q6): a push declares each digest before it uploads"
    rejected: []
  - id: D7
    question: How is the draft validated while the member types?
    answer: "Through the dry-run rules 1 second after typing stops and again before save. Each error and warning shows with its path. A 503 shows as validation unavailable and does not block save"
    by: user
    why: "Accepted recommendation (Q7): the server never refuses a push for being invalid"
    rejected: []
  - id: D8
    question: What does a live refresh do to an open draft?
    answer: "Another member's save or move shows as a banner naming what happened and who did it, and never changes the draft. A newer version surfaces as a conflict at save; a move into a locked state shows that save will be refused and keeps the draft so it can be copied"
    by: user
    why: "Accepted recommendation (Q8)"
    rejected: []
  - id: D9
    question: What protects unsaved edits when the member leaves?
    answer: "Leaving the page or closing the tab with unsaved edits asks the browser to confirm"
    by: user
    why: "Accepted recommendation (Q9)"
    rejected: []
  - id: D10
    question: How does a member start a change with no content?
    answer: "Write the change opens the editor with a template change.md (goodflows-change/2, the change's id, empty goals and decisions) and a template qa-scenarios.md for that id. Nothing is stored until save"
    by: user
    why: "Accepted recommendation (Q10)"
    rejected: []
  - id: D11
    question: How are files added and removed?
    answer: "Add spec delta takes a capability name and adds specs/<capability>/spec.md with an ADDED heading, refusing a name that breaks the push path rule on its field. Any file but change.md and verification.md can be removed. verification.md is shown read-only and cannot be added"
    by: user
    why: "Accepted recommendation (Q11)"
    rejected: []
  - id: D12
    question: What does the History panel show?
    answer: "Versions and moves together, newest first, 50 at a time with Load more. A version entry links to that version and marks a dashboard save. A move entry shows from, to, cause, note, who made it, and the change request number of an automatic move"
    by: user
    why: "Accepted recommendation (Q12)"
    rejected: []
  - id: D13
    question: How is the draft previewed?
    answer: "With the detail page's Markdown parser and sanitizer, and its plain-text fallback for files over 262,144 bytes"
    by: user
    why: "Accepted recommendation (Q13)"
    rejected: []
  - id: D14
    question: How fast must editing be?
    answer: "For a change the size of add-change-states as of 5b5e2a6, validation feedback appears within 2 seconds of a pause, the preview updates within 1 second, and a save without artifacts finishes in under 2 seconds, each the median of 5 tries on the verify skill's isolated server"
    by: user
    why: "Accepted recommendation (Q14)"
    rejected: []
  - id: D15
    question: What happens to a save that fails partway?
    answer: "No version is stored and the draft is kept; the page names the file that failed. Saving again sends the same push, which gets fresh upload URLs only for the artifacts still missing, or starts over when the pending push expired. Nothing retries on its own"
    by: user
    why: "Accepted recommendation (Q15)"
    rejected: []
  - id: D16
    question: How are save refusals shown?
    answer: "Every refusal of the push rules, including the 507 storage cap, the 413 and 422 limits, change_locked, change_archived and a 503 from the store, shows on the save with what to do next and keeps the draft"
    by: user
    why: "Accepted recommendation (Q16)"
    rejected: []
  - id: D17
    question: How do artifacts show in the preview?
    answer: "A cited PNG, JPEG, GIF or WebP artifact shows inline through a short-lived presigned download, or from the browser's local copy while it is only in the draft. Every other type, SVG and HTML included, shows as a download link and never renders inline"
    by: user
    why: "Accepted recommendation (Q17, answered by number): SVG and HTML can carry script"
    rejected: []
  - id: D18
    question: How does the verify skill drive browser uploads?
    answer: "This change updates the verify skill's object-store setup so its bucket accepts uploads from the run's dashboard origin. If versitygw 1.11.0 cannot, the builder switches the skill to a store that can and that returns the checksum header the commit check needs"
    by: user
    why: "Accepted recommendation (Q18): without it no agent can drive the upload scenarios"
    rejected: []
  - id: D19
    question: What about the same member editing in two tabs?
    answer: "The tabs are treated like two members: the second save gets the conflict view of D4"
    by: agent
    why: "A draft lives in its page, and the base version is what decides a conflict"
    rejected: []
  - id: D21
    question: Where does the editor live?
    answer: "On the change's detail page, in an editing mode; no new URL"
    by: agent
    why: "The detail page already holds the files, History and the approve and move actions"
    rejected: ["a separate /edit page"]
  - id: D22
    question: Who owns a pending push started by a dashboard save, which has no key?
    answer: "The membership that saved. Only a dashboard save by that member resends or commits it, and the membership is checked again at commit; every API key's commit of it is 404, as another key's is today. The same body saved again by the same member while it is pending reuses it and gets fresh uploads for the digests still missing"
    by: agent
    why: "change-artifacts lets only the key that made a pending push commit or resend it, and a dashboard save has no key, so its saves with new artifacts could never commit"
    rejected: []
  - id: D23
    question: Who counts as the pusher of a dashboard-saved version under scenarios.approver other_member?
    answer: "The member who saved it, so that member cannot approve it"
    by: agent
    why: "add-change-states compares with the member whose key pushed the version; a dashboard save has no key, and other_member exists to stop self-approval"
    rejected: []
  - id: D24
    question: How does History tell a dashboard save from a push by a removed member, whose key is also gone?
    answer: "A version is marked as a dashboard save only when its key is null and its pusher membership still exists; a version with neither gets no mark"
    by: agent
    why: "Deleting a membership deletes its keys and nulls the version's key, so a null key alone would mark every push of a removed member; this needs no new field, as D1 asked"
    rejected: []
  - id: D25
    question: What does the detail page of a change with no version show?
    answer: "Its History panel with its moves and no file panel, plus the editor once a member in Backlog presses Write the change. An abandoned change with no version offers no Write the change and says why"
    by: agent
    why: "add-change-work-fields and add-server-change-validation show no History for such a change, which would hide its moves and the editor; a save in Abandoned is change_locked"
    rejected: []
  - id: D26
    question: How does the editor show a draft the dry run refuses with 422 or 413?
    answer: "Each field error shows with its path like a validation error, marked as one that will refuse the save. Save stays enabled"
    by: agent
    why: "The dry run applies the push body checks before validating, so a draft missing its id gets 422 instead of a result"
    rejected: []
  - id: D27
    question: What happens to an open draft when another member deletes the change?
    answer: "With unsaved edits the page shows a banner that the change was deleted and save will be refused, keeps the draft readable and copyable, and links to the board. Without unsaved edits it redirects as before"
    by: agent
    why: "A2: a redirect would lose the draft"
    rejected: []
  - id: D28
    question: Which artifact citations render inline in the preview?
    answer: "Only Markdown image syntax whose URL is exactly a citation of an artifact in the draft with a matching digest and a PNG, JPEG, GIF or WebP content type. Every other image follows the detail page's rule, and a citation in plain text stays text"
    by: agent
    why: "The detail page drops images whose URL is not http or https, and a citation is otherwise any token in the text"
    rejected: []
  - id: D29
    question: What content type does an added artifact declare when the browser gives none?
    answer: "The browser's type when it is a valid type/subtype, otherwise application/octet-stream, which shows as a download link"
    by: agent
    why: "Browsers report an empty type for many files, and the push refuses one that is not type/subtype"
    rejected: []
  - id: D30
    question: Where does the draft live, and does it survive a lost connection?
    answer: "The draft is held in the browser for the life of the page and survives a lost and restored connection; the server sees its text for preview and validation but stores none of it"
    by: agent
    why: "A2: a deploy or network drop reconnects the page, and a draft kept only on the server process would be lost without any leave warning"
    rejected: ["keep the draft only in the server-side page state"]
  - id: D31
    question: How are overlapping validations of the draft ordered?
    answer: "At most one validation runs per editor at a time, and a result is shown only for the draft text it validated; edits made meanwhile are validated next"
    by: agent
    why: "G3: a late answer for older text would show valid for text the draft no longer holds"
    rejected: []
  - id: D32
    question: Which differences does the conflict view show?
    answer: "Every file and artifact the latest version added, removed or changed since the draft's base. Keep my draft keeps the draft's whole set of files and artifacts, after the member has seen them"
    by: agent
    why: "A1: a save must not drop a spec file or artifact another member added without showing it"
    rejected: ["show changed files only"]
  - id: D33
    question: What does the editor do when its change was deleted, or deleted and created again?
    answer: "The page tracks the change it opened; once it sees the change deleted, it refuses to save and offers no Keep my draft, keeping the draft copyable"
    by: agent
    why: "The server knows a change only by its id, so a stale draft could otherwise become a version of an unrelated new change"
    rejected: []
  - id: D34
    question: What do the panels around an open editor show while others act?
    answer: "The version panel shows the draft's base version; the state, approval and History follow the latest refresh, and the save confirmation of D3 uses the latest state the page has"
    by: agent
    why: "The member must see which version the draft came from and the change's current state"
    rejected: []
  - id: D35
    question: What happens while a save runs?
    answer: "Save is disabled, the page shows each upload's progress, live refreshes do not interrupt it, and an upload whose presigned URL expires fails as an upload failure under D15"
    by: agent
    why: "A second press would open a second pending push that reserves bytes against the storage cap"
    rejected: []
  - id: D36
    question: What if the change is approved between the editor's last refresh and a save?
    answer: "The race is accepted: the save goes through and sends the change back to Ready for human as any push in Ready for agent does. The approving move and the withdrawal both stay in History. No expected-state check is added to the push"
    by: user
    why: "Accepted recommendation (Q19): the window is a second or two, the result is visible and reversible, and a push field would make this change one-way and need the CLI to learn it"
    rejected: ["an optional expected-state field on the push, refused with a 409 when the state differs"]
  - id: D37
    question: What does Cancel do to a draft with unsaved edits?
    answer: "It asks the member to confirm discarding the draft; without unsaved edits it closes the editor at once"
    by: agent
    why: "Found while building: Cancel is the other way to leave the editor, and A2 forbids losing an unsaved draft to one press"
    rejected: []
  - id: D38
    question: How many banners does an open editor keep?
    answer: "The 10 most recent, oldest dropped first"
    by: agent
    why: "Found while building: a busy project would otherwise stack banners without end above the draft"
    rejected: []
  - id: D39
    question: What does the conflict view show for a changed file the detail page gives no line diff?
    answer: "The latest version's whole text of that file, next to the draft"
    by: agent
    why: "Found while building: Files.compare skips a line diff over 262,144 bytes or 1,000 changed lines, and the member must still see the other save's text before replacing it (A1)"
    rejected: []
  - id: D40
    question: What do the Write the change templates preset?
    answer: "change.md has every field goodflows-change/2 requires, with size small, door two_way and every list empty. qa-scenarios.md has specs uncommitted and one placeholder Must scenario"
    by: agent
    why: "Found while building: D10 names the templates but not their defaults, and a member can save the door field without noticing its preset"
    rejected: []
  - id: D41
    question: What else holds while a save runs?
    answer: "The draft takes no edits to its files or artifacts, and an upload that sends no bytes for 60 seconds fails as an upload failure, as an expired presigned URL does"
    by: agent
    why: "Found while building: D35 names only Save and an expired URL, so a save could drop edits made while it ran, and a stalled upload would hang the save with no failure shown"
    rejected: []
  - id: D42
    question: How does the preview keep its presigned downloads safe and current?
    answer: "A non-image artifact's download is presigned as an application/octet-stream attachment and opens in a new tab, so an expired link never replaces the editor. While the editor is open, each preview URL is signed again once it is 5 minutes or half its lifetime old, whichever is shorter, even when the member makes no edit"
    by: agent
    why: "Found while building: D17 says short-lived presigned download only. A link presigned with the stored type opens SVG or HTML on the store's origin, and previews on a quiet page would expire"
    rejected: []
  - id: D43
    question: What does the page show for the version its address names while an editor is open?
    answer: "The version panel and History's Viewed mark stay on the draft's base whatever ?version the address names. When the base is not the latest, the notice says the draft builds on version N, version M is the latest and Save will show its changes as a conflict; a Write the change draft, once another save stores version M, says it builds on no stored version, version M is the latest and Save will show its changes as a conflict. The notice's link and History's version links change only the address, and the page says each shows that version once the editor closes. Closing the editor shows the version the address names"
    by: agent
    why: "Found while building: D34 keeps the version panel on the draft's base, so a version link followed while editing changes only the address, and the page must not look as if it moved to that version. A Write the change draft has base 0, no stored version, so without its own notice nothing but a banner said a version now exists"
    rejected: ["leave the editor or replace its base when a version link is followed"]
  - id: D44
    question: Does this change's copy of the Missing artifacts upload before the version exists requirement keep main's durable text?
    answer: "Yes: it starts from main's durable paragraph, so a repeated commit and a resend whose digests are all stored still answer with that commit's or the resend's status, version and replaced_version, carrying the change's current state and approved_version, and adds only D22's dashboard-save parts: the pending push belongs to the membership that saved it, and the same body saved again by that member while it is pending reuses it"
    by: user
    why: "tbrewer approved the recommendation (held question 1): \"Yes to all: 1-8 on add-change-state-commands and 1-5 on add-change-editing, ship both\". This delta predates the archive of add-change-states, and archiving it as written would drop main's durable text on what a repeated commit answers"
    rejected: []
  - id: D45
    question: Does this change's copy of the Dashboard writes are made as the signed-in member requirement keep main's durable text?
    answer: "Yes: it starts from main's durable paragraph, keeping /dashboard as the accounts page and key_id null on the moves list, and adds only the save to the list of dashboard writes and that a version it stores has the member as pusher and no key"
    by: user
    why: "tbrewer approved the recommendation (held question 2): \"Yes to all: 1-8 on add-change-state-commands and 1-5 on add-change-editing, ship both\". This delta predates the archive of add-change-board, and archiving it as written would drop main's durable text on where a removed member is sent and the key_id field"
    rejected: []
  - id: D46
    question: Does this change's copy of The detail page shows the version it opens requirement keep main's durable text?
    answer: "Yes: it starts from main's durable paragraph, keeping the stored validation errors and warnings, their full counts, null paths and the no-specs-uploaded notice, and changes only the ending for a change with no version to show its History panel and no file panel, as D25 decided"
    by: user
    why: "tbrewer approved the recommendation (held question 3): \"Yes to all: 1-8 on add-change-state-commands and 1-5 on add-change-editing, ship both\". This delta predates the archive of add-server-change-validation, and archiving it as written would drop main's durable text on how stored validation is shown"
    rejected: []
links:
  threads: ["https://ampcode.com/threads/T-01a247d3-57a7-72de-aed3-6517c67221e3"]
left_to_builder:
  - "Editor layout, the text box, and how the preview sits beside it, as long as every action works from the keyboard"
  - "How the browser hashes artifacts and drives the presigned uploads, as long as no artifact byte passes through the app server"
  - "Documenting the bucket CORS setting a deployment needs for dashboard uploads, which must allow the signed content-type and x-amz-checksum-sha256 headers, and letting the dashboard's content security policy connect to the object store's origin"
  - "How many uploads run at once"
  - "How the conflict view lays out the other save's changes, as long as each changed file shows its changes from the member's base"
  - "Updating the verify-goodflows stored-changes-dashboard feature file for editing, saving and uploads"
  - "Wording of every message a person reads, with the bar that each names the input or state at fault and what to do next"
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test"
---

## Why

tbrewer wants goodflows changes to work as project-management items with the server as the source of truth. add-change-board lets members run the board in the browser; this change lets them write a change's content there too.

## Context

The detail page shows a version's files read-only, with History and diffs, and refreshes on project events. A push takes `files`, `source` `{commit, branch, dirty}`, `base_version` and optional `artifacts`, with at most 100 files and 2 MiB of text, and text paths limited to `change.md`, `qa-scenarios.md`, `verification.md` and `specs/<capability>/spec.md`. A push declaring a digest the project does not store answers `202` with presigned uploads, and a commit stores the version once the objects are in the store. No configuration sets CORS on the bucket today, and the dashboard's content security policy allows connections only to its own origin, adding the object store's origin to `img-src` alone. The verify skill's object store is versitygw 1.11.0.

add-change-states adds `base_version` with `409 version_conflict`, locks pushes from In progress on, and moves a change pushed in Ready for agent back to Ready for human. add-server-change-validation adds the dry-run route and each version's stored validation. drive-change-state-from-change-requests adds the change request number to automatic moves. add-change-board makes dashboard writes as the signed-in member with no key and merges the stored-change feed requirement with the dashboard actor, which covers a dashboard save's `change_pushed` event. All four are approved and not built.

## Approaches

- **A, picked:** the page holds one draft of the whole change, and each save sends it as one push through the API's rules. Each version stays a consistent set of files; unsaved work lives only in the open page.
- **B:** save one file at a time. A change touching requirements and scenarios passes through versions where they disagree, and the first save in Ready for agent withdraws the approval before the rest is written.
