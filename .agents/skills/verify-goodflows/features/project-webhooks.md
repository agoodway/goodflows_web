---
paths:
  - "app/lib/good_flows/webhooks.ex"
  - "app/lib/good_flows/webhooks/**"
  - "app/lib/good_flows_web/controllers/api/v1/webhook_*.ex"
  - "app/lib/good_flows_web/schemas/webhook*.ex"
  - "app/lib/good_flows_web/controllers/api/v1/event_*.ex"
  - "app/lib/good_flows/project_events.ex"
  - "app/lib/good_flows_web/schemas/project_event*.ex"
  - "app/lib/good_flows/caches/sweep_job.ex"
  - "app/priv/repo/migrations/*_create_project_webhooks.exs"
  - "app/priv/repo/migrations/*_add_change_request_index_to_project_events.exs"
  - "app/priv/repo/migrations/*_add_signing_and_auth_to_project_webhooks.exs"
  - "app/test/good_flows/webhooks_*.exs"
  - "app/test/good_flows/project_events_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/webhook_*_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/event_controller_test.exs"
  - "app/test/support/webhook_receiver.ex"
  - "app/test/support/standard_webhooks.ex"
  - ".agents/skills/verify-goodflows/scripts/webhook-receiver"
  - ".agents/skills/verify-goodflows/features/project-webhooks.md"
  - "goodflows/changes/archive/*-add-project-event-webhooks/**"
  - "goodflows/changes/archive/*-add-webhook-auth-and-signing/**"
  - "goodflows/changes/prune-webhooks-at-limit/**"
  - "goodflows/changes/archive/*-prune-webhooks-at-limit/**"
  - "goodflows/specs/project-event-webhooks/**"
---

# Project event webhooks

An API client with a private key registers a URL to receive a project's events as they happen, for one change request or for every change request, and optionally only some event types. GoodFlows then POSTs each matching event of the project's event feed to that URL, retries what the receiver could not take, and disables a webhook whose receiver is gone, whose key was revoked, expired or deleted, or whose bearer token the receiver rejects. Every delivery is signed with Standard Webhooks v1, and a webhook can carry an `auth_token` that each delivery sends as `Authorization: Bearer`. The event feed at `/api/v1/projects/<slug>/events` also filters by change request.

## Sub-features

- `events-filter` reads the event feed with `change_request=<n>`: only that change request's events come back, `next_cursor` still moves past the events it skipped, and a number that is not a positive integer or names no change request of the project is 422 on `change_request`.
- `webhooks-register` registers a URL with `POST …/webhooks` (`url`, optional `change_request`, optional `types`): 201 with `state` `active` the first time, 200 with the same `id` when the same URL and change request register again (the new `types` replace the old). A `pk_` key gets 403; an unknown type, an unknown change request, or a URL that is not https to a public host is 422 on its field. A new webhook in a project that already holds 100 deletes the oldest prunable one (disabled first, earliest `disabled_at`; then one of a merged or closed change request, earliest finish) and is 201; it is 422 on `detail` only when none of the 100 is disabled or of a finished change request. Re-registering an existing webhook never prunes.
- `webhooks-signing-auth` signs and authenticates deliveries: a new registration (201) returns `signing_secret` (`whsec_` plus base64 of 32 bytes) once, and no re-registration (200), list or other response carries it. Each delivery carries `webhook-id` (the event id, equal to `Idempotency-Key`), `webhook-timestamp` (new on every attempt, retries included) and `webhook-signature` (`v1,<base64>` entries) that the official Standard Webhooks library verifies with that secret. `POST …/webhooks/<id>/rotate_secret` (no body, `sk_` only; `pk_` and `ck_` get 403, an unknown, malformed or other project's id gets 404) returns 200 with a new `signing_secret`; for 24 hours after it deliveries carry two signatures, the new and the replaced secret's, then one; a second rotation drops the oldest at once; rotation leaves `state` and pending deliveries alone and works on a disabled webhook. A registration's optional `auth_token` (1 to 4096 bytes of U+0021 to U+007E; anything else is 422 on `auth_token` without echo) is sent as `Authorization: Bearer <token>`; re-registering replaces or, without the field, clears it and keeps the secret; webhooks show only `has_auth_token`. A 401 or 403 to a webhook with a token disables it with a reason naming rejected credentials; without a token they fail the event without retry and the webhook stays `active`. A webhook registered before signing existed (no secret) gets one before its next delivery. Neither token nor secret reaches `server.log`.
- `webhooks-list-delete` lists webhooks newest first (`?change_request=<n>` for one change request; `pk_` keys may read) and deletes one with `DELETE …/webhooks/<id>` (204, then 404).
- `webhooks-no-url` never returns the URL: responses carry `url_host` and `url_sha256` only, the server log never holds the path or query, and the database stores the URL encrypted.
- `webhooks-delivery` POSTs each matching event with `Idempotency-Key` set to the event id, `User-Agent` `GoodFlows-Webhooks/1`, and a `goodflows-webhook/1` body (`format`, `project`, `webhook_id`, `event`) whose `event` equals the feed's event. Events recorded before the registration are never sent.
- `webhooks-retry` retries 408, 429 and 5xx with growing gaps (10 s, then 20 s, …), honours `Retry-After` on 429 and holds the webhook's other events until then, and does not retry other 4xx or 3xx answers (404 and 410 disable the webhook instead; redirects are never followed). `last_delivery` shows the latest status or error.
- `webhooks-disable` disables a webhook (`state` `disabled` with a `disabled_reason`) when its receiver answers 404 or 410, when its host resolves to a private, loopback or other refused address (IPv4-mapped IPv6 included), or when the key that registered it is revoked, expired or no longer exists, and drops its pending deliveries.
- `webhooks-cleanup` deletes, on the 5-minute sweep, webhooks of a change request merged or closed more than 7 days ago (counted from the later of that and the webhook's first registration) and webhooks disabled more than 7 days ago. Deleting a project deletes its webhooks and pending deliveries.

## How to get to it (user POV)

- Call `POST`, `GET $GF_URL/api/v1/projects/<slug>/webhooks` and `DELETE …/webhooks/<id>` with a dashboard-created key, or use Swagger UI at `$GF_URL/api/v1/docs`.
- Call `POST $GF_URL/api/v1/projects/<slug>/webhooks/<id>/rotate_secret` with an `sk_` key to rotate a webhook's signing secret.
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
- **Signing and bearer token.** Install the official library once outside the repo (`python3 -m venv <dir> && <dir>/bin/pip install standardwebhooks`) and verify each logged delivery with `Webhook(secret).verify(body, headers)` from `standardwebhooks.webhooks`, using the receiver log's raw `body` and lower-cased `headers`; flip one body byte to see it fail. Keep `signing_secret` from the 201 register response (it is never shown again). Rotate with `$C api rot POST /api/v1/projects/verify-wh/webhooks/<id>/rotate_secret`; the next delivery has two signatures, each verifying with one secret alone. The end of the 24-hour window cannot be driven in one run: `$C db` is read-only, so backdating `signing_secret_rotated_at` is refused; report it as unreachable. Register with `"auth_token":"tok-A"`: the list shows `has_auth_token: true` and the delivery carries `authorization: Bearer tok-A`. Script the receiver `{"status":401}` (or 403) on it: one attempt, then `disabled` with a reason naming rejected credentials. The same answers to a webhook without a token leave it `active`. A `ck_` key for the 403 check comes from `POST /api/v1/projects/<slug>/cache-keys` with the `sk_` key.
- **Upgrade path.** For a webhook made before signing existed, check out the base commit in a temporary worktree outside the repo (`git worktree add --detach <dir> <base sha>`), run `mix ecto.setup` there with its own `BRANCH_DB`, start that server on another port, make a key in its dashboard and register a webhook. Stop it, run `mix ecto.migrate` from the repo's `app/` with the same `BRANCH_DB`, start the branch's server on that database and record an event: the delivery carries all three signing headers. Rotate, then verify the next delivery with the returned secret. Drop that database and remove the worktree afterwards.
- **Retries.** Script the receiver `[{"status":503},{"status":503},{"status":200}]` and record an event: three requests about 10 s and 20 s apart, and `last_delivery.status` reads 503 between them and 200 at the end. Script `[{"status":429,"headers":{"Retry-After":"5"}},{"status":429},{"status":200}]`: the second request comes 5 s after the first, and a second event waits until the first is delivered.
- **Disable.** Set the receiver's default to `{"status":410}` while a delivery waits after a 503: the webhook reads `disabled` and `$C db "select count(*) from project_webhook_deliveries"` is 0. Revoke the key that registered a webhook in the dashboard: the webhook reads `disabled` with a reason naming the revoked key.
- **Refused hosts.** Add `10.0.0.5 private.wh.test` to `/etc/hosts` (back it up first and restore it after), register `https://private.wh.test/hook`, and record an event: the webhook reads `disabled` with a reason naming the RFC 1918 range, and nothing is sent.
- **Cleanup.** The sweep runs every 5 minutes (`select started_at from pgflow.runs where flow_slug = 'cache_sweep'` shows the schedule); its counts `webhooks_finished`, `webhooks_expired` and `webhooks_key_disabled` are not in `server.log` but in the run's output: `$C db "select output from pgflow.runs where flow_slug='cache_sweep' order by started_at desc limit 1"`. Removing finished and long-disabled webhooks needs them to be 7 days old, and `$C db` is read-only, so that part is unreachable in one run; read the sweep output above as proof the sweep runs, and report the removal as unreachable.
- **Project delete.** In a second project with no change requests, register a project-wide webhook whose receiver answers 503 and write a review policy version: a delivery waits. `DELETE /api/v1/projects/<slug>` is 204, and the webhook and delivery rows are gone.
- **Proof.** Keep the `api/` files, the receiver logs (`__log` output), `db` reads, and the sweep output.

## Gotchas

- A receiver's `/__script` queue answers every delivery that reaches it, from any webhook. Give a retry or `Retry-After` check its own receiver port with only one webhook on it, or another webhook's deliveries use up the scripted answers.
- `signing_secret` appears only in the 201 register and the rotate responses; mask `whsec_…` before pasting responses into notes, and never write a secret or token into `run.md`.
- The Standard Webhooks library rejects a `webhook-timestamp` more than 5 minutes old, so verify logged deliveries soon after they arrive.
- `GET /__log` fails until the receiver has logged its first request, because the log file does not exist yet.
- Receiver logs keep header names in lower case (`idempotency-key`, `user-agent`); look them up that way.
- A 503 makes only that event wait; the webhook's next event is still sent. Only a 429 holds the whole webhook. To have a 410 answer a retry, record two events, let both get a 503, then set the default to 410.
- Registration does not resolve the host; the check happens at delivery, so a private host registers with 201 and is disabled at the first matching event.
- `$C api` always calls the run's instance. A second instance (for the loopback-webhooks setting off, as `mix run --no-start` with `webhooks_allow_loopback` false on another port) must be called with `curl` and its own URL.
- Deleting webhooks between steps keeps the 100-webhook limit and the receiver logs readable.
- The orb's resolver honours `/etc/hosts` and a loopback DNS server named in `/etc/resolv.conf`; always restore both files and check them with a checksum taken before the change.
