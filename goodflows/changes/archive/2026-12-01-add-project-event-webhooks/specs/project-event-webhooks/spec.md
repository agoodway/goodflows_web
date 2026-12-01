## ADDED Requirements

### Requirement: Register a webhook
Refs: D5, D11, D15, D18, D20, D28, D29, G1, G3
`POST /api/v1/projects/:project/webhooks` SHALL take `url`, `change_request` (a change request number of the project in any state, or null for every change request) and `types` (event types of the feed; an empty list or a missing field means every type), require an `sk_` key of the project's account, and return `{"data": WEBHOOK}`, with a missing `change_request` returned as `null` and a missing `types` as `[]`. Two URLs are the same when their submitted bytes are equal, with no normalization. A registration with the same project, URL and `change_request` as an existing webhook SHALL replace its `types`, set its `state` to `active`, clear `disabled_reason`, and return `200`; any other SHALL create a webhook and return `201`. Two concurrent registrations with the same project, URL and `change_request` SHALL leave one webhook. `pk_` and `ck_` keys MUST get `403`. An unknown type, an unknown change request, a malformed URL, a URL that carries userinfo (`user:pass@`, `user@` or an empty `@`), or a URL whose host is an IP literal in a refused range MUST return `422` on that field. The body MUST follow the strict-JSON rules of change request routes: a body over 64 KiB returns `413`, a non-JSON Content-Type or a Content-Encoding other than `identity` returns `415`, malformed JSON returns `400`, and nesting deeper than 8 levels, duplicate keys, U+0000 in a string and integers beyond ±(2^53-1) return `422` on `body`. Validation errors MUST NOT echo submitted values.

### Requirement: A webhook object never carries its URL
Refs: D4, D5, D16, A1
WEBHOOK SHALL be `id` (a string UUID), `change_request`, `types`, `url_host`, `url_sha256` (the hex SHA-256 of the submitted URL bytes), `state` (`active` or `disabled`), `disabled_reason` (null or text), `inserted_at` (ISO 8601 UTC) and `last_delivery` (null, or `event_id`, `at` (ISO 8601 UTC), `status` (the HTTP status or null) and `error` (null or bounded text)). `last_delivery` SHALL describe the latest delivery attempt, including one that will be retried. No API response, log line, including request parameter logs, or error message SHALL contain the URL beyond its host, and the server SHALL store the URL encrypted.

### Requirement: Webhook URLs reach only public https hosts
Refs: D6, D17, D29, A2
Registration SHALL accept only `https` URLs of at most 2048 bytes and without userinfo, except `http` to a loopback host while the server's loopback-webhooks setting is on; that setting SHALL be on only in development and test. At each delivery the server SHALL resolve the host, refuse it when any of its addresses is unspecified, loopback, private (RFC 1918), shared (100.64.0.0/10), link-local (including 169.254.169.254), unique-local (fc00::/7), multicast, or the IPv4-mapped form of any of these, and then disable the webhook with a reason; while the loopback-webhooks setting is on, a loopback address of an `http` loopback URL SHALL be allowed. Delivery SHALL connect only to an address it checked, and MUST NOT follow redirects.

### Requirement: A project holds at most 100 webhooks
Refs: D10, D27
Registering a new webhook when the project already holds 100, active or disabled, SHALL return `422` with its error on `detail`, not on `url`, `types` or `change_request`, and create nothing; concurrent registrations MUST NOT take a project past 100. Re-registering an existing webhook SHALL succeed at the limit.

### Requirement: List and delete webhooks
Refs: D5, G3
`GET /api/v1/projects/:project/webhooks` SHALL accept any key that may read the project's events and return `{"data": [WEBHOOK]}`, newest first, with an optional `change_request` filter; a value that is not a positive integer or names no change request of the project MUST return `422` on `change_request`. `DELETE /api/v1/projects/:project/webhooks/:id` SHALL require an `sk_` key, delete the webhook and return `204`; an unknown id, or one of another project, MUST return `404`. A deleted webhook SHALL receive no further delivery, including retries already queued; a request already in flight when the delete commits may still arrive.

### Requirement: Matching events are delivered only once committed
Refs: D3, D12, D18, A3, G1
Every `active` webhook of the project whose `change_request` is null or the event's change request, and whose `types` is empty or includes the event's type, SHALL get one delivery of every committed event. What makes that delivery happen SHALL be written in the transaction that records the event, so an event of a rolled-back transaction MUST NOT be delivered. A new webhook, or a disabled one registered again, SHALL receive only events recorded after that registration. Re-registering an active webhook SHALL keep every delivery it still owes.

### Requirement: A delivery carries the feed event
Refs: D1, G3
Each delivery SHALL be an HTTP `POST` to the URL with `Content-Type: application/json`, `Idempotency-Key` set to the event id in decimal, `User-Agent: GoodFlows-Webhooks/1`, and the body `{"format": "goodflows-webhook/1", "project": <project slug>, "webhook_id": <webhook id as a string UUID>, "event": EVENT}`, where EVENT is the event object exactly as `GET .../events` returns it to an `sk_` key, with an integer `id`. Delivery SHALL be at least once and MAY be out of order.

### Requirement: Delivery outcomes follow the response
Refs: D7, D13, D19, D20, D22, D24, D25, D4, A4
A `2xx` response SHALL mark the event delivered. A webhook SHALL have one delivery in flight at a time, oldest event first; deliveries to different webhooks run concurrently. A timeout after 10 seconds, a connection error, a host that does not resolve, a `408` or a `5xx` SHALL retry with exponential backoff. A `429` SHALL pause every pending delivery to that webhook until its `Retry-After` (seconds or an HTTP date), or after the next backoff step when the header is missing, is not delay-seconds or an HTTP date, or names a time more than 24 hours ahead. Retries SHALL stop 24 hours after the event, which is then dropped for that webhook. A `404` or `410` SHALL disable the webhook with a reason. Any other response, including `3xx` and any other `4xx`, SHALL fail the event without retrying. Disabling a webhook SHALL drop its pending deliveries. A webhook SHALL be disabled with a reason when the key that last registered it is revoked, expires or is deleted. A slow or failing receiver MUST NOT delay delivery to another webhook.

### Requirement: Finished webhooks are deleted after 7 days
Refs: D2, D14, D15, D18
A webhook whose `change_request` names a change request that is `merged` or `closed` SHALL be deleted 7 days after the later of that change request's latest merge or close and the webhook's first registration, unless the change request is reopened before then. A `disabled` webhook SHALL be deleted 7 days after it was disabled unless it is registered again before then. Other webhooks with `change_request` null SHALL be kept.

### Requirement: Deleting a project deletes its webhooks
Refs: A1
Deleting a project SHALL delete its webhooks and their pending deliveries, and send nothing more for it. Webhooks and pending deliveries MUST NOT block project deletion.

### Requirement: The webhook routes are in the OpenAPI document
Refs: G3
The OpenAPI document SHALL describe the three webhook routes, the WEBHOOK object and the delivery body.
