## MODIFIED Requirements

### Requirement: The Changes card summarizes active stored changes
Refs: D16
The Changes card SHALL show the number of the project's stored changes in each of `backlog`, `ready_for_human`, `ready_for_agent`, `in_progress`, `in_review` and `done`, the 5 most recently updated changes in any of the first five of those states, each linking to its detail page, and a link to the Changes board. A project with no stored changes SHALL show the list's empty state in the card. A project with stored changes but none in those five states SHALL show their counts as 0 and say that no change is open.
