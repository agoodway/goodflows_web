---
format: qa-scenarios/2
source: intent
change: "fix-member-removal-and-test-flakes"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "The test job passes the member removal and switcher tests"
    priority: must
    covers:
      - capability: "account-members"
        requirement: "Removing a member deletes their API keys before their membership"
        implied: true
      - capability: "account-members"
        requirement: "Records a removed member wrote keep their content with the author cleared"
        implied: true
      - capability: "account-members"
        requirement: "A removal that fails changes nothing"
        implied: true
      - capability: "account-dashboard-routing"
        requirement: "The account switcher adds no query of its own to a dashboard page"
        implied: true
  - id: 2
    name: "The test pool waits 5 seconds for a connection"
    priority: must
    covers:
      - capability: "test-suite"
        requirement: "The test database pool waits up to 5 seconds for a connection"
        implied: true
  - id: 3
    name: "The switcher lists every account with its role on each dashboard page"
    priority: must
    covers:
      - capability: "account-dashboard-routing"
        requirement: "The account switcher adds no query of its own to a dashboard page"
        implied: true
  - id: 4
    name: "A role change shows in the switcher on the next page load"
    priority: should
    covers:
      - capability: "account-dashboard-routing"
        requirement: "The account switcher adds no query of its own to a dashboard page"
        implied: true
---

# QA: fix-member-removal-and-test-flakes

Run scenarios 1 and 2 from the repository checkout, and 3 and 4 against the verify skill's isolated server with its seeded people.

## Scenarios

### 1. The test job passes the member removal and switcher tests (Must)

No dashboard page or API route removes members, so removal is proven by the test job.

1. From the repository root, run `goodflows run ci --jobs test`.
   - Expect: exit code 0, and the test job reports no failures.
   - Expect: the job's test report lists as passed a test that removes a member with the `api_keys` foreign key recreated to fire last, and the removal succeeds with the member's keys gone.
   - Expect: it lists as passed a test where questions, an answer and a merge approval written by a member keep their content with cleared authors after the member is removed.
   - Expect: it lists as passed a test where a removal step fails and the membership and its keys still exist afterwards.
   - Expect: it lists as passed a test that counts the queries a dashboard page load runs and finds none from the switcher and no more than today from opening the account.

### 2. The test pool waits 5 seconds for a connection (Must)

1. In `app/`, run `MIX_ENV=test mix run --no-start -e 'c = Application.get_env(:good_flows, GoodFlows.Repo); IO.inspect({c[:queue_target], c[:queue_interval]})'`.
   - Expect: it prints `{5000, 10000}`.

### 3. The switcher lists every account with its role on each dashboard page (Must)

1. Log in as `user@example.com` and open Acme Corp's dashboard.
   - Expect: the account switcher at the bottom of the sidebar shows Acme Corp with the role Owner, and its menu marks Acme Corp as current and lists Globex Industries (Member) and the user's own account (Owner) as links to their slug URLs.
2. Open Acme Corp's Projects page from the sidebar, then open the switcher again.
   - Expect: the same current account, roles and links.
3. Fetch Acme Corp's dashboard without a browser, with the logged-in session cookie, and read the returned HTML.
   - Expect: the HTML already holds the switcher with Acme Corp's role Owner and the switch menu's links to Globex Industries and the user's own account.
4. Choose Globex Industries in the switcher.
   - Expect: the Globex Industries dashboard loads, and its switcher marks Globex Industries as current.

### 4. A role change shows in the switcher on the next page load (Should)

1. Log in as `member@example.com` and open Acme Corp's dashboard.
   - Expect: the switcher shows Acme Corp with the role Member.
2. Run `$C role admin`, then reload the page.
   - Expect: the switcher shows Acme Corp with the role Admin.
