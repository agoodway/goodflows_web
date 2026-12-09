## MODIFIED Requirements

### Requirement: The Changes list filters and pages changes
Refs: D12, D31
The list SHALL show the project's stored changes by latest push time, or creation time for a change with no version, newest first, 50 per page, with a Load more button while more exist. A filter SHALL select Open (state `backlog`, `ready_for_human`, `ready_for_agent`, `in_progress` or `in_review`, the default), Done, Abandoned or All, kept in the URL as `?state=open|done|abandoned|all`; any other value SHALL be treated as Open.

### Requirement: List rows show each change and its linked change requests
Refs: D12, D20
Each row SHALL link to the change's detail page and show the change id, its title as escaped plain text, its state, size, door, capabilities, latest version number, latest push time, and every change request of the project with that `change_id`, as number and state, each linking to its change request page. A change with no version SHALL show its id, title and state and say it has no content yet.

### Requirement: The overview shows a Changes card
Refs: D12
The project overview SHALL show a Changes card with the number of stored changes in each of `backlog`, `ready_for_human` and `ready_for_agent`, the 5 most recently pushed or created changes in those states, each linking to its detail page, and a link to the Changes list. A project with no stored changes SHALL show the empty state of the list in the card; a project with stored changes but none in those states SHALL show the three counts as 0 and say that no change waits to be built.

### Requirement: The detail page shows the version it opens
Refs: D12, D20, D31
The detail page SHALL show the change id, its title as escaped plain text, its state, and the approval that stands: the `approved_version`, the membership that made the approving move and its time, or that no approval stands. For the version it opens it SHALL show the version number, whether it is archived and whether it is approved, size, door, capabilities, depends_on, the source commit, the source branch, whether the checkout was dirty, the pusher's email and the push time. A field stored as null SHALL be shown as not given, a capabilities or depends_on list stored empty as none, a null commit as no commit and a null branch as a detached HEAD. Each depends_on id SHALL link to that stored change when the project has it. A version that is not the latest SHALL say so and link to the latest. A change with no version SHALL show its id, title and state, say it has no content yet, and show no file or History panel.

### Requirement: The History panel lists versions
Refs: D12
The detail page SHALL have a History panel listing the change's versions newest first, 50 at a time with Load more, each with its number, whether it is approved or archived, push time, pusher and source commit, and marking the version being viewed. Each entry SHALL link to that version with `?version=N`, except the latest, which SHALL link to the page without `?version`.

### Requirement: The list has empty states
Refs: D39
A project with no stored changes SHALL show an empty state that explains creating a change through the API and then pushing its files, and SHALL name no goodflows release. When the filter matches nothing in a project that has stored changes, the page SHALL show an empty state naming the filter.

### Requirement: A change deleted while open redirects
Refs: D1
When the change a member has open on its detail page is deleted, the page SHALL redirect to the project's Changes list with a flash saying the change was deleted. A change deleted and created again before the page refreshes SHALL count as deleted.
