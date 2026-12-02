---
format: qa-scenarios/2
source: intent
change: "add-webhook-auth-and-signing"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "A delivery verifies with a Standard Webhooks library"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "Every delivery is signed with Standard Webhooks v1"
        implied: true
  - id: 2
    name: "A retry gets a fresh timestamp and a valid signature"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "Every delivery is signed with Standard Webhooks v1"
        implied: true
  - id: 3
    name: "A webhook registered before the change is signed after rotation"
    priority: should
    covers:
      - capability: "project-event-webhooks"
        requirement: "Every delivery is signed with Standard Webhooks v1"
        implied: true
  - id: 4
    name: "Rotation signs with both secrets, then only the new one"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "Rotate a webhook's signing secret"
        implied: true
      - capability: "project-event-webhooks"
        requirement: "Every delivery is signed with Standard Webhooks v1"
        implied: true
  - id: 5
    name: "Only sk_ keys rotate, and only their project's webhooks"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "Rotate a webhook's signing secret"
        implied: true
  - id: 6
    name: "A second rotation drops the oldest secret"
    priority: should
    covers:
      - capability: "project-event-webhooks"
        requirement: "Rotate a webhook's signing secret"
        implied: true
  - id: 7
    name: "The signing secret is shown once, at creation"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "Register a webhook"
        implied: true
      - capability: "project-event-webhooks"
        requirement: "A webhook object never carries its URL"
        implied: true
  - id: 8
    name: "Re-registration replaces or clears the token and keeps the secret"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "Register a webhook"
        implied: true
  - id: 9
    name: "An invalid auth_token is refused without echo"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "Register a webhook"
        implied: true
  - id: 10
    name: "The token and secret never reach logs or other responses"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "A webhook object never carries its URL"
        implied: true
  - id: 11
    name: "A delivery carries the bearer token only when one is set"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "A delivery carries the feed event"
        implied: true
  - id: 12
    name: "A 401 or 403 disables only a webhook with a token"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "Delivery outcomes follow the response"
        implied: true
  - id: 13
    name: "The OpenAPI document describes rotation, the new fields and headers"
    priority: must
    covers:
      - capability: "project-event-webhooks"
        requirement: "The webhook routes are in the OpenAPI document"
        implied: true
---

# QA: add-webhook-auth-and-signing

Run these against a local server with the loopback-webhooks setting on, a seeded project with a change request, an `sk_`, a `pk_` and a `ck_` key of its account, and an `http://127.0.0.1` receiver that records each request's headers and raw body and answers with a status you choose.

## Scenarios

### 1. A delivery verifies with a Standard Webhooks library (Must)

1. Register a webhook for the receiver with the `sk_` key.
   - Expect: `201`, and `data.signing_secret` starts with `whsec_` and its base64 part decodes to 32 bytes.
2. Record an event of the project, such as a note on the change request.
   - Expect: the receiver gets one POST with `webhook-id` equal to the body's `event.id` and to `Idempotency-Key`, a `webhook-timestamp` within a minute of now, and a `webhook-signature` of one `v1,` entry.
3. Verify the recorded headers and raw body with the official Standard Webhooks library and the secret from step 1.
   - Expect: verification passes.
4. Change one byte of the recorded body and verify again.
   - Expect: verification fails.

### 2. A retry gets a fresh timestamp and a valid signature (Must)

1. Set the receiver to answer `503`, record an event, then set it to answer `200` and wait for the retry.
   - Expect: both attempts carry the same `webhook-id`, the second a later `webhook-timestamp`.
2. Verify each attempt with the library and the secret.
   - Expect: both verify.

### 3. A webhook registered before the change is signed after rotation (Should)

1. On a database migrated from before this change with an existing webhook, record an event.
   - Expect: the delivery carries all three Standard Webhooks headers.
2. Rotate that webhook's secret and record another event.
   - Expect: the second delivery verifies with the secret the rotation returned.

### 4. Rotation signs with both secrets, then only the new one (Must)

1. Register a webhook and keep its secret S1. Call `POST .../webhooks/:id/rotate_secret` with the `sk_` key.
   - Expect: `200`, `data.id` is the webhook's id, and `data.signing_secret` is a new `whsec_` secret S2 different from S1.
2. Record an event.
   - Expect: `webhook-signature` holds two `v1,` entries; the library verifies the delivery with S1 alone and with S2 alone.
3. Move the server's clock, or the rotation time, past 24 hours and record another event.
   - Expect: `webhook-signature` holds one entry; it verifies with S2 and not with S1.
4. List the webhooks.
   - Expect: the webhook's `state` and pending deliveries are unchanged by the rotation.

### 5. Only sk_ keys rotate, and only their project's webhooks (Must)

1. Call the rotation route with the `pk_` key, then the `ck_` key.
   - Expect: `403` both times, and the next delivery still verifies with the old secret alone.
2. Call it with a random UUID, and with the id of another project's webhook.
   - Expect: `404` both times, and the other project's webhook still verifies with its own secret.
3. Rotate a disabled webhook.
   - Expect: `200` with a new secret, and the webhook stays `disabled`.

### 6. A second rotation drops the oldest secret (Should)

1. With secret S1, rotate to S2, then rotate again to S3 within a minute, and record an event.
   - Expect: `webhook-signature` holds two entries that verify with S3 and S2; neither verifies with S1.

### 7. The signing secret is shown once, at creation (Must)

1. Register a new webhook.
   - Expect: `201` with `data.signing_secret`.
2. Register the same URL and change request again, then list the webhooks.
   - Expect: `200` without `signing_secret`, and no listed webhook has `signing_secret`.

### 8. Re-registration replaces or clears the token and keeps the secret (Must)

1. Register with `auth_token` `tok-A`, keep the secret, and record an event.
   - Expect: `has_auth_token` is `true`, and the delivery carries `Authorization: Bearer tok-A`.
2. Register the same URL and change request with `auth_token` `tok-B` and record an event.
   - Expect: the delivery carries `Authorization: Bearer tok-B` and still verifies with the secret from step 1.
3. Register it again without `auth_token` and record an event.
   - Expect: `has_auth_token` is `false`, the delivery has no `Authorization` header, and it still verifies with the step 1 secret.

### 9. An invalid auth_token is refused without echo (Must)

1. Register with an `auth_token` of `""`, one with a space, one of 4097 bytes, one with a non-ASCII character, and one that is a number.
   - Expect: `422` with the error on `auth_token` each time; no response body contains the submitted value, and no webhook is created.
2. Register with an `auth_token` of exactly 4096 visible ASCII bytes.
   - Expect: `201`.

### 10. The token and secret never reach logs or other responses (Must)

1. With request and query logging at debug, register with a distinctive `auth_token`, register the same URL and change request again with a second distinctive `auth_token`, rotate the secret, let a delivery fail with `500`, and let one succeed.
   - Expect: the server log contains neither token nor either secret.
2. List the webhooks.
   - Expect: no response contains the token; the webhook shows `has_auth_token: true`.

### 11. A delivery carries the bearer token only when one is set (Must)

1. Register one webhook with an `auth_token` and one without, both for every type, and record an event.
   - Expect: the first delivery carries `Authorization: Bearer <token>`; the second has no `Authorization` header; both bodies have `format` `goodflows-webhook/1` and the same fields as before this change.

### 12. A 401 or 403 disables only a webhook with a token (Must)

1. Register a webhook with an `auth_token`, set the receiver to answer `401`, and record two events.
   - Expect: one attempt is made; the webhook is `disabled` with a `disabled_reason` naming rejected credentials; the second event is not delivered.
2. Register the webhook again with the `auth_token`, set the receiver to answer `403`, and record an event.
   - Expect: the webhook is `disabled` again with the same kind of reason.
3. Register a different URL without an `auth_token`, set the receiver to answer `401` and then `403`, recording an event each time.
   - Expect: each event gets one attempt and is not retried, and the webhook stays `active`.
4. Set the receiver to answer `400` on a webhook with an `auth_token` and record an event.
   - Expect: the webhook stays `active`.

### 13. The OpenAPI document describes rotation, the new fields and headers (Must)

1. Fetch the OpenAPI document.
   - Expect: it has the `rotate_secret` route, `auth_token` on the registration request, `has_auth_token` on WEBHOOK, `signing_secret` on the create and rotate responses, and the `webhook-id`, `webhook-timestamp`, `webhook-signature` and `Authorization` delivery headers.
