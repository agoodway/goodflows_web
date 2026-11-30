## MODIFIED Requirements

### Requirement: Run pages are scoped to the account's projects
Refs: D2, D3, G1
The dashboard SHALL serve a run list at `/dashboard/accounts/:account_slug/projects/:slug/runs` and a run detail page at `/dashboard/accounts/:account_slug/projects/:slug/runs/:run_id`. Both MUST require a signed-in member of the account; every member, whatever their role, SHALL see them. Both pages write nothing.

#### Scenario: Member opens the run list
- **WHEN** a signed-in member with role `member` opens the run list of project `web` in their account
- **THEN** the page shows `web`'s workflow runs
