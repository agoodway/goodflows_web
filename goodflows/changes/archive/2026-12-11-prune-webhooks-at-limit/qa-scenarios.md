---
format: qa-scenarios/2
source: intent
change: "prune-webhooks-at-limit"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "A full project of open change request webhooks still refuses"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "A project holds at most 100 webhooks"
        implied: true
  - id: 2
    name: "A disabled webhook is pruned before a finished one"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "A new webhook at the limit replaces the oldest prunable webhook"
        implied: true
  - id: 3
    name: "The earliest finished change request's webhook is pruned"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "A new webhook at the limit replaces the oldest prunable webhook"
        implied: true
  - id: 4
    name: "Reopened change requests and re-registrations prune nothing"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "A new webhook at the limit replaces the oldest prunable webhook"
        implied: true
      - capability: "project-event-webhooks"
        requirement: "A project holds at most 100 webhooks"
        implied: true
  - id: 5
    name: "Concurrent registrations at the limit stay at 100"
    priority: should
    covers:
      - capability: "project-event-webhooks"
        requirement: "A project holds at most 100 webhooks"
        implied: true
---

# QA: prune-webhooks-at-limit

Run these against a local GoodFlows server with a seeded project, an `sk_` key of its account and change requests 1 to 3 open.

## Scenarios

### 1. A full project of open change request webhooks still refuses (Must)

1. Register 50 webhooks for change request 1 and 50 project-wide webhooks (change_request null), each with a new URL.
   - Expect: every registration returns 201 and the project lists 100 webhooks.
2. Register a 101st webhook with a new URL for change request 2.
   - Expect: 422 with the error on `detail`; the project still lists the same 100 webhook ids.

### 2. A disabled webhook is pruned before a finished one (Must)

1. Fill the project to 100 with webhooks for change request 1, mark change request 1 merged, then disable two of its webhooks with a 410 from their receivers, webhook A first and webhook B a minute later.
   - Expect: A and B show `state` disabled; the project lists 100 webhooks.
2. Register a new webhook with a new URL for change request 2.
   - Expect: 201; the project lists 100 webhooks, A is gone, B and every other webhook remain.
3. Look at the server log for that registration.
   - Expect: a line names the project and A's id, and no line holds A's URL or auth_token.

### 3. The earliest finished change request's webhook is pruned (Must)

1. Fill the project to 100: one webhook for change request 2, then one for change request 1, then 98 project-wide; close change request 1, then merge change request 2.
   - Expect: both change requests show finished; no webhook is disabled.
2. Register a new webhook with a new URL for change request 3, then list the project's webhooks.
   - Expect: 201; change request 1's webhook, registered later but finished first, is gone; change request 2's webhook and all 98 project-wide webhooks remain.
3. Make change request 2's webhook receiver return 503, record an event on change request 2, and confirm a row for that webhook in `project_webhook_deliveries`.
4. Register another new webhook with a new URL, then check `project_webhook_deliveries`.
   - Expect: 201; change request 2's webhook and its pending delivery are both gone.

### 4. Reopened change requests and re-registrations prune nothing (Must)

1. Fill the project to 100 with one webhook for change request 1 and 99 project-wide, close change request 1, then reopen it.
2. Register a new webhook with a new URL.
   - Expect: 422 on `detail`; all 100 webhooks remain.
3. Close change request 1 again and re-register one of the project-wide webhooks with its same URL and new `types`.
   - Expect: 200; all 100 webhooks remain, including change request 1's.

### 5. Concurrent registrations at the limit stay at 100 (Should)

1. Fill the project to 100 with two webhooks of a merged change request and 98 project-wide, then send five registrations with five new URLs at once.
   - Expect: exactly two return 201 and three return 422; the project lists 100 webhooks and neither merged change request webhook remains.
