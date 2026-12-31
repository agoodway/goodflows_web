## ADDED Requirements

### Requirement: The account switcher adds no query of its own to a dashboard page
Refs: D6, D7, D8, G3
When it opens the account for a dashboard page, the dashboard SHALL load the signed-in user's active memberships, each with its account and the user's role, in place of the membership check it makes today, and SHALL still refuse an account the user is not a member of as it does today. The account switcher SHALL list the accounts from that data and SHALL run no account or membership query of its own, on the static render and on connect, so the static render already shows the current account's role and the switch menu. An account the user joins, or a role change, SHALL show on the next page load.
