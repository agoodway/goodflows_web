---
format: qa-scenarios/2
source: intent
change: "accept-covering-scenarios-after-approval"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "An added covering scenario is credited with the change approval"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "A set only adds scenarios when everything approved stays the same"
        scenario: "Scenario appended after the last approved one"
      - capability: "qa-scenario-sets"
        requirement: "Added scenarios cover requirements of the reference version"
        implied: true
      - capability: "qa-scenario-sets"
        requirement: "A change approval follows the approved change's bytes"
        implied: true
      - capability: "qa-scenario-sets"
        requirement: "The upload says whether the change approval was recorded"
        implied: true
      - capability: "qa-scenario-sets"
        requirement: "Decisions record their channel"
        implied: true
  - id: 2
    name: "The exact approved file is still credited, with nothing added"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "A change approval follows the approved change's bytes"
        implied: true
      - capability: "qa-scenario-sets"
        requirement: "The upload says whether the change approval was recorded"
        implied: true
      - capability: "qa-scenario-sets"
        requirement: "Decisions record their channel"
        implied: true
  - id: 3
    name: "An edited approved scenario sent with its old digest is not credited"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "Section digests match the scenario IDs"
        implied: true
      - capability: "qa-scenario-sets"
        requirement: "A change approval follows the approved change's bytes"
        implied: true
  - id: 4
    name: "A demoted scenario or a changed intro is not credited"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "A set only adds scenarios when everything approved stays the same"
        implied: true
  - id: 5
    name: "An added scenario outside the approved deltas is not credited"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "Added scenarios cover requirements of the reference version"
        implied: true
  - id: 6
    name: "An added scenario nested in an approved one is not credited"
    priority: should
    covers:
      - capability: "qa-scenario-sets"
        requirement: "A set only adds scenarios when everything approved stays the same"
        implied: true
  - id: 7
    name: "A second addition is measured against the approved version"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "The upload says whether the change approval was recorded"
        implied: true
  - id: 8
    name: "A set the check refuses is still stored"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "The server parses only the front matter"
        implied: true
      - capability: "qa-scenario-sets"
        requirement: "Only the dashboard and the only-adds check read a set's body"
        implied: true
  - id: 9
    name: "An archive push with an added covering scenario is accepted"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "An archive push stores the build's final version"
        implied: true
  - id: 10
    name: "An archive push that edits an approved scenario is refused"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "An archive push stores the build's final version"
        implied: true
      - capability: "stored-changes"
        requirement: "A push names the version it was written against"
        implied: true
  - id: 11
    name: "A second archive push is measured against the approved version"
    priority: should
    covers:
      - capability: "stored-changes"
        requirement: "An archive push stores the build's final version"
        implied: true
  - id: 12
    name: "The change request page lists scenarios added after the approval"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "The detail page lists decisions on each set"
        implied: true
  - id: 13
    name: "A project with a second approver credits only exact files but still archives additions"
    priority: must
    covers:
      - capability: "qa-scenario-sets"
        requirement: "A change approval follows the approved change's bytes"
        implied: true
      - capability: "stored-changes"
        requirement: "An archive push stores the build's final version"
        implied: true
---

# QA: accept-covering-scenarios-after-approval

Run these against the isolated server the verify skill launches, on a project with a specs snapshot uploaded and the default `scenarios.approver`. Use two disposable keys of the account: K, which pushes and approves stored changes, and K2, which uploads scenario sets. Unless a scenario says otherwise, start from this state: stored change `add-x` has version 1 with a spec delta for capability `exports` whose `## ADDED Requirements` holds `Export is audited`, and its `qa-scenarios.md` is file F, with scenario `1. Export writes an audit entry (Must)` covering that requirement and scenario `2. Export of an empty list (Should)`. Version 1 has been moved to Ready for agent with K, and change request 1 links `add-x`. "Upload" means `POST .../change-requests/1/scenario-sets` with `"approval": "change"` and a `sections` digest per scenario computed from the file's bytes, as the goodflows CLI computes them.

## Scenarios

### 1. An added covering scenario is credited with the change approval (Must)

1. Write F+3: F with scenario `3. Export of a deleted user (Must)` appended after scenario 2, the last section, with one blank line before its heading, and added to the end of the front matter's `scenarios`, covering `exports` / `Export is audited` with `implied: true`. Upload F+3 with K2.
   - Expect: status `201`, and `change_approval` is `{"recorded": true, "added": ["3"]}` with no `reason`.
2. Read the new intent version with its decisions.
   - Expect: one `approve` decision with `channel` `change` whose `change` is `{"id": "add-x", "version": 1, "added": ["3"]}`, attributed to K's member, and the version reads `approved` true.

### 2. The exact approved file is still credited, with nothing added (Must)

1. Upload F unchanged with K2, with every `sections` digest replaced by the SHA-256 of the empty string.
   - Expect: status `201`, and `change_approval` is `{"recorded": true, "added": []}`, as an exact file is credited whatever digests were sent.
2. Read the version's decisions.
   - Expect: the `change` decision has `change` `{"id": "add-x", "version": 1, "added": []}`.

### 3. An edited approved scenario sent with its old digest is not credited (Must)

1. Write F': F+3 with one step of scenario 1 reworded. Upload F' with K2, sending for scenario 1 the digest of scenario 1's section in F, not in F'.
   - Expect: status `201`, `change_approval` is `{"recorded": false, "reason": "content_differs"}`, and the new digest has no decision.
2. Upload F' again with every digest computed from F' itself.
   - Expect: `change_approval` is `{"recorded": false, "reason": "content_differs"}` again.

### 4. A demoted scenario or a changed intro is not credited (Must)

1. Upload F+3 with scenario 1's front matter priority changed to `should` and its heading to `(Should)`.
   - Expect: `change_approval` is `{"recorded": false, "reason": "content_differs"}` and no decision is recorded.
2. Upload F+3 with one extra sentence in the intro paragraph above `## Scenarios`.
   - Expect: `change_approval` is `{"recorded": false, "reason": "content_differs"}` and no decision is recorded.
3. Upload F+3 with the `specs` value changed to another commit SHA.
   - Expect: `change_approval` is `{"recorded": false, "reason": "content_differs"}`.

### 5. An added scenario outside the approved deltas is not credited (Must)

1. Upload F with an added scenario 3 that has no `covers`.
   - Expect: `change_approval` is `{"recorded": false, "reason": "content_differs"}`.
2. Upload F with an added scenario 3 covering `exports` / `Export is fast`, a requirement no delta of version 1 holds.
   - Expect: `change_approval` is `{"recorded": false, "reason": "content_differs"}`, and neither upload's digest has a decision.

### 6. An added scenario nested in an approved one is not credited (Should)

1. Upload F with `#### 3. Retry` and its steps written inside scenario 1's `###` section, and scenario 3 added to the front matter with valid `covers`.
   - Expect: `change_approval` is `{"recorded": false, "reason": "content_differs"}`.

### 7. A second addition is measured against the approved version (Must)

1. Upload F+3, which is credited as in scenario 1.
2. Upload F+3+4: F+3 with scenario `4. Export of a renamed user (Could)` added, covering `exports` / `Export is audited`.
   - Expect: `change_approval` is `{"recorded": true, "added": ["3", "4"]}`.

### 8. A set the check refuses is still stored (Must)

1. Upload F' from scenario 3 with K2, then list the intent set's versions.
   - Expect: the upload answered `201`, and the list holds a version with F''s digest and its scenarios as F''s front matter lists them.

### 9. An archive push with an added covering scenario is accepted (Must)

1. Move `add-x` to In progress with K, then push its files as an archive push with `verification.md` and F+3 as `qa-scenarios.md`.
   - Expect: status `201`, a new version marked archived, the change still `in_progress`, and no new move in `/transitions`.

### 10. An archive push that edits an approved scenario is refused (Must)

1. With `add-x` In progress, archive-push F' (scenario 1 reworded, scenario 3 added).
   - Expect: status `422` with an error on `files.qa-scenarios.md`, and the change's latest version number is unchanged.
2. Archive-push F with scenario 2 removed.
   - Expect: status `422` on `files.qa-scenarios.md`, and nothing is stored.

### 11. A second archive push is measured against the approved version (Should)

1. Archive-push F+3, then archive-push F+3+4.
   - Expect: both answer `201`, and the second is the change's archived version.
2. Archive-push F+4: F with only scenario 4 added, leaving out scenario 3 from the earlier archive.
   - Expect: status `201`, because F+4 only adds to version 1's F, whatever the earlier archived versions held.

### 12. The change request page lists scenarios added after the approval (Must)

1. Upload F with K2, then upload F+3 with K2, so each digest has a change approval.
2. Open change request 1's page in the dashboard while F+3 is current.
   - Expect: the intent set's decision reads as an approval with change `add-x` v1, moved to Ready for agent by K's member, and lists scenario `3` as added after the approval.
3. Upload F again, which makes F current, and reload the page.
   - Expect: the change approval shows no list of added scenarios.

### 13. A project with a second approver credits only exact files but still archives additions (Must)

1. Set the project's policy `scenarios.approver` to `other_member`. Create change `add-y`, push F with `change: "add-y"` as its version 1 using K (member M), move it to Ready for agent with the second member's key, and open change request 2 linking `add-y` with K.
2. Upload F+3 (with `change: "add-y"`) to change request 2 with K2.
   - Expect: status `201`, `change_approval` is `{"recorded": false, "reason": "content_differs"}`, and F+3's digest has no decision.
3. Upload F unchanged with K2.
   - Expect: `change_approval` is `{"recorded": true, "added": []}`.
4. Move `add-y` to In progress and archive-push F+3 with `verification.md`.
   - Expect: status `201` and a new version marked archived.
5. Upload F+3 to change request 2 again, so it is current.
   - Expect: `change_approval` is `{"recorded": false, "reason": "content_differs"}` and F+3's digest still has no decision.
6. Approve F+3's digest with the second member's key, then set `scenarios.approver` back to `any`.
   - Expect: the version reads `approved` true, with a decision of `channel` `cli`.
