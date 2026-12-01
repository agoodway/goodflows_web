## MODIFIED Requirements

### Requirement: Change request pages are scoped to the account's projects
Refs: D2, D3, G1
The dashboard SHALL serve a change request list at `/dashboard/accounts/:account_slug/projects/:slug/change-requests` and a detail page at `/dashboard/accounts/:account_slug/projects/:slug/change-requests/:number`. Both MUST require a signed-in user who is a member of the account; every member, whatever their role, SHALL see them.

#### Scenario: Member opens the list
- **WHEN** a signed-in member with role `member` opens the change request list of project `web` in their account
- **THEN** the page shows `web`'s change requests

### Requirement: Members download verify run evidence from the dashboard
Refs: D2, D3, G1
`GET /dashboard/accounts/:account_slug/projects/:slug/verify-runs/:run_id/artifacts/:artifact_id` SHALL redirect a signed-in member of the account to a short-lived presigned download URL for that artifact of a `final` run. Presigned URLs MUST NOT appear in the detail page's HTML.

#### Scenario: Download evidence
- **WHEN** a member follows the download link of artifact `shot-3` of final run `3b9e…`
- **THEN** the server redirects to a presigned URL whose object has the artifact's declared SHA-256

### Requirement: The linked change id links to its stored change
Refs: D2, G1
On a change request's detail page, the change id SHALL link to the stored change's detail page at `/dashboard/accounts/:account_slug/projects/:slug/changes/:change_id` when the project has a stored change with that id, and SHALL stay plain text when it has none.

#### Scenario: Stored change
- **WHEN** a member opens change request 12, whose change id `add-login` is stored in project `web`
- **THEN** the change id links to `add-login`'s detail page

#### Scenario: No stored change
- **WHEN** a member opens a change request whose change id has no stored change in the project
- **THEN** the change id is plain text with no link

### Requirement: Unknown projects and change requests redirect
Refs: D2, D7, G1
A slug that names no project of the account, a number that names no change request of the project, or a number that is not a positive integer MUST redirect to the account's Projects page with the error flash `Change request not found` or `Project not found`, and MUST NOT show another account's data.

#### Scenario: Project of another account
- **WHEN** a signed-in user opens the change request list with their own account's slug and the slug of a project that belongs only to another account
- **THEN** they are redirected to their account's Projects page with the flash `Project not found`

#### Scenario: Unknown number
- **WHEN** a member opens change request 999 of a project that has 3 change requests
- **THEN** they are redirected to the account's Projects page with the flash `Change request not found`
