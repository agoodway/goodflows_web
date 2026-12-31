# account-dashboard-routing Specification

## Requirements

### Requirement: Account dashboard URLs name the account by slug
Every account-scoped dashboard route, the LiveView pages and the verify-run artifact download alike, SHALL have the form `/dashboard/accounts/<slug>/...` and SHALL find the account whose current slug, or a slug it used before a rename, equals the segment exactly, case included. The segment SHALL never be read as an account id.

### Requirement: Links to account pages carry the slug
Every link, breadcrumb, account switcher entry and redirect the dashboard produces to an account-scoped page, and the `url` of a change request in API responses, SHALL carry the account's slug and SHALL NOT carry the account's id.

### Requirement: An unusable account segment gets one answer
When the account segment is a slug that matches no account's current or former slug, names a suspended account, names an account the user is not a member of, is malformed, is an account's UUID, or differs from a stored slug only in case, the dashboard SHALL respond the same way in every case: the same failed-access flash and a redirect to `/dashboard`, with no page content of that account. The response's status, redirect target, flash and body MUST NOT reveal whether an account with that slug exists; response timing is out of scope (N4).

### Requirement: /dashboard opens the default account by slug
`/dashboard` SHALL redirect a signed-in user to `/dashboard/accounts/<slug>` of the account the user last opened, when the user can still access it, and otherwise of the user's first account by name. A user with no accounts keeps today's behavior.

### Requirement: A new user picks their account's slug
Registration SHALL require a slug for the new user's account and SHALL NOT derive it from the email. A slug SHALL be 1 to 64 characters of lowercase letters and digits, with single dashes between them. A slug that any account uses, or used before a rename, SHALL be refused, and then neither the user nor the account is created.

### Requirement: Owners can rename the account slug
An account owner SHALL be able to change the account's slug on `/dashboard/accounts/<slug>/settings`. Admins and members SHALL see the slug and the account's former slugs but SHALL NOT be able to change them.

### Requirement: Old slugs lead to the renamed account
A dashboard request by a member under a former slug SHALL redirect with `302` to the same path and query under the current slug. The MCP endpoint and its OAuth metadata SHALL keep serving under a former slug without redirecting, with the resource URL the client used, because access tokens are bound to that URL.

### Requirement: An account holds at most three old slugs
An account SHALL hold at most 3 former slugs, and no other account SHALL be able to take them. A rename that would add a fourth SHALL be refused. A rename back to one of the account's former slugs SHALL always be accepted, since it holds no additional slug.

### Requirement: Unconfirmed signups release their slug
A user who has not confirmed their email 7 days after registering SHALL be deleted together with their account, which frees the slug and the email. A user with a password, and a user whose account has another member or a project, SHALL be kept. The confirmation email SHALL state the 7-day limit.

### Requirement: The account switcher adds no query of its own to a dashboard page
When it opens the account for a dashboard page, the dashboard SHALL load the signed-in user's active memberships, each with its account and the user's role, in place of the membership check it makes today, and SHALL still refuse an account the user is not a member of as it does today. The account switcher SHALL list the accounts from that data and SHALL run no account or membership query of its own, on the static render and on connect, so the static render already shows the current account's role and the switch menu. An account the user joins, or a role change, SHALL show on the next page load.
