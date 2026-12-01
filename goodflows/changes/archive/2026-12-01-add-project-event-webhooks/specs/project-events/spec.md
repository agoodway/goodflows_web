## ADDED Requirements

### Requirement: The feed filters by change request
Refs: D9, G2
`GET /api/v1/projects/:project/events` SHALL accept an optional `change_request`, a change request number of the project, and then return only events whose `number` is that change request, with `after`, `limit`, `wait` and the retention `410` behaving as they do without it. A value that is not a positive integer, or names no change request of the project, MUST return `422` on `change_request`.

### Requirement: A filtered read moves its cursor past the events it skips
Refs: D8, D21, D23, D26, G2
With `change_request`, when the page holds `limit` events, `next_cursor` SHALL be the id of the last returned event. Otherwise it SHALL be the highest of `after`, the last returned event's id and the project's newest event id as read no later than the page itself, so it never falls below `after`; it SHALL be `after` when there is none of the other two, and null when there is none of the three. A filtered read MUST NOT move the cursor past a matching event it did not return. Without `change_request`, `next_cursor` SHALL keep today's rule. A long-poll with `change_request` SHALL return as soon as a matching event commits, or with an empty page when `wait` passes.

#### Scenario: Only other change requests' events arrive
- **WHEN** a client reads with `change_request=42`, `after=100` and `wait=0`, and events 101 to 103 all belong to change request 43
- **THEN** the API responds `200` with empty `data` and `next_cursor` 103

### Requirement: The feed's change request filter is in the OpenAPI document
Refs: G2
The OpenAPI document SHALL describe the event feed's `change_request` parameter and its `422`.
