---
format: goodflows-change/2
id: refuse-deleting-archived-changes
size: small
door: one_way
capabilities: [stored-changes]
depends_on: []
goals:
  - {id: G1, text: "A change whose archive summary in a repository names one of its versions can never be deleted from the server"}
non_goals:
  - {id: N1, text: "A way for anyone, admins included, to delete or purge an archived change; a project holding an unlinked archived change therefore stays undeletable until a later purge change"}
  - {id: N2, text: "Changing the goodflows CLI: change delete keeps its local summary check and quotes the server's 409 body, detail included, for the new refusal"}
anti_goals:
  - {id: A1, text: "A delete that removes a version an archive summary file points at"}
decisions:
  - id: D1
    question: Which deletes does the guard refuse?
    answer: Every delete of a change that has at least one version marked archived (stored by an archive push, or marked by the migration of a change stored before states existed), in any state, whether or not a change request links the change
    by: user
    why: "Accepted recommendation: the repository's summary file points at the archived version, so that version must outlive any delete"
    rejected: []
  - id: D2
    question: What does the refusal answer?
    answer: "409 with errors.error change_archived, errors.archived_version holding the latest archived version's number, and an errors.detail that names that version"
    by: user
    why: "Accepted recommendation: today's linked 409 has no error code, so a code lets the CLI and the skills tell the two refusals apart"
    rejected: [reuse the linked 409's body with an empty change request list]
  - id: D3
    question: Which refusal wins when a change request links the change and the change also has an archived version?
    answer: The linked 409, unchanged; the archived 409 is sent only when no change request links the change
    by: user
    why: "Accepted recommendation: it keeps today's answer for every delete that is refused today"
    rejected: []
  - id: D4
    question: Can anyone override the guard?
    answer: No route, role or key deletes a change that has an archived version, admins and account owners included
    by: user
    why: "Accepted recommendation: an override would bring back the dangling summary the guard exists to prevent; a purge for admins is a later change (N1)"
    rejected: [an admin-only override]
  - id: D5
    question: How does the guard behave under concurrency?
    answer: The delete checks for an archived version inside the lock on the change id it already takes, so an archive push that commits before the delete makes it 409, and a refused delete removes nothing and records no event
    by: user
    why: "Accepted recommendation: the delete is already serialized with pushes of the same id, so the check reads a settled answer"
    rejected: []
left_to_builder:
  - "How the OpenAPI document describes the delete's 409, as long as it covers both bodies, the linked one and change_archived"
  - "Wording of the 409's errors.detail, as long as it names the change and the latest archived version and says an archived change cannot be deleted"
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test"
---

## Why

`goodflows change archive` replaces a change's directory in the repository with a summary file that names the change's archived version on the server. If the server deletes that change, the summary points at nothing, and an agent that reads it can no longer find what was built. The CLI refuses its own `change delete` when the checkout has a summary, but any other client, or a checkout without the summary, can still delete the change through the API.

## Context

`DELETE /api/v1/projects/:project/changes/:change_id` removes the change, every version and every move. It already answers `409` while any change request links the change, listing those change requests, and it runs under the lock on the change id that creates, pushes, moves and change request opens take. A change archived the normal way has a merged change request, so it is already safe. The gap is a change with an archived version and no linked change request: a person can approve a change, start it and make an archive push through the API without ever opening a change request. Each stored version carries an `archived` flag, set only for a version stored by an archive push. The dashboard has no delete; only the API route deletes a change.

## Approaches

- Refuse with `409` when the change has any archived version (picked). One more check in the delete transaction, and the version the summary names can never disappear.
- Allow the delete with an explicit force option. This adds a public flag, which D4 rules out.
- Hide the change instead of deleting it. Every list and read path would have to learn about hidden rows, which costs far more than the gap is worth.
