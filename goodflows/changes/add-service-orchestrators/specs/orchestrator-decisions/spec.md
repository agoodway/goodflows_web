## ADDED Requirements

### Requirement: Handoff preserves original merge authority records
Refs: G1, D4
Changing orchestrators SHALL leave recorded merge approvals and answers intact under their original authors. The successor cannot overwrite or inherit the first approval. When it no longer counts under current policy, the review UI SHALL identify the original author and tell the builder to obtain a person's merge approval. This does not add a lease or merge-report prerequisite.

## MODIFIED Requirements

### Requirement: The member chooses mcp:decide on the consent screen
Refs: G1, D2, D9, D11, D14, D16
For personal consent the consent screen SHALL offer `mcp:decide` as a checkbox for every client, whether or not the client asked for it, and SHALL list the other scopes the client asked for, except those it offers as a checkbox of their own. When the member allows the request, the issued tokens SHALL carry `mcp:decide` if and only if the box is ticked, together with the listed scopes and those of the other ticked boxes, and the token response's `scope` SHALL name exactly the scopes granted. A refreshed token SHALL carry those same scopes, whatever scopes the refresh request names. For personal consent the box SHALL start ticked when the client asked for `mcp:decide`, or when the member granted it the last time they allowed this client for this account, and unticked otherwise; an earlier choice SHALL NOT tick it for the shared local client, nor for a client whose remembered consent the server dropped because its metadata added a redirect address. The screen SHALL be shown for every authorization request, also when the member allowed the client before. A request that would grant no scope, such as one for `mcp:decide` alone with no box ticked, SHALL NOT be allowed: no code is issued, and the member can tick a box or deny.

For each selected project independently, service consent SHALL offer read and write only within the requested scopes and role, individually deselectable, and ticked when the project is selected. Offer decision and webhook checkboxes only to orchestrators and only when the client asked for those scopes, independently and initially off even if requested. Issue only selected scopes. For personal consent omit `mcp:webhooks` before listing or granting scopes even when explicitly requested. Keep eligible scopes and refuse issuance if none remain selected.
