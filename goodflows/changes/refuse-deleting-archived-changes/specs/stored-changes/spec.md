## RENAMED Requirements

- FROM: `### Requirement: A delete removes the change unless a change request links it`
- TO: `### Requirement: A delete removes the change unless a change request links it or it was archived`

## MODIFIED Requirements

### Requirement: A delete removes the change unless a change request links it or it was archived
Refs: D1, D2, D3, D4, D5, G1
`DELETE /api/v1/projects/:project/changes/:change_id` SHALL remove the change, every version and every recorded move, in any state, and answer `204`; an unknown id SHALL be `404`. While any change request of the project, in any state, has that `change_id`, it SHALL be refused with `409`, removing nothing, and the body SHALL list those change requests as number and state. When no change request has that `change_id` and the change has at least one version marked archived, stored by an archive push or marked by the migration of a change stored before states existed, in any state, it SHALL be refused with `409`, removing nothing, and the body SHALL be `errors: {error: "change_archived", archived_version, detail}`, where `archived_version` is the number of the change's latest archived version and `detail` names it. No key, role or route SHALL delete a change that has an archived version. A delete SHALL be serialized with creates, pushes, moves and change request opens of the same id: a change request committed before the delete commits makes it `409` as linked, an archive push committed before it makes it `409` as archived, and a create committed after it starts a new change in `backlog`.
