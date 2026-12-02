---
format: goodflows-change/1
id: add-webhook-auth-and-signing
status: archived
size: small
door: one_way
capabilities: [project-event-webhooks]
depends_on: []
goals:
  - {id: G1, text: "A project event webhook can trigger a Grok Bot routine, which accepts only requests carrying Authorization: Bearer <key>"}
  - {id: G2, text: "A receiver can check with any Standard Webhooks library that a delivery came from GoodFlows and was not altered"}
  - {id: G3, text: "A registrant can replace a lost or leaked signing secret without missing a delivery"}
non_goals:
  - {id: N1, text: "The Standard Webhooks asymmetric v2a (ed25519) scheme"}
  - {id: N2, text: "The Standard Webhooks endpoint-verification extension"}
  - {id: N3, text: "A web UI for webhooks"}
  - {id: N4, text: "Changes to the goodflows CLI or its Amp plugin"}
  - {id: N5, text: "Changing the goodflows-webhook/1 delivery body"}
anti_goals:
  - {id: A1, text: "A bearer token or signing secret appearing in a log line, an error message, or any API response other than the one that creates the secret"}
  - {id: A2, text: "A delivery whose signature does not verify against the exact bytes sent"}
  - {id: A3, text: "A receiver built against today's deliveries breaking"}
decisions:
  - id: D1
    question: Who makes the signing secret?
    answer: "GoodFlows generates it: whsec_ followed by the base64 of 32 random bytes. Registration never accepts one"
    by: user
    why: "Accepted recommendation: a registrant-chosen secret can be weak or reused, and the Standard Webhooks whsec_ format assumes the producer generates it"
    rejected: [accept a secret from the registrant]
  - id: D2
    question: Is signing always on or opt-in?
    answer: "Always on: every webhook has a secret and every delivery is signed. The migration gives existing webhooks a secret, which their registrants get by rotating"
    by: user
    why: "Accepted recommendation: receivers that do not check signatures ignore three extra headers, and one path is simpler than two"
    rejected: [opt-in signing per webhook]
  - id: D3
    question: How does a registrant give a bearer token?
    answer: "An optional auth_token field at registration, 1 to 4096 bytes of visible ASCII with no spaces, sent as Authorization: Bearer <auth_token>, stored encrypted, never returned; a webhook shows only has_auth_token. Anything else is 422 on auth_token without echoing the value"
    by: user
    why: "Accepted recommendation: Grok routines require a bearer key, and the same field serves any receiver that wants one"
    rejected: [userinfo in the URL, arbitrary custom headers]
  - id: D4
    question: What does a re-registration without auth_token do to a stored token?
    answer: "It clears it: the latest registration is the whole truth, as it is for types"
    by: user
    why: "Accepted recommendation: matches how types behaves, so rotating a token is just registering again"
    rejected: [keep the stored token when the field is missing]
  - id: D5
    question: What does a 401 or 403 from the receiver do?
    answer: "When the webhook has an auth_token, either disables it with a reason saying the receiver rejected its credentials, as 404 and 410 do. When it has none, either fails that event without retrying, as today"
    by: user
    why: "Accepted recommendation: a wrong or revoked token will not fix itself on the next event; a webhook without a token sent no credentials to reject, and proxies, WAFs or a rate-limited Grok routine may answer 403, so disabling those would break receivers built against today's deliveries (A3)"
    rejected: [fail each event without retrying, as today, disable on every 401 or 403, disable on 401 only]
  - id: D6
    question: What do the Standard Webhooks headers carry?
    answer: "webhook-id is the event id in decimal (Idempotency-Key stays, with the same value); webhook-timestamp is the attempt time in Unix seconds, new on every attempt; webhook-signature is v1,<base64 HMAC-SHA256> over webhook-id.webhook-timestamp.body"
    by: user
    why: "Accepted recommendation: the event id is stable across retries and holds no '.', and a fresh timestamp per attempt is what the spec's replay check expects"
    rejected: [a new id per attempt, the event's inserted_at as the timestamp]
  - id: D7
    question: When does the registrant see the signing secret?
    answer: "Once, in the 201 response that creates the webhook, and in the rotation response (D8); never in a re-registration, list or other response"
    by: user
    why: "Accepted recommendation: matches how cache keys show their token; a lost secret is replaced by rotating"
    rejected: [return it on every registration, a separate read route]
  - id: D8
    question: How is a signing secret rotated?
    answer: "POST /api/v1/projects/:project/webhooks/:id/rotate_secret with an sk_ key returns the new secret once. For 24 hours after, each delivery carries signatures from the new and the previous secret. An unknown id, or one of another project, is 404"
    by: user
    why: "Accepted recommendation: two signatures give receivers 24 hours, the retry window, to switch to the new secret; every attempt, including a retry, is signed when sent"
    rejected: [rotation by re-registering, an immediate cutover]
  - id: D9
    question: Does re-registering change the signing secret?
    answer: "No; re-registering an active or disabled webhook keeps its secret. Only rotation changes it"
    by: user
    why: "Accepted recommendation: the plugin re-registers on every load and would otherwise break its own receiver's verification"
    rejected: [a new secret on every registration]
  - id: D10
    question: What happens on a second rotation within 24 hours, or two rotations at once?
    answer: "Only one previous secret is kept: a second rotation drops the oldest at once. Concurrent rotations leave the last one to commit as current, and each response returns the secret it created"
    by: user
    why: "Accepted recommendation: rotating twice quickly means the first new secret was lost or leaked too, and one previous secret bounds the header"
    rejected: [keep every secret from the last 24 hours]
  - id: D11
    question: Which keys may rotate a secret?
    answer: "Only sk_ keys of the project's account; pk_ and ck_ keys get 403, as on register and delete"
    by: agent
    why: "Rotation returns a secret, which only a key that may register should see"
    rejected: [any key that may read the project's events]
  - id: D12
    question: Where does the secret appear in a response?
    answer: "As signing_secret inside data, next to the WEBHOOK fields, in the 201 registration response and the 200 rotation response; no other response has the field"
    by: agent
    why: "One shape for both responses that return a secret, and a client reads it next to the webhook id it belongs to"
    rejected: [a top-level signing_secret beside data]
  - id: D13
    question: Does rotation take a body or change the webhook's state?
    answer: "It takes no body, works on active and disabled webhooks alike, and changes neither state nor pending deliveries"
    by: agent
    why: "A registrant may rotate a disabled webhook before registering it again; rotation is about the secret only"
    rejected: [refuse rotation of disabled webhooks]
  - id: D14
    question: What happens to the secrets and token when a webhook is deleted?
    answer: "Secrets and the token are deleted with their webhook"
    by: agent
    why: "A secret kept beyond its use is only something more to leak (A1)"
    rejected: [keep the previous secret until the next rotation]
  - id: D15
    question: Does every secret a concurrent rotation returns verify deliveries?
    answer: "Yes. Rotations of one webhook run one after another, so the earlier rotation's secret becomes the previous secret of the later one, and every returned secret verifies deliveries until a later rotation drops it"
    by: agent
    why: "Without this, the losing rotation of two at once would return a 200 with a secret that never verifies a delivery"
    rejected: [let the losing rotation's secret be lost]
  - id: D16
    question: Is webhook-id unique per webhook or per event?
    answer: "Per event: two webhooks that match one event get the same webhook-id, as they get the same Idempotency-Key today. A receiver behind several webhooks dedupes on the body's webhook_id together with webhook-id"
    by: agent
    why: "Keeps webhook-id equal to Idempotency-Key and to the event id the Amp plugin already dedupes on; each body still differs by webhook_id, so signatures stay per webhook"
    rejected: [a webhook-id made from the webhook and event ids]
  - id: D17
    question: How do webhooks without a secret get one, including those the old code registers during the deploy?
    answer: "Any webhook that has no signing secret when a delivery attempt is made gets one generated and stored before that attempt, so every attempt is signed. Its registrant gets it by rotating"
    by: agent
    why: "Release migrations start only the repo, not the vault, so encrypting in the migration is awkward; and the old code can insert webhooks without a secret between the migration and the new code serving, which a NOT NULL column would turn into 500s"
    rejected: [fill secrets in the migration with a NOT NULL column, send unsigned deliveries until rotation]
  - id: D18
    question: Which secrets sign an attempt that races a rotation?
    answer: "The secrets current when the attempt is signed. An attempt signed before a rotation commits carries only the signatures from before it"
    by: agent
    why: "The 24-hour overlap exists so receivers accept either secret while switching; locking every attempt against rotation would hold delivery for no gain a receiver following the overlap can see"
    rejected: [re-read secrets under a lock that orders attempts against rotation]
  - id: D19
    question: Does rotation change which key last registered the webhook?
    answer: "No; any sk_ key of the account may rotate, and the webhook keeps the key that last registered it, so revoking that key still disables it"
    by: agent
    why: "Rotation is about the secret only (D13); moving the registrant would let a rotation keep a revoked key's webhook alive"
    rejected: [rotation records the rotating key as the registrant]
left_to_builder:
  - "Storage of the secrets and token, as long as they are redacted from inspect output"
  - "The order of the two signatures in webhook-signature during the overlap"
  - "The wording of error messages and of the disabled_reason for 401 and 403, with the bar that each names the input or state at fault and what to do next"
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test, and that signatures are checked with a verifier written from the Standard Webhooks spec, not one derived from the server's signing code"
---

## Why

tbrewer wants GoodFlows project events to wake Grok Bot routines. A routine's webhook trigger accepts a JSON POST to an https URL, but only with `Authorization: Bearer <key>`, and GoodFlows webhooks cannot send that header today. While adding the token, tbrewer also wants deliveries signed, so receivers GoodFlows' users write themselves can tell a delivery came from GoodFlows, using the Standard Webhooks spec so off-the-shelf libraries verify it.

## Context

Deliveries are built in `GoodFlows.Webhooks.Sender`, which sends `Content-Type`, `Idempotency-Key` (the event id), `User-Agent` and `Host`, and nothing else; the body is the `goodflows-webhook/1` JSON, which already carries `webhook_id`, so each webhook gets its own bytes. The URL is stored with `GoodFlows.Encrypted.Binary` and never shown beyond its host. Registration upserts on the project, the URL's SHA-256 and the change request, and refuses URLs with userinfo. Phoenix request logs filter parameters whose names contain `password`, `token` or `url`; only the webhook insert turns off Ecto query logging, so an update logs its values before encryption. `Release.migrate` starts the repo but not `GoodFlows.Vault`. The goodflows CLI reads webhook objects as untyped JSON, so new fields do not break it, and neither it nor the Amp plugin sends `auth_token`; a Grok webhook is registered through the API, and a CLI re-registration of the same URL would clear its token (D4).

Grok routines allow 200 runs an hour per routine and 300 across routines; registrants should narrow `types` and `change_request`. Which status Grok returns past those limits is not known; a `429` is already handled.

## Approaches

1. Standard Webhooks symmetric `v1` signing with a per-webhook secret, plus an optional bearer token. Picked.
2. Asymmetric `v2a` with one key pair per environment. Rejected: it is not HMAC, library support is thinner, and it adds key management GoodFlows does not have.
3. Both `v1` and `v2a`. Rejected: more surface than any receiver needs now.
4. A Stripe-style `t=…,v1=…` header. Rejected in favor of a published standard with libraries.
