## MODIFIED Requirements

### Requirement: List rows show each change and its linked change requests
Refs: D12, D19
Each row SHALL link to the change's detail page and show the change id, its title as escaped plain text, its state, whether its latest version is valid, invalid or not validated, size, door, capabilities, latest version number, latest push time, and every change request of the project with that `change_id`, as number and state, each linking to its change request page. A change with no version SHALL show its id, title and state and say it has no content yet.

### Requirement: The detail page shows the version it opens
Refs: D12, D21
The detail page SHALL show the change id, its title as escaped plain text, its state, and the approval that stands: the `approved_version`, the membership that made the approving move and its time, or that no approval stands. For the version it opens it SHALL show the version number, whether it is archived and whether it is approved, whether it is valid, invalid or not validated, each of its validation errors and warnings with its path as escaped plain text, the snapshot commit it was validated against, size, door, capabilities, depends_on, the source commit, the source branch, whether the checkout was dirty, the pusher's email and the push time. A field stored as null SHALL be shown as not given, a capabilities or depends_on list stored empty as none, a null commit as no commit and a null branch as a detached HEAD. Each depends_on id SHALL link to that stored change when the project has it. A version that is not the latest SHALL say so and link to the latest. A change with no version SHALL show its id, title and state, say it has no content yet, and show no file or History panel.
