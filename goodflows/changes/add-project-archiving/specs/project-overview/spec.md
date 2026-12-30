## MODIFIED Requirements

### Requirement: The overview links to project settings and the public page
Refs: D41, D7
The project overview header SHALL link to the project's Settings page at `/dashboard/accounts/:account_slug/projects/:slug/settings`. When the project's `visibility` is `public`, the overview header SHALL also show a `Public` status indicator and, while the project is not archived, a link to `/p/:account_slug/:slug`; when `visibility` is `private` or the project is archived, the overview SHALL NOT link to `/p/:account_slug/:slug`.
