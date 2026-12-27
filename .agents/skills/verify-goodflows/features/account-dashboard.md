---
paths:
  - "app/lib/good_flows_web/live/dashboard_live.ex"
  - "app/lib/good_flows_web/controllers/dashboard_redirect_controller.ex"
  - "app/lib/good_flows_web/components/account_switcher.ex"
  - "app/lib/good_flows_web/components/layouts/dashboard.html.heex"
  - "app/lib/good_flows_web/plugs/load_account.ex"
  - "app/lib/good_flows_web/former_slug.ex"
  - "app/lib/good_flows_web/live/account_live/settings.ex"
  - "app/lib/good_flows/account_context.ex"
  - "app/lib/good_flows/accounts/account.ex"
  - "app/lib/good_flows/accounts/account_user.ex"
  - "app/test/good_flows_web/live/dashboard_live_test.exs"
  - "app/test/good_flows/account_context_test.exs"
  - "app/lib/good_flows_web/components/core_components.ex"
  - "app/assets/css/app.css"
  - "app/lib/good_flows_web/breadcrumbs.ex"
  - "app/lib/good_flows_web/components/layouts.ex"
  - "app/test/good_flows_web/account_dashboard_routing_test.exs"
  - ".agents/skills/verify-goodflows/features/account-dashboard.md"
  - ".agents/skills/verify-goodflows/SKILL.md"
  - "goodflows/specs/account-dashboard-routing/**"
  - "goodflows/changes/switch-dashboard-routing-to-account-slug/**"
  - "goodflows/changes/archive/*-switch-dashboard-routing-to-account-slug/**"
  - "app/lib/good_flows/accounts.ex"
---

# Account dashboard

A signed-in user opens the dashboard for one of their accounts, named by its slug in the URL (`/dashboard/accounts/<account-slug>`), moves between its pages from the sidebar, and switches to another account they belong to. The choice is remembered for their next `/dashboard` visit.

## Sub-features

- `dash-redirect` sends `/dashboard` to `/dashboard/accounts/<account-slug>` for the last-used account, or the user's first account by name.
- `dash-home` shows the account name as the page heading (`#dashboard h1`), with a `Make your first API call` card (`#get-started`) and an `Account` card (`#account-details`).
- `dash-sidebar` links `Dashboard`, `Projects`, `Account settings`, `How to`, `API keys`, and `Settings`, and marks the current page with `aria-current="page"`.
- `dash-switch` opens the `Switch account` menu at the bottom of the sidebar, which lists the current account as plain text and each other account as a link to its slug URL with its role (`Globex Industries Member`), and loads the chosen account.
- `dash-remember` makes `/dashboard` reopen the last account chosen.
- `dash-rename` lets an owner change the account slug on `Account settings` (`#account-slug-form`). Old slugs (at most 3, listed in `#former-slugs`) redirect to the same page, and no other account can take them.
- `dash-forbidden` sends any segment that names no account the user can use (an unknown slug, an account they do not belong to, a suspended account, an account's UUID, a slug in the wrong case, or a malformed segment) back to `/dashboard` with the same 302 and the same `Unable to access this account.`

## How to get to it (user POV)

- Choose `Go to dashboard` (`#home-dashboard-link`) or `Dashboard` in the header of `/` after signing in, or open `/dashboard`.
- Use the dashboard sidebar to reach `Dashboard`, `Projects`, `API keys`, and `Settings`.
- Choose the `Switch account` button (it shows the account name and role) at the bottom of the dashboard sidebar.

## Driving it with control-goodflows

Preconditions:

- Baseline state, and `$C login` succeeded.
- The seeded user belongs to three accounts, so the switcher renders as a dropdown: `Acme Corp` (slug `acme-corp`, owner), `Globex Industries` (slug `globex-industries`, member), and the user's own sign-up account (named `user`, slug `user`, owner).

- **Redirect.** Run `$C browser open "$GF_URL/"`, `$C browser click '#home-dashboard-link'`, and `$C browser wait --url '**/dashboard/accounts/*'`. The `h1` in `#dashboard` reads `Acme Corp` or `Globex Industries`, and `#get-started` reads `Make your first API call`. `$C browser get url` ends in the account's slug, such as `/dashboard/accounts/acme-corp`, never its UUID.
- **Sidebar.** Run `$C browser snapshot -s 'nav[aria-label=Main]'`: it lists `Dashboard`, `Projects`, `Account settings`, `How to`, `API keys`, and `Settings`. Run `$C browser click '#sidebar a[href$="/api-keys"]'`. The URL ends in `/api-keys`, `$C browser get text 'nav[aria-label=Breadcrumb]'` reads `Dashboard / API keys`, and the sidebar link has `aria-current` `page`. Return with `$C browser find role link click --name "Dashboard"` (the first match is the sidebar link).
- **Switch.** Run `$C browser focus '#account-switcher [role=button]'` to open the menu, and `$C browser snapshot -s '#account-switcher'` for its proof. Every link in the menu is `/dashboard/accounts/<slug>`. Then choose Globex Industries with `$C browser focus '#account-switcher a[href="/dashboard/accounts/globex-industries"]'` and `$C browser press Enter`. The URL changes to `/dashboard/accounts/globex-industries` and the `h1` names the chosen account.
- **Remembered.** Run `$C browser open "$GF_URL/dashboard"`. It lands on the account just chosen.
- **Rename.** As an owner, open `$GF_URL/dashboard/accounts/user/settings`, fill `#account_slug` with `user-two`, and choose `Rename account`. The URL becomes `/dashboard/accounts/user-two/settings` and `#former-slugs` lists `user`. Opening `$GF_URL/dashboard/accounts/user/projects` lands on `/dashboard/accounts/user-two/projects`, and `curl -sI "$GF_URL/p/user"` answers `301` with `location: /p/user-two`. After three renames, a fourth new slug is refused on the form. Rename the sign-up account, not Acme Corp, whose slug other recipes use.
- **Forbidden.** Open `$GF_URL/dashboard/accounts/no-such-account`, then the same with Acme Corp's UUID (`$C db "select id from accounts where slug = 'acme-corp'"`) and with `ACME-CORP`, each also with `/projects` appended. Each answers 302 to `/dashboard`, which lands on the remembered account, and `$C browser get text '#flash-error'` reads `Unable to access this account.` For the raw response, `curl -s -D - -o /dev/null -H "cookie: $($C browser cookies get | grep '^_good_flows_key=')" "$GF_URL/dashboard/accounts/<segment>"` shows the same status, `location: /dashboard` and body for every segment.
- **Proof.** Keep screenshots of both accounts' dashboards with the switcher visible, and an ARIA snapshot of the open `Switch account` menu.

## Gotchas

- The Tidewave dev toolbar covers the switcher at the bottom of the sidebar, so `find role button click --name "Switch account"` fails with `covered by <div#tidewave-toolbar>`. Drive it with `focus` and `press Enter` as above. The menu opens on focus and lists only the other accounts as links.
- The switcher's account links do full page loads on purpose, so the server records the last-used account. After choosing one, wait for the heading, such as `$C browser wait --fn "document.querySelector('#dashboard h1')?.textContent.includes('Globex')"`, before the next click. Clicks sent during the reload are lost.
- The last-used account survives sign-out and sign-in in the same browser session, so `/dashboard` may open Globex Industries first. Read the `h1` instead of assuming Acme Corp.
- With only one account the switcher is a static label with no dropdown. The seed data always gives three; a single account means the database was not seeded by launch.
- The slug is matched exactly: `/dashboard/accounts/Acme-Corp` is refused like an unknown account, not redirected to the lowercase slug. A UUID in the segment is looked up as a slug, so an account whose slug happens to be UUID-shaped opens, and any other UUID is refused.
- `Dashboard` appears in both the breadcrumb and the sidebar, and on the dashboard page `API keys` names the sidebar link, the header button, and `Go to API keys`. Scope to `#sidebar` or use the snapshot ref.
- Settings (`/users/settings`) has no sidebar, so it never shows as the highlighted sidebar item.
- At widths under `lg` the sidebar is hidden behind the menu button. Keep the 1280-pixel viewport from `$C login`.
