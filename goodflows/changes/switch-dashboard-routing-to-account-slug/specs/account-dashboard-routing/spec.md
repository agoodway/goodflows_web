## ADDED Requirements

### Requirement: Account dashboard URLs name the account by slug
Refs: D1, D2, D3, D5, G1
Every account-scoped dashboard route, the LiveView pages and the verify-run artifact download alike, SHALL have the form `/dashboard/accounts/<slug>/...` and SHALL find the account whose stored slug equals the segment exactly, case included. The segment SHALL never be read as an account id.

### Requirement: Links to account pages carry the slug
Refs: D2, D3, G1, D6
Every link, breadcrumb, account switcher entry and redirect the dashboard produces to an account-scoped page, and the `url` of a change request in API responses, SHALL carry the account's slug and SHALL NOT carry the account's id.

### Requirement: An unusable account segment gets one answer
Refs: D4, D1, D5, A1
When the account segment is a slug that matches no account, names a suspended account, names an account the user is not a member of, is malformed, is an account's UUID, or differs from a stored slug only in case, the dashboard SHALL respond the same way in every case: the same failed-access flash and a redirect to `/dashboard`, with no page content of that account. The response's status, redirect target, flash and body MUST NOT reveal whether an account with that slug exists; response timing is out of scope (N4).

### Requirement: /dashboard opens the default account by slug
Refs: G1
`/dashboard` SHALL redirect a signed-in user to `/dashboard/accounts/<slug>` of the account the user last opened, when the user can still access it, and otherwise of the user's first account by name. A user with no accounts keeps today's behavior.
