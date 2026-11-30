## MODIFIED Requirements

### Requirement: The project overview is scoped to the account
Refs: D2, D3, G1
The dashboard SHALL serve a project overview at `/dashboard/accounts/:account_slug/projects/:slug`. It MUST require a signed-in user who is a member of the account, and every member, whatever their role, SHALL see it. A slug that names no project of the account MUST redirect to the account's Projects page with the error flash `Project not found` and MUST NOT show another account's data.

#### Scenario: Member opens the overview
- **WHEN** a signed-in member with role `member` opens the overview of project `web` in their account
- **THEN** the page shows `web`'s slug, its default branch, its Change requests card, below it its Changes card and below that its Runs card

#### Scenario: Project of another account
- **WHEN** a signed-in user opens the overview with their own account's slug and the slug of a project that belongs only to another account
- **THEN** they are redirected to their account's Projects page with the flash `Project not found`
