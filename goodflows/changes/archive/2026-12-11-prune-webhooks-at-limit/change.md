---
format: goodflows-change/1
id: prune-webhooks-at-limit
status: archived
size: small
door: two_way
capabilities: [project-event-webhooks]
depends_on: []
goals:
  - {id: G1, text: "A project whose 100 webhooks include disabled ones or ones of merged or closed change requests never refuses a new webhook"}
non_goals:
  - {id: N1, text: "Changing the 7-day cleanup of finished and disabled webhooks"}
  - {id: N2, text: "Changing the limit of 100 or the shape of the 422 response"}
anti_goals:
  - {id: A1, text: "A webhook that still delivers to an open change request or to every change request deleted to make room"}
decisions:
  - id: D1
    question: Which webhooks may a registration at the limit delete to make room?
    answer: "Disabled webhooks, and webhooks whose change request is merged or closed when the registration runs"
    by: user
    why: "Accepted recommendation: a disabled webhook delivers nothing and a finished change request's watcher is done; both already count toward the limit and are only waiting for the 7-day cleanup. A pruned disabled webhook that is registered again comes back as a new webhook with a new signing secret"
    rejected: ["only webhooks of finished change requests"]
  - id: D2
    question: How many webhooks does one registration delete?
    answer: "Exactly one, only when the project holds 100 and the registration creates a new webhook"
    by: user
    why: "Accepted recommendation: delete no more than the new webhook needs"
    rejected: ["every prunable webhook at once"]
  - id: D3
    question: Which prunable webhook goes first?
    answer: "Disabled webhooks first, oldest disabled_at first; then webhooks of finished change requests, the one whose change request finished earliest first, counted on the same clock as the 7-day cleanup (the later of the latest merge or close and the webhook's first registration)"
    by: user
    why: "Accepted recommendation: a disabled webhook delivers nothing, and among finished ones the oldest is the least likely to still be awaited"
    rejected: []
  - id: D4
    question: Is a webhook of a change request that finished moments ago protected from pruning?
    answer: "No; there is no minimum age. Oldest-first ordering reaches it only when nothing older is prunable"
    by: user
    why: "Accepted recommendation: a floor would bring back the 422 the change removes"
    rejected: ["a 24-hour floor matching the delivery retry window"]
  - id: D5
    question: Who learns that a webhook was pruned?
    answer: "Nobody through the API: the registration's response is unchanged and the pruned webhook receives nothing more, as after DELETE. The server logs the project and the pruned webhook's id, never its URL or token"
    by: user
    why: "Accepted recommendation: the pruned webhook's receiver is disabled or done with its change request"
    rejected: []
  - id: D6
    question: How does pruning stay safe under concurrent registrations?
    answer: "Concurrent registrations never take the project past 100, and a registration that rolls back deletes nothing"
    by: agent
    why: "The feed lock already serializes registrations of a project for the limit check; reusing it adds no new lock"
    rejected: []
  - id: D8
    question: What if the webhook a registration picks to prune is deleted by something else first, such as the 7-day cleanup or a DELETE, which do not take the feed lock?
    answer: "The registration goes ahead: the project is already below 100, so it creates the new webhook without deleting another and logs no prune"
    by: agent
    why: "Picking again would delete a second webhook the project no longer needs to lose"
    rejected: ["pick the next prunable webhook"]
  - id: D9
    question: Which webhook goes when several tie on D3's order, such as webhooks disabled together when their key was revoked, or several watchers of one change request?
    answer: "The one registered first (earliest inserted_at), then the lowest id"
    by: agent
    why: "Ties are common and an unstable pick would make which watcher vanishes unpredictable"
    rejected: []
  - id: D10
    question: Must a registration never prune when a concurrent DELETE or the 7-day cleanup, which do not take the registration's lock, has already made room?
    answer: "No; it is best effort. A registration that counted 100 may still prune one webhook when another was deleted concurrently"
    by: user
    why: "Accepted recommendation: the cost is one disabled or finished webhook that would never deliver again, while preventing it would add locking to DELETE and to the 5-minute cleanup of every project"
    rejected: ["make DELETE and the cleanup take the registration's lock"]
left_to_builder:
  - "How the prune is serialized against concurrent registrations, and the query that picks the webhook, as long as concurrent registrations never take the project past 100, the pick follows D3 and D9, and the pick locks no change_requests row: merge, close and reopen lock that row before the feed lock, so locking it after the feed lock deadlocks with them"
  - "Updating the API docs that say a full project always refuses a new webhook, so they say a new registration replaces the oldest disabled or finished webhook"
  - "Wording of the log line, as long as it names the project and the webhook id and never the URL or auth_token, and a registration that rolls back logs no prune"
  - "Wording of the 422 detail when nothing is prunable, with the bar that it names the limit and what to do next"
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test"
---

## Why

The goodflows Amp plugin registers one webhook per thread that watches a change request. Agents are about to watch far more often. Webhooks of merged or closed change requests stay for 7 days and disabled ones stay 7 days after they are disabled, and all of them count toward the project's 100. A busy project merging around 10 change requests a day with a couple of watchers each fills the limit inside a week, and new watches then fail with a 422 even though most of the 100 webhooks will never deliver anything useful again.

## Context

`GoodFlows.Webhooks.register/3` upserts under `ProjectEvents.lock_feed/1`. A new webhook is refused when `count(project_id) >= 100`, counting active and disabled webhooks alike. `cleanup/1`, run every 5 minutes by `GoodFlows.Caches.SweepJob`, deletes webhooks of change requests merged or closed 7 days ago and webhooks disabled 7 days ago; its SQL computes the finish clock as `GREATEST(w.inserted_at, merged_at for a merged change request, else the latest close event or, failing that, updated_at)`. Deleting a webhook cascades to `project_webhook_deliveries`.

In production on 2026-12-04 the busiest project held 6 webhooks, 5 of them on finished change requests; goodflows-web merged 7, 7 and 9 change requests on its busiest days.

## Approaches

1. Prune at the limit (picked): a registration that would be refused deletes one disabled or finished webhook first. Finished webhooks never block a watch, and the 7-day cleanup keeps working for projects below the limit.
2. Shorten the finished retention to 1 day: shrinks the pile but still refuses a burst, and drops webhooks of quiet projects that had room.
3. Leave it: current numbers are far below 100, but the plugin change makes watches routine.
