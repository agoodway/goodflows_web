## ADDED Requirements

### Requirement: The overview links to project settings and the public page
Refs: G1, D15
The project overview header SHALL link to the project's Settings page at `/dashboard/accounts/:account_slug/projects/:slug/settings`. When the project's `visibility` is `public`, the overview header SHALL also show a `Public` status indicator and a link to `/p/:account_slug/:slug`; when `visibility` is `private`, the overview SHALL NOT link to `/p/:account_slug/:slug`.
