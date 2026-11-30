---
format: goodflows-change/1
id: switch-dashboard-routing-to-account-slug
status: approved
size: project
door: two_way
capabilities: [account-dashboard-routing, change-request-dashboard, project-overview, run-history-dashboard, stored-changes-dashboard]
depends_on: []
goals:
  - {id: G1, text: "A dashboard URL names its account by slug, so a person reading a link can tell which account it points to"}
non_goals:
  - {id: N1, text: "Editing an account's slug"}
  - {id: N2, text: "Changing how sign-up generates account slugs"}
  - {id: N3, text: "Keeping existing /dashboard/accounts/<uuid>/... links working"}
  - {id: N4, text: "Making a failed lookup take the same time whether or not the account exists, and rate-limiting slug guesses"}
anti_goals:
  - {id: A1, text: "A dashboard URL whose response tells someone who is not a member whether an account exists"}
decisions:
  - id: D1
    question: What does an old /dashboard/accounts/<uuid>/... link do once URLs carry the slug?
    answer: Nothing special. The account segment is only ever matched as a slug, so a UUID is treated like any slug that matches no account
    by: user
    why: Nobody has UUID bookmarks worth keeping yet, so a second lookup path is not worth its cost
    rejected: [redirect a member's UUID link to the same path with the slug, accept both UUID and slug without a redirect]
  - id: D2
    question: What form do account-scoped dashboard URLs take?
    answer: /dashboard/accounts/<slug>/..., with the slug in the place the UUID has today and the rest of the path unchanged
    by: user
    why: Accepted recommendation. A shorter /dashboard/<slug>/... would collide with any fixed page later added under /dashboard and need a reserved-slug list
    rejected: [/dashboard/<slug>/...]
  - id: D3
    question: Which routes move to the slug?
    answer: Every route under the account scope, the LiveViews and the verify-run artifact download alike
    by: user
    why: Accepted recommendation. Leaving one route on the UUID would put two URL styles on the same page
    rejected: [move only the LiveView routes]
  - id: D4
    question: What does a URL whose account segment cannot be used get?
    answer: An unknown slug, a suspended account, an account the user is not a member of, a malformed segment and an old UUID all get the same result as a failed lookup today, the "Unable to access this account" flash and a redirect to /dashboard
    by: user
    why: Accepted recommendation. Slugs are easier to guess than UUIDs, so not revealing whether an account exists matters more after the change than before
    rejected: [a distinct response for a UUID-shaped segment]
  - id: D5
    question: Does the slug match regardless of case?
    answer: No. Only the exact stored slug matches; /dashboard/accounts/Acme does not reach the account whose slug is acme
    by: user
    why: Accepted recommendation. Slugs are stored lowercase and every link the app builds uses the stored slug, so only a hand-typed URL differs in case
    rejected: [match case-insensitively, redirect to the lowercase URL]
  - id: D6
    question: Does the change request API's `url` field, which points at the dashboard's change request page, carry the slug too?
    answer: Yes. The `url` in every change request response is built with the account's slug, like every dashboard link
    by: agent
    why: "Found while building: the API built that dashboard URL from the project's account id, so after the route change it pointed at a page that always answers with the failed-access redirect"
    rejected: [leave the API url on the account id]
  - id: D7
    question: Does the durable requirement "Unknown projects and change requests redirect", whose scenario "Project of another account" still opens the list "with their own account ID", join the change to name the account by slug?
    answer: Yes. It is MODIFIED with its requirement text unchanged; only that scenario's WHEN now says the account's slug instead of its ID
    by: user
    why: Raised while building; the behavior already holds with the slug, and the durable spec should not keep describing an account-id URL that no longer exists
    rejected: [leave the scenario wording as it is]
left_to_builder:
  - How the slug lookup is shared between the plug and the LiveView on_mount, and how the existing links, breadcrumbs, account switcher and redirects are updated, as long as none of them still puts an account id in a URL, and a segment the database cannot take as text, such as one holding a NUL byte or invalid UTF-8, gets the same failed-access answer instead of an error
  - How the session remembers the last-used account, as long as a session that remembered an account before the deploy still lands on that account at /dashboard after it
  - The wording of the failed-lookup flash, as long as it is the same for every case in D4 and names nothing about the account; today's "Unable to access this account." meets that
  - How each requirement is tested, as long as breaking the behavior of any Must scenario fails an automated test
---

## Why

Dashboard URLs carry the account's UUID, so a person reading a link, in a chat message or the address bar, cannot tell which account it points to. Putting the account's slug in the URL makes links readable and shareable.

## Context

Every account-scoped dashboard page lives under `/dashboard/accounts/:account_id`. The `GoodFlowsWeb.Plugs.LoadAccount` plug and the `:load_account_context` `on_mount` in `GoodFlowsWeb.UserAuth` both pass that segment to `GoodFlows.AccountContext.get_account_for_user/2`, which casts it to a UUID, loads an active account and checks membership. Any failure, including a malformed id, returns `{:error, :not_found}`, and the caller flashes "Unable to access this account." and redirects to `/dashboard`. The plug also stores the account's id as the session's `last_account_id`, and `DashboardRedirectController` sends `/dashboard` to the last-used or first account by id.

About 60 places in 15 app files build dashboard URLs from `account.id`, including the account switcher, the dashboard layout and the breadcrumb component; about as many again are in tests.

Accounts already have a slug: required, unique (with a unique index), and limited to lowercase letters, digits and single dashes. `GoodFlows.Accounts.get_account_by_slug/1` exists. Nothing updates an account after it is created, so slugs do not change today. Sign-up names the account after the email's local part with a random six-hex-character suffix, such as `tim-3fa9c1`; seeded accounts are slugged from their name.

No goodflows spec covers dashboard routing as a whole, so this change adds the `account-dashboard-routing` capability. Six durable goodflows requirements name account routes with `:account_id`: the change request pages, the verify-run evidence download and the stored-change link in `change-request-dashboard`, the overview in `project-overview`, the run pages in `run-history-dashboard`, and the Changes pages in `stored-changes-dashboard`. This change modifies each to name the account by slug and keeps the rest of its text. The active goodflows change `reword-scenario-and-claim-review-items` also modifies `change-request-dashboard`, but none of these requirements, so neither change depends on the other. It rewords review items; its only new link is an in-page link on the change request detail page, which must carry the slug if it is built as a path.

## Approaches

- **Slug only (picked).** The account segment is always matched as a slug; an old UUID link is just a slug that matches nothing. Least code and one lookup path; existing bookmarks stop working, which is acceptable because nobody has UUID bookmarks worth keeping yet.
- **Slug, with UUID links redirected.** A member's UUID link redirects to the same path with the slug. Keeps bookmarks working, at the cost of a second lookup path that must follow the same non-disclosure rule and an edge case where a slug looks like another account's UUID.
- **Accept both with no redirect.** Two URLs for every page, and people would keep sharing the unreadable one, which defeats the reason for the change.
