## ADDED Requirements

### Requirement: Service identities start without access
Refs: G1, D1, D2, D12, D13
Only signed-in human account owners and admins SHALL manage service identities, grants and assignments in their account. Creation takes a trimmed, nonblank name of at most 40 characters, unique ignoring case within the account, and an optional purpose of at most 120 characters. It SHALL create one non-promotable service membership with no email, password, browser login, API keys, other memberships, assignments or grants. Service identities cannot administer accounts or credentials. Pages that name members show a service identity as "<name> (service account)", and it is never offered as an assignee of a stored change.

### Requirement: Project assignments bound consent
Refs: G1, D2, D3, D9, D11
The dashboard SHALL allow assigning one active project at a time, editing its role and removing access. Default to read only (mcp:read). Orchestrator additionally permits mcp:write, mcp:decide and mcp:webhooks within current policy. Canceling assignment leaves the identity intact. Before saving show old and new access, any displaced orchestrator, policy version change and counts of affected connections, connections ending and hooks to stop. Require explicit confirmation of replacement. Stale reviews SHALL require review again without partial effects.

### Requirement: Consent separates actor from approver
Refs: G1, D1, D2, D9, D11
On the account MCP authorization-code flow with PKCE, GoodFlows SHALL default to the person on every request. Only an owner or admin may choose one active service with active assignments. Offer only its active assigned projects, initially unchecked. Require one or more projects and at least one allowed scope per selected project. Reset project choices on actor change. Show client, destination, return host, actor, approver and each selected project's scopes and policy limits. Explain shared connector access for Grok. Bind the entire selection to the request, client, resource and person. Reject forgery, replay, denial or stale authority before issuance without partial grants. Issue tokens for the service user only. Keep choices separate from personal consent memory. Record authorizer, client, service and original project permissions durably even if the authorizer leaves.

### Requirement: Layout follows available width
Refs: G1, D5
Above 720 CSS px the dashboard SHALL show service details and grants beside the account list and activity, and consent choices beside the summary. At 720 px or less stack management and guide consent through identity, permissions and review with Back and Deny. Preserve selections and mobile step across resizing. Name the actor on the final allow button.

### Requirement: Every service call stays inside its grant
Refs: G1, D1, D2, D9, D11
GoodFlows SHALL check the active account, service and grant on every call, including each batch item and existing sessions. Return only live authorized projects with read access from list_projects. Resolve each target, including indirect IDs, against its own active project, live grant entry, assignment, tool scopes and current policy. Hide out-of-scope data and refuse unauthorized writes without effects. Never grant policy writes, service management, REST or other account access. Attribute decisions and events to the service user via MCP. At issuance and refresh, OAuth `scope` SHALL report the union of live entries solely as a summary. Refresh preserves client, resource, service and surviving project permissions even after the approver leaves. Adding or restoring a project or scope requires fresh consent. Never combine permissions across projects or connections.

### Requirement: A grant can end independently
Refs: G1, D1, D6, D9, D11, D19
Admins and owners SHALL see roles, activity and connections with approver, client and per-project scopes, state and webhook status. Allow removing one project from one connection without changing assignments or sibling connections. Loss of an assignment, a role change or project deletion SHALL remove that project from all affected grants. Archiving hides the project from service calls but preserves entries and existing webhook delivery rules. Unarchiving cannot revive a removed entry.

Each removal immediately ends only that entry's access, pending setup, sends and retries. Existing tokens and refresh continue for surviving entries. Removing the last project or revoking the connection ends the whole grant including access and refresh tokens and all remaining entries. Suspension or permanent revocation ends all grants. Resume retains assignments but requires fresh consent. Permanent revocation clears assignments and applicable policy selections and cannot be undone. Retain actor history. Recheck authority before writes and sends so stale sessions, outstanding codes and racing refresh cannot restore ended access. Already dispatched requests may finish. An operator can end every active service grant before rolling back past this release. Each ends as a revoked connection does, with its tokens, entries and subscriptions, and its activity names the operator and the reason.
