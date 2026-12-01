---
paths:
  - "app/lib/good_flows/webhooks.ex"
  - "app/lib/good_flows/webhooks/**"
  - "app/lib/good_flows_web/controllers/api/v1/webhook_*.ex"
  - "app/lib/good_flows_web/schemas/webhook*.ex"
  - "app/lib/good_flows_web/controllers/api/v1/event_*.ex"
  - "app/priv/repo/migrations/*_create_project_webhooks.exs"
  - "app/priv/repo/migrations/*_add_change_request_index_to_project_events.exs"
  - "app/test/good_flows/webhooks_*.exs"
  - "app/test/good_flows/project_events_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/webhook_*_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/event_controller_test.exs"
  - "app/test/support/webhook_receiver.ex"
  - ".agents/skills/verify-goodflows/scripts/webhook-receiver"
  - ".agents/skills/verify-goodflows/features/project-webhooks.md"
  - "goodflows/changes/add-project-event-webhooks/**"
  - "goodflows/changes/archive/*-add-project-event-webhooks/**"
  - "goodflows/specs/project-event-webhooks/**"
---

# Project event webhooks

An API client with a private key registers a URL to receive a project's events as they happen, for one change request or for every change request, and optionally only some event types. GoodFlows then POSTs each matching event of the project's event feed to that URL, retries what the receiver could not take, and disables a webhook whose receiver is gone or whose key was revoked. The event feed at `/api/v1/projects/<slug>/events` also filters by change request.

## Sub-features

- `events-filter` reads the event feed with `change_request=<n>`: only that change request's events come back, `next_cursor` still moves past the events it skipped, and a number that is not a positive integer or names no change request of the project is 422 on `change_request`.
- `webhooks-register` registers a URL with `POST …/webhooks` (`url`, optional `change_request`, optional `types`): 201 with `state` `active` the first time, 200 with the same `id` when the same URL and change request register again (the new `types` replace the old). A `pk_` key gets 403; an unknown type, an unknown change request, or a URL that is not https to a public host is 422 on its field. The 101st webhook of a project is 422.
- `webhooks-list-delete` lists webhooks newest first (`?change_request=<n>` for one change request; `pk_` keys may read) and deletes one with `DELETE …/webhooks/<id>` (204, then 404).
- `webhooks-no-url` never returns the URL: responses carry `url_host` and `url_sha256` only, the server log never holds the path or query, and the database stores the URL encrypted.
- `webhooks-delivery` POSTs each matching event with `Idempotency-Key` set to the event id, `User-Agent` `GoodFlows-Webhooks/1`, and a `goodflows-webhook/1` body (`format`, `project`, `webhook_id`, `event`) whose `event` equals the feed's event. Events recorded before the registration are never sent.
- `webhooks-retry` retries 408, 429 and 5xx with growing gaps (10 s, then 20 s, …), honours `Retry-After` on 429 and holds the webhook's other events until then, and does not retry other 4xx or 3xx answers (redirects are never followed). `last_delivery` shows the latest status or error.
- `webhooks-disable` disables a webhook (`state` `disabled` with a `disabled_reason`) when its receiver answers 410, when its host resolves to a private, loopback or other refused address (IPv4-mapped IPv6 included), or when the key that registered it is revoked, and drops its pending deliveries.
- `webhooks-cleanup` deletes, on the 5-minute sweep, webhooks of a change request merged or closed more than 7 days ago (counted from the later of that and the webhook's first registration) and webhooks disabled more than 7 days ago. Deleting a project deletes its webhooks and pending deliveries.

## How to get to it (user POV)

- Call `POST`, `GET $GF_URL/api/v1/projects/<slug>/webhooks` and `DELETE …/webhooks/<id>` with a dashboard-created key, or use Swagger UI at `$GF_URL/api/v1/docs`.
- Read `GET $GF_URL/api/v1/projects/<slug>/events?change_request=<n>&after=<cursor>&wait=<seconds>`.
- Events come from the usual paths: change request transitions and reports through the API or the goodflows CLI, review answers on the change request page, review policy writes.

## Driving it with control-goodflows

Preconditions:

- Baseline state, `$C login`, and in Acme Corp a private key `verify-private` (`SK`), a public key `verify-public` (`PK`) and, for the revoke step, a second private key, all made as in [API keys](./api-keys.md).
- A project: `$C api project POST /api/v1/projects '{"slug":"verify-wh"}'`, and change requests in it opened with `POST /api/v1/projects/verify-wh/change-requests` and `{"title":"cr <n>","source_branch":"b<n>"}`.
- Receivers: run `.agents/skills/verify-goodflows/scripts/webhook-receiver <port> "$GF_RUN_DIR/receiver/recv-<port>.jsonl"` (absolute paths in the service command) on ports 4601–4603 as orb services (`amp orb service start recv-<port> --command '…'`), so they outlive the shell. Each logs every request as a JSON line and answers from a script: `POST /__script` with a list such as `[{"status":503},{"status":200}]`, `POST /__default` with one answer (`{"status":410}`, or `{"hang":true}` for a receiver that never answers), `GET /__log`, `POST /__reset`.
- The dev config has the loopback-webhooks setting on, so `http://127.0.0.1:<port>/…` registers. A change request transition (`POST …/change-requests/<n>/ready` or `/draft`) records an event when you need one.

- **Filter the feed.** Record an event on 42, then two on 43, and run `$C api s1 GET "/api/v1/projects/verify-wh/events?change_request=42&after=<cursor>&wait=0"`. Only the event on 42 comes back and `next_cursor` is the last event on 43. `change_request=999` and `change_request=abc` are 422 on `change_request`.
- **Register.** With `GF_API_KEY=$SK`, `$C api reg POST /api/v1/projects/verify-wh/webhooks '{"url":"http://127.0.0.1:4601/hook","change_request":42,"types":["answer_recorded"]}'` is 201 `active`. The same call with `"types":[]` is 200 with the same `id`. With `PK` it is 403.
- **No URL comes back.** Register a URL with a secret path and query, list webhooks with both keys, and grep the responses and `server.log` for the secret strings: none match. `$C db "select octet_length(url), url_host from project_webhooks"` shows ciphertext, not the URL.
- **Delivery.** Register the receiver for 42 with `types` `["answer_recorded","task_created","verdict_changed"]`, then request a change on a review item of 42 in the change request page (see [Change request page](./change-request-page.md)). `curl -s http://127.0.0.1:4601/__log` shows one POST per event with the headers and body above; compare each body's `event` with the feed's event by id.
- **Retries.** Script the receiver `[{"status":503},{"status":503},{"status":200}]` and record an event: three requests about 10 s and 20 s apart, and `last_delivery.status` reads 503 between them and 200 at the end. Script `[{"status":429,"headers":{"Retry-After":"5"}},{"status":429},{"status":200}]`: the second request comes 5 s after the first, and a second event waits until the first is delivered.
- **Disable.** Set the receiver's default to `{"status":410}` while a delivery waits after a 503: the webhook reads `disabled` and `$C db "select count(*) from project_webhook_deliveries"` is 0. Revoke the key that registered a webhook in the dashboard: the webhook reads `disabled` with a reason naming the revoked key.
- **Refused hosts.** Add `10.0.0.5 private.wh.test` to `/etc/hosts` (back it up first and restore it after), register `https://private.wh.test/hook`, and record an event: the webhook reads `disabled` with a reason naming the RFC 1918 range, and nothing is sent.
- **Cleanup.** The sweep runs every 5 minutes (`select started_at from pgflow.runs where flow_slug = 'cache_sweep'` shows the schedule) and logs its counts as `webhooks_finished` and `webhooks_expired` in `server.log`. Simulate time by backdating `change_requests.merged_at`, the `closed` row of `change_request_events`, `project_webhooks.inserted_at` and `disabled_at` with logged SQL, then read `project_webhooks` after the next sweep.
- **Project delete.** In a second project with no change requests, register a project-wide webhook whose receiver answers 503 and write a review policy version: a delivery waits. `DELETE /api/v1/projects/<slug>` is 204, and the webhook and delivery rows are gone.
- **Proof.** Keep the `api/` files, the receiver logs (`__log` output), `db` reads, and the backdating SQL.

## Gotchas

- Receiver logs keep header names in lower case (`idempotency-key`, `user-agent`); look them up that way.
- A 503 makes only that event wait; the webhook's next event is still sent. Only a 429 holds the whole webhook. To have a 410 answer a retry, record two events, let both get a 503, then set the default to 410.
- Registration does not resolve the host; the check happens at delivery, so a private host registers with 201 and is disabled at the first matching event.
- `$C api` always calls the run's instance. A second instance (for the loopback-webhooks setting off, as `mix run --no-start` with `webhooks_allow_loopback` false on another port) must be called with `curl` and its own URL.
- Deleting webhooks between steps keeps the 100-webhook limit and the receiver logs readable.
- The orb's resolver honours `/etc/hosts` and a loopback DNS server named in `/etc/resolv.conf`; always restore both files and check them with a checksum taken before the change.
