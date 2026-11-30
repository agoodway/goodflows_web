---
format: qa-scenarios/2
source: intent
change: "switch-dashboard-routing-to-account-slug"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "A member opens an account's pages by slug"
    priority: must
    covers:
      - capability: "account-dashboard-routing"
        requirement: "Account dashboard URLs name the account by slug"
        implied: true
      - capability: "stored-changes-dashboard"
        requirement: "Changes pages are scoped to the account's projects"
        implied: true
      - capability: "change-request-dashboard"
        requirement: "Change request pages are scoped to the account's projects"
        implied: true
      - capability: "project-overview"
        requirement: "The project overview is scoped to the account"
        implied: true
      - capability: "run-history-dashboard"
        requirement: "Run pages are scoped to the account's projects"
        implied: true
  - id: 2
    name: "A member downloads a verify-run artifact by slug URL"
    priority: must
    covers:
      - capability: "account-dashboard-routing"
        requirement: "Account dashboard URLs name the account by slug"
        implied: true
      - capability: "change-request-dashboard"
        requirement: "Members download verify run evidence from the dashboard"
        implied: true
  - id: 3
    name: "Every link on the dashboard carries the slug"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "The linked change id links to its stored change"
        implied: true
      - capability: "account-dashboard-routing"
        requirement: "Links to account pages carry the slug"
        implied: true
  - id: 4
    name: "Unknown, suspended, non-member and UUID segments look the same"
    priority: must
    covers:
      - capability: "account-dashboard-routing"
        requirement: "An unusable account segment gets one answer"
        implied: true
  - id: 5
    name: "A slug in the wrong case does not match"
    priority: must
    covers:
      - capability: "account-dashboard-routing"
        requirement: "An unusable account segment gets one answer"
        implied: true
      - capability: "account-dashboard-routing"
        requirement: "Account dashboard URLs name the account by slug"
        implied: true
  - id: 6
    name: "/dashboard lands on the last account's slug URL"
    priority: must
    covers:
      - capability: "account-dashboard-routing"
        requirement: "/dashboard opens the default account by slug"
        implied: true
  - id: 7
    name: "A slug shaped like a UUID opens its account"
    priority: could
    covers:
      - capability: "account-dashboard-routing"
        requirement: "Account dashboard URLs name the account by slug"
        implied: true
  - id: 8
    name: "Another account's project is not found under your slug"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "Unknown projects and change requests redirect"
        scenario: "Project of another account"
---

# QA: switch-dashboard-routing-to-account-slug

Run against a local server with these accounts created on top of the seeds (suspend Paused directly in the database, since nothing in the app suspends an account): user U, whose own sign-up account is renamed or removed so no other active account of U's sorts before Acme by name, is a member of active accounts Acme (slug `acme`, with a project that has a verify run with an artifact and a stored change) and Beta (slug `beta`); an active account Other (slug `other`) exists that U is not a member of; and a suspended account Paused (slug `paused`) has U as a member.

## Scenarios

### 1. A member opens an account's pages by slug (Must)

1. Signed in as U, open `/dashboard/accounts/acme`.
   - Expect: Acme's dashboard is shown and the address bar still reads `/dashboard/accounts/acme`.
2. Open `/dashboard/accounts/acme/projects`, then a project, its runs, a run, its change requests, its review policy, its Changes list and a stored change's detail page.
   - Expect: each page shows Acme's data, and every address keeps `/dashboard/accounts/acme/` as its prefix.
3. Open the stored change's detail page with Acme's UUID in place of `acme`.
   - Expect: no change is shown; the response redirects to `/dashboard` with the failed-access flash.

### 2. A member downloads a verify-run artifact by slug URL (Must)

1. Signed in as U, open `/dashboard/accounts/acme/projects/<project slug>/verify-runs/<run id>/artifacts/<artifact id>` for an artifact of Acme's project.
   - Expect: the response redirects to the artifact's presigned download URL, and following it downloads the artifact.
2. Open the same path with Acme's UUID in place of `acme`.
   - Expect: no artifact is sent; the response redirects to `/dashboard` with the failed-access flash.

### 3. Every link on the dashboard carries the slug (Must)

1. Signed in as U, visit each Acme page from scenario 1, including the Changes list and a stored change's detail page, and a change request page that has a verify-run artifact link and whose change id is stored in the project, and list every `href` that starts with `/dashboard/accounts/`.
   - Expect: every such `href` starts with `/dashboard/accounts/acme` or is the switcher's `/dashboard/accounts/beta`, and none contains Acme's or Beta's UUID.
2. Open the account switcher and pick Beta.
   - Expect: the browser goes to `/dashboard/accounts/beta`.

### 4. Unknown, suspended, non-member and UUID segments look the same (Must)

1. Signed in as U, open `/dashboard/accounts/no-such-account`.
   - Expect: redirect to `/dashboard` with the failed-access flash; no account data is shown.
2. Open `/dashboard/accounts/other`, `/dashboard/accounts/paused`, `/dashboard/accounts/<Acme's UUID>`, `/dashboard/accounts/%20bad%20`, `/dashboard/accounts/%00` and `/dashboard/accounts/%FF`, each also with `/projects` appended.
   - Expect: every one gets the same redirect and the same flash text as step 1, with no data from Other, Paused or Acme.

### 5. A slug in the wrong case does not match (Must)

1. Signed in as U, open `/dashboard/accounts/ACME` and `/dashboard/accounts/Acme`.
   - Expect: both redirect to `/dashboard` with the same failed-access flash as scenario 4; neither shows Acme's dashboard nor redirects to `/dashboard/accounts/acme` directly.

### 6. /dashboard lands on the last account's slug URL (Must)

1. Signed in as U, open `/dashboard/accounts/beta`, then open `/dashboard`.
   - Expect: redirect to `/dashboard/accounts/beta`.
2. In a fresh browser session with no cookies, sign in as U and open `/dashboard` before opening any account.
   - Expect: redirect to `/dashboard/accounts/acme`, the first of U's accounts by name.

### 7. A slug shaped like a UUID opens its account (Could)

1. Give U membership in an active account whose slug is `3f2a9c10-1d3a-4c55-9f0e-6a1b2c3d4e5f`, then open `/dashboard/accounts/3f2a9c10-1d3a-4c55-9f0e-6a1b2c3d4e5f`.
   - Expect: that account's dashboard is shown.

### 8. Another account's project is not found under your slug (Must)

1. Give Other a project with slug `elsewhere`, which Acme does not have. Signed in as U, open `/dashboard/accounts/acme/projects/elsewhere/change-requests`.
   - Expect: redirect to `/dashboard/accounts/acme/projects` with the flash `Project not found`; none of Other's change requests are shown.
