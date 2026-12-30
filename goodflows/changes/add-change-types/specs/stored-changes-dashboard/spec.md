## ADDED Requirements

### Requirement: The dashboard shows a change's type
Refs: D8, D9, G1, G2
Each board card, each list row, the detail page and the approve dialog SHALL show the change's type: on the detail page the opened version's, in the approve dialog the version's being approved, and for a change with no version the one it was created with. A move confirmed in a dialog whose change was deleted and created again under its id since the dialog opened SHALL be refused, changing nothing, even when the version number is the same; on the board and the list the dialog SHALL say the change was replaced, and the detail page SHALL do what *A change deleted while open redirects* requires.

## MODIFIED Requirements

### Requirement: Members create changes from the dashboard
Refs: D7, D8, G1
A New change button on the board and the list SHALL open a form for id, title, type, with `feature` selected, and an optional description that creates the change through the server's create rules, showing each refusal, including `change_exists`, on the field at fault. A created change SHALL open on its detail page in Backlog. The dashboard SHALL offer no action that deletes a change.

### Requirement: Members edit a change's files in the dashboard
Refs: D2, D8, G1
The detail page SHALL offer Edit on the latest version of a change in `backlog`, `ready_for_human` or `ready_for_agent` to any member of the account, opening an editor on the same page that holds a draft of every file and artifact of that version. A change in another state, and a page showing a version other than the latest, SHALL offer no Edit and say why, the latter linking to the latest version. A change in `backlog` with no version SHALL offer Write the change, which opens the editor with a draft for the change's type: a `change.md` in `goodflows-change/2` naming the change's id, with every field that format requires, `size` `small`, `door` `two_way`, every list empty and the change's description, when it has one, under `## Why`, naming the `type` when it is `fix` or `chore` and leaving the key out for a `feature`, and, except for a `chore`, a `qa-scenarios.md` intent set for that id with `specs` `uncommitted` and one placeholder Must scenario, storing nothing until the member saves; an abandoned change with no version SHALL offer neither and say why.

### Requirement: Members add and remove files in the draft
Refs: D8, G1
Add spec delta SHALL take a capability name and add `specs/<capability>/spec.md` with an `## ADDED Requirements` heading, refusing on its field a name whose path breaks the push path rule or already exists in the draft. A draft without `qa-scenarios.md` SHALL offer to add it, with the content *Members edit a change's files in the dashboard* gives a new `feature`. Any file other than `change.md` and `verification.md` SHALL be removable. `verification.md` SHALL be shown read-only and SHALL NOT be addable.
