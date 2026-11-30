## MODIFIED Requirements

### Requirement: Changes pages are scoped to the account's projects
Refs: D2, D3, G1
The dashboard SHALL serve a Changes list at `/dashboard/accounts/:account_slug/projects/:slug/changes` and a change detail page at `/dashboard/accounts/:account_slug/projects/:slug/changes/:change_id`, which shows the latest version, or version `N` with `?version=N`. Both MUST require a signed-in user who is a member of the account; every member, whatever their role, SHALL see them.
