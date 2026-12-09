## ADDED Requirements

### Requirement: The board shows open changes in six columns
Refs: D1, D8, D9, D20, D21, D23, G1
The Changes page SHALL show a board with the columns Backlog, Ready for human, Ready for agent, In progress, In review and Done, holding the project's changes in those states. Every column but Done SHALL show its first 50 changes in the project's board order with Load more while more exist; Done SHALL show its 50 changes most recently moved into `done`, newest first, with a change that has no recorded move into `done` placed by its latest version's push time, or its creation time when it has none, then id, with Load more. Each card SHALL link to the change's detail page and show its id, its title as escaped plain text, its assignee's email or that it is unassigned, its priority, its tags each in its color with the name as escaped plain text, whether its latest version is valid, invalid or not validated, and each change request of the project with that `change_id` as number and state, linking to its page. The board SHALL take the list's tag, assignee and priority filters, kept in the URL as on the list. A project with no stored changes SHALL show the list's empty state with the New change button; a board whose filters match no change SHALL show its columns empty and name the filters.

### Requirement: Members move changes from the board and the detail page
Refs: D5, D6, D7, D13, D22, D28, D34, A1, G1
A member SHALL move a change by dragging its card to another column or by Move to on the card's menu or the detail page, which SHALL offer only the moves the server would allow given the change's state, whether it has a version and whether a linked change request is `draft` or `open`, and never the start move. A drag into Ready for human or Ready for agent of a change with no version SHALL send nothing and say it has no content yet. Sending a change back from `ready_for_agent`, abandoning and restoring SHALL open a dialog with an optional note before the move is sent. A drop into or out of In progress, In review or Done SHALL send nothing, return the card to its place and say that change requests drive those columns. Every move SHALL be sent through the server's move rules; a refused move SHALL change nothing, return the card to the place the server has for it and say which rule refused it. Abandon and restore SHALL be on the card's menu and the detail page. A move waiting on the server SHALL NOT block the rest of the board or its refreshes and SHALL NOT be sent again while it waits; a `503` SHALL be shown as a temporary failure to try again, not as a refusal. Closing the dialog of a move already sent SHALL NOT cancel it or send it again, and SHALL say so; the move's result, or the rule that refused it, SHALL then be shown as a message.

### Requirement: Approving from the dashboard names the version the member saw
Refs: D5, D25, D27, A2, G1
Dropping a card into Ready for agent, choosing it in Move to, or pressing Approve on the detail page SHALL open a dialog showing the change's latest version number, whether it is valid, invalid or not validated, and an optional note, and SHALL send the approving move only when the member confirms, naming the version the dialog showed. When that move is refused with `version_conflict`, the dialog SHALL show the new latest version and its validity and wait for the member to confirm again. When it is refused for validity or by the approver policy, the change SHALL keep its state and the dialog SHALL say why. The validity shown SHALL be the latest version's stored result. A detail page showing a version other than the latest SHALL offer no Approve and SHALL link to the latest version instead.

### Requirement: Members order the board
Refs: D9, D13, D14, D23, D32, G1
A member SHALL place a change by dragging its card within a column other than Done or by Move up or Move down, which Done SHALL NOT offer; a drop within Done SHALL send nothing, and the dashboard SHALL send a placement before or after the neighbouring card the member dropped it beside or moved it past, among the cards shown, filtered or not. A drop into another column at a given spot SHALL send the move and then the placement; a refused move SHALL send no placement, and a placement refused after the move succeeded SHALL leave the move, keep the card's old board order and tell the member. On the detail page, Move up and Move down SHALL place the change before the change directly above it, or after the one directly below it, in its column's board order, and SHALL NOT be offered for a change in Done or abandoned.

### Requirement: Members edit a change's fields inline
Refs: D11, D18, D26, D29, D33, G2
A member SHALL edit a change's title, assignee (any member of the account, or unassigned), priority and tags on its card and on its detail page, each sent through the server's field rules. Picking tags SHALL offer the project's tags and creating a new one. A picked tag renamed meanwhile SHALL stay picked under its new name. When the server refuses a tag list with `unknown_tag`, the dashboard SHALL read the project's tags again, send the list again without the names the project no longer has, and show the change's current tags with a message naming those tags as deleted. A picked tag the project deletes while the picker is open SHALL be unpicked, and the picker SHALL name it as deleted, whether a refresh or the server's `unknown_tag` refusal finds it. Creating a tag in the picker with the name of an existing tag, ignoring case, SHALL pick that tag.

### Requirement: Members manage the project's tags
Refs: D11, D19, G2
The dashboard SHALL serve a tags page at `/dashboard/accounts/:account_slug/projects/:slug/tags`, linked from the board, where a member creates, renames, recolours and deletes the project's tags under the server's tag rules. Deleting a tag SHALL first show how many changes carry it and delete it only when the member confirms. Tag names SHALL be shown as escaped plain text.

### Requirement: Members create changes from the dashboard
Refs: D10, N2, G2
A New change button on the board and the list SHALL open a form for id and title that creates the change through the server's create rules, showing each refusal, including `change_exists`, on the field at fault. A created change SHALL open on its detail page in Backlog. The dashboard SHALL offer no action that deletes a change.

### Requirement: Dashboard writes are made as the signed-in member
Refs: D2, D3, D15, D30, D31, A1, A3, G3
Every create, move, placement, field edit and tag change from the dashboard SHALL be allowed to any member of the account, whatever their role, except the approving move, which SHALL follow `scenarios.approver` applied to the signed-in member's membership. Each SHALL check the membership when it runs; a user no longer a member of the account SHALL have nothing written and be sent to their accounts page, `/dashboard`, which opens an account they still belong to. Each SHALL be credited to the member's membership with no key: the move it records SHALL read `key_id` null on the change's moves list, and the event it records SHALL have `actor` with the member's `user_id`, `key_id` null and `channel` `dashboard`.

### Requirement: The board stays fast
Refs: D12, D17
For a project with 10,000 stored changes spread over every state, the board's first full render SHALL take under 1 second as the median of 5 loads on the isolated server the verify skill launches.

## MODIFIED Requirements

### Requirement: Changes pages are scoped to the account's projects
Refs: D1, D19, D24
The dashboard SHALL serve the Changes board at `/dashboard/accounts/:account_slug/projects/:slug/changes`, the Changes list at the same path with `?view=list`, any other `view` showing the board, the tags page at `/dashboard/accounts/:account_slug/projects/:slug/tags`, and a change detail page at `/dashboard/accounts/:account_slug/projects/:slug/changes/:change_id`, which shows the latest version, or version `N` with `?version=N`. Each MUST require a signed-in user who is a member of the account; every member, whatever their role, SHALL see them.

### Requirement: The overview shows a Changes card
Refs: D16
The project overview SHALL show a Changes card with the number of stored changes in each of `backlog`, `ready_for_human`, `ready_for_agent`, `in_progress`, `in_review` and `done`, the 5 most recently updated changes in any of the first five of those states, each linking to its detail page, and a link to the board. A project with no stored changes SHALL show the empty state of the list in the card; a project with stored changes but none in those five states SHALL show their counts as 0 and say that no change is open.

### Requirement: Pages update on project events
Refs: D12
While a member has a Changes page, the tags page or the project overview open, a committed project event for that project SHALL refresh it without a reload within 2 seconds of the event. A refresh MUST keep the board's or list's filters and the cards or rows already loaded, the version being viewed, which files are expanded, and the contents of an open dialog. A detail page opened without `?version` SHALL show the new latest version after a push; one opened with `?version=N` SHALL keep showing version N.

### Requirement: The list has empty states
Refs: D10, D20
A project with no stored changes SHALL show an empty state with the New change button that explains creating a change with it or through the API and then pushing its files, and SHALL name no goodflows release. When the filter matches nothing in a project that has stored changes, the page SHALL show an empty state naming the filter.

### Requirement: Unknown projects, changes and versions redirect
Refs: D24
A slug that names no project of the account MUST redirect to the account's Projects page with a not-found flash. A change id with no stored change in the project, or a `version` that is not a positive integer or names no stored version of the change, MUST redirect to the project's Changes board with a not-found flash. No Changes page SHALL show another account's data.

### Requirement: A change deleted while open redirects
Refs: D24
When the change a member has open on its detail page is deleted, the page SHALL redirect to the project's Changes board with a flash saying the change was deleted. A change deleted and created again before the page refreshes SHALL count as deleted.

## REMOVED Requirements

### Requirement: The Changes pages write nothing
Refs: D2
Members now create, move, place and edit changes and manage tags from the dashboard.
