---
format: qa-scenarios/2
source: intent
change: "add-project-event-webhooks"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "The feed returns one change request's events and moves its cursor"
    priority: must
    covers:
      - capability: "project-events"
        requirement: "The feed filters by change request"
        implied: true
      - capability: "project-events"
        requirement: "A filtered read moves its cursor past the events it skips"
        implied: true
  - id: 2
    name: "Registering is an upsert and needs a write key"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "Register a webhook"
        implied: true
  - id: 3
    name: "The URL never comes back"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "A webhook object never carries its URL"
        implied: true
  - id: 4
    name: "Only public https hosts receive deliveries"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "Webhook URLs reach only public https hosts"
        implied: true
  - id: 5
    name: "The 101st webhook is refused"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "A project holds at most 100 webhooks"
        implied: true
  - id: 6
    name: "List, filter and delete webhooks"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "List and delete webhooks"
        implied: true
  - id: 7
    name: "A dashboard answer is delivered to the change request's webhook"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "Matching events are delivered only once committed"
        implied: true
      - capability: "project-event-webhooks"
        requirement: "A delivery carries the feed event"
        implied: true
  - id: 8
    name: "Retries, rate limits and a gone receiver"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "Delivery outcomes follow the response"
        implied: true
  - id: 9
    name: "Finished and disabled webhooks are cleaned up"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "Finished webhooks are deleted after 7 days"
        implied: true
  - id: 10
    name: "Deleting the project deletes its webhooks"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "Deleting a project deletes its webhooks"
        implied: true
  - id: 11
    name: "The OpenAPI document lists the webhook routes"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "The webhook routes are in the OpenAPI document"
        implied: true
      - capability: "project-events"
        requirement: "The feed's change request filter is in the OpenAPI document"
        implied: true
---

# QA: add-project-event-webhooks

Run these against a local GoodFlows server with a seeded project holding change requests 42 and 43, an `sk_` and a `pk_` key, a signed-in member for the dashboard, and the loopback-webhooks setting on, and a local receiver on a loopback port that records every request and can be set to answer with a chosen status or never answer.

## Scenarios

### 1. The feed returns one change request's events and moves its cursor (Must)

1. Record an event on 42, then two on 43, then read `GET .../events?change_request=42&after=<id before the first>&wait=0`.
   - Expect: `200` with only the event on 42, and `next_cursor` equal to the id of the last event on 43.
2. Read with `change_request=999` and with `change_request=abc`.
   - Expect: `422` on `change_request` both times.
3. Read with `change_request=42&wait=10` and the latest cursor, and record an event on 43 after 2 seconds.
   - Expect: the response comes after about 10 seconds with empty `data`, and `next_cursor` is the new event's id.

### 2. Registering is an upsert and needs a write key (Must)

1. Register the receiver URL for 42 with `types` `["answer_recorded"]` using the `sk_` key.
   - Expect: `201` with `state` `active`.
2. Register the same URL for 42 with `types` `[]`.
   - Expect: `200`, the same `id`, and `types` `[]`.
3. With a delivery to that webhook waiting to retry after a `503`, register it again.
   - Expect: `200`, and the waiting delivery still arrives once the receiver answers `200`.
4. Register with the `pk_` key, with `types` `["nope"]`, with `change_request` 999, and with `https://10.0.0.5/hook`.
   - Expect: `403`, then `422` on `types`, then `422` on `change_request`, then `422` on `url`; no webhook is created.

### 3. The URL never comes back (Must)

1. Register a URL with a path and query, then list webhooks and read the server log.
   - Expect: the response has `url_host` and `url_sha256` but no `url` field, and neither the responses nor the log contain the path or query.
2. Read the stored row in the database.
   - Expect: the URL column does not hold the URL in plain text.

### 4. Only public https hosts receive deliveries (Must)

1. Turn the loopback-webhooks setting off, register an `http://localhost` URL, then turn it back on.
   - Expect: `422` on `url`.
2. Register an https URL whose host resolves to `10.0.0.5`, then record a matching event.
   - Expect: the receiver sees no request, and the webhook reads `disabled` with a reason naming the refused range.
3. Register an https URL whose host has one public address and one `::ffff:10.0.0.5` address, and record a matching event.
   - Expect: no request is sent and the webhook reads `disabled`.
4. Set the receiver to answer `302` to another URL, and record a matching event.
   - Expect: the redirect target gets no request, and `last_delivery.status` is 302.

### 5. The 101st webhook is refused (Must)

1. Register 100 webhooks, then a 101st with a new URL.
   - Expect: `422`, and the project still holds 100.
2. Re-register one of the 100.
   - Expect: `200`.

### 6. List, filter and delete webhooks (Must)

1. Register one webhook for 42 and one for every change request, then list with the `pk_` key, and with `change_request=42`.
   - Expect: both, newest first; then only the one for 42.
2. Delete the one for 42, then delete it again, and record an event on 42.
   - Expect: `204`, then `404`, and the receiver gets nothing for 42 on that webhook.

### 7. A dashboard answer is delivered to the change request's webhook (Must)

1. Register the receiver for 42 with `types` `["answer_recorded","task_created","verdict_changed"]`, then answer a review item `request_change` with a note in the dashboard.
   - Expect: the receiver gets one POST per event, each with `Idempotency-Key` equal to its event id, `User-Agent` `GoodFlows-Webhooks/1`, and a body with `format` `goodflows-webhook/1`, the project slug, the webhook id and an `event` equal to the `sk_` key's feed event, note and actor included.
2. Answer an item on 43.
   - Expect: the receiver gets nothing for it.
3. In the automated suite, make a write on 42 fail after its event is recorded, so its transaction rolls back.
   - Expect: nothing is delivered for that event.
4. Check the events recorded on 42 before the webhook was registered.
   - Expect: none of them were delivered.

### 8. Retries, rate limits and a gone receiver (Must)

1. Set the receiver to answer `503` twice, then `200`, and record a matching event.
   - Expect: three attempts with growing gaps, then `last_delivery.status` 200.
   - Expect: after the first `503`, `last_delivery.status` is 503 while the retry waits.
2. Set it to answer `429` with `Retry-After: 5`, then `429` with no header, then `200`.
   - Expect: the second attempt comes no sooner than 5 seconds after the first, no other event goes to that webhook in between, and the event is then delivered.
3. Set it to answer `408` once, then `200`.
   - Expect: the event is retried and delivered.
4. Set it to answer `400`.
   - Expect: one attempt only, and `last_delivery` records the 400.
5. Point a second webhook at a receiver that never answers, and record an event matching both.
   - Expect: the first receiver gets its delivery without waiting for the second's 10-second timeout.
6. With one delivery waiting to retry after a `503`, set the receiver to answer `410` to the next attempt.
   - Expect: the webhook reads `disabled`, its other pending deliveries are dropped, and a later event is not sent to it.
7. Register a webhook with a second `sk_` key, revoke that key, and record a matching event.
   - Expect: the webhook reads `disabled` with a reason about the revoked key, and the receiver gets nothing.

### 9. Finished and disabled webhooks are cleaned up (Must)

1. Register one webhook for 42 and one for every change request, report 42 merged, set the merge time in the database to 6 days ago, and run the cleanup.
   - Expect: both webhooks still exist.
2. Set the merge time to 9 days ago and run the cleanup.
   - Expect: the webhook for 42 is gone, and the project-wide one remains.
3. Close 43 with a webhook, set its close to 10 days ago and a reopen to 7 days ago, and run the cleanup.
   - Expect: the webhook for 43 remains.
4. Register a webhook for a change request merged 30 days ago, and run the cleanup.
   - Expect: it remains until 7 days after its registration.
5. Disable a project-wide webhook with a `410`, set its disable time to 9 days ago, and run the cleanup.
   - Expect: it is gone.

### 10. Deleting the project deletes its webhooks (Must)

1. In a second project with no change requests, register a project-wide webhook whose receiver answers `503`, then write a review policy version so an event is recorded.
   - Expect: a delivery is waiting to retry.
2. Delete that project.
   - Expect: the delete succeeds, its webhooks are gone, and the receiver gets no further request.

### 11. The OpenAPI document lists the webhook routes (Must)

1. Read the server's OpenAPI document.
   - Expect: it lists POST, GET and DELETE on `/webhooks`, the WEBHOOK schema and the delivery body.
   - Expect: the event feed lists the `change_request` parameter and its `422`.
