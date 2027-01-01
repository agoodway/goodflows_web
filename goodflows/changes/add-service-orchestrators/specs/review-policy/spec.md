## ADDED Requirements

### Requirement: Policy and service assignments change together
Refs: G1, D2, D3, D9, D11, D21
Every policy writer including REST, CLI and MCP SHALL treat naming an active service member as assigning it orchestrator on that project. Reject newly naming a suspended, revoked or foreign service. While service access is off, every policy write, from the dashboard page, REST, CLI or MCP, refuses to newly name a service account as orchestrator, with an error that says service access is off and to ask an operator to turn it on. The service accounts page shows a notice that service access is off. Replacing or clearing the selection removes the outgoing service assignment unless explicitly demoting it to read only. Replacing a human never removes their membership. Assignment edits SHALL update only orchestrator.user_id when that selection changes, preserving unrelated policy settings. Commit the assignment, versioned policy change and removal of only that project's entries across all grants for changed roles atomically. Reject conflicting stale writes under existing policy version rules. Unchanged roles and exact retries SHALL NOT invalidate grants. Existing human selections remain valid.

## MODIFIED Requirements

### Requirement: The member chooses mcp:policy on the consent screen
Refs: G1, D1, D9, D11
For personal consent the consent screen SHALL offer `mcp:policy` as a checkbox of its own for every client, under the same rules as the `mcp:decide` checkbox: when it starts ticked, when an earlier choice counts, and what the issued and refreshed tokens carry. The two boxes SHALL be independent: choosing or remembering one SHALL NOT change the other. Service consent SHALL never offer or issue `mcp:policy`.
