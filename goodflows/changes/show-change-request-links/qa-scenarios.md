---
format: qa-scenarios/2
source: intent
change: "show-change-request-links"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Tickets and threads show in the header in order"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "The header shows the change request's tickets and threads"
        implied: true
  - id: 2
    name: "Empty parts and an empty links line are left out"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "The header shows the change request's tickets and threads"
        implied: true
  - id: 3
    name: "Clicking a ticket copies its exact id"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "Clicking a ticket copies its id"
        implied: true
  - id: 4
    name: "A thread opens in a new tab with no referrer"
    priority: must
    covers:
      - capability: "change-request-dashboard"
        requirement: "A thread opens in a new tab without a referrer"
        implied: true
  - id: 5
    name: "Merged change request with many links shows them all at phone width"
    priority: should
    covers:
      - capability: "change-request-dashboard"
        requirement: "The header shows the change request's tickets and threads"
        implied: true
---

# QA: show-change-request-links

Run against a local server with one account, one project and a member signed in to the dashboard; open change requests through the API with the `links` given in each scenario.

## Scenarios

### 1. Tickets and threads show in the header in order (Must)

1. Open a change request with `links` `{"tickets": ["LIN-123", "gh-45"], "threads": ["https://example.slack.com/archives/C01/p1", "https://github.com/acme/web/issues/45"]}`, then open its detail page.
   - Expect: under the state, verdict and branches, the header shows `LIN-123`, then `gh-45`, then the Slack thread, then the GitHub thread, in that order.
   - Expect: the Details panel lists no tickets or threads.
2. Close the change request through the API, then open its detail page again.
   - Expect: the header shows the same two tickets and two threads, in the same order.

### 2. Empty parts and an empty links line are left out (Must)

1. Open a change request with no `links`, then open its detail page.
   - Expect: the header has no links line and no empty label, `None` or placeholder for links.
2. Open a change request with `links` `{"tickets": ["LIN-7"]}`, then open its detail page.
   - Expect: the header shows `LIN-7` and nothing for threads.
3. Open a change request with `links` `{"threads": ["https://example.slack.com/archives/C01/p2"]}`, then open its detail page.
   - Expect: the header shows the thread and nothing for tickets.

### 3. Clicking a ticket copies its exact id (Must)

1. Open a change request with `links` `{"tickets": ["Lin-42"]}`, open its detail page, and click the `Lin-42` ticket.
   - Expect: the clipboard holds exactly `Lin-42`, with its original case.
   - Expect: the page tells the reader the copy worked.
2. Deny the page clipboard access in the browser, then click the ticket again.
   - Expect: the page shows, without a screen reader, that the copy failed.

### 4. A thread opens in a new tab with no referrer (Must)

1. Open a change request with `links` `{"threads": ["https://example.com/thread/1"]}`, open its detail page, and click the thread.
   - Expect: `https://example.com/thread/1` opens in a new tab and the dashboard stays open in its tab.
   - Expect: in the new tab, `document.referrer` is empty and `window.opener` is `null`.

### 5. Merged change request with many links shows them all at phone width (Should)

1. Open a change request with 32 tickets and 32 threads, one of the threads a URL of about 300 characters, then merge it.
2. Open its detail page in a 375 px wide viewport.
   - Expect: the header shows all 32 tickets and all 32 threads, with no `+N more`.
   - Expect: the page does not scroll sideways, and the long thread is still identifiable by its site.
