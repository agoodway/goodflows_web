---
format: goodflows-change/1
id: add-project-event-webhooks
status: archived
size: project
door: one_way
capabilities: [project-events, project-event-webhooks]
depends_on: []
goals:
  - {id: G1, text: "A harness that sleeps between turns, such as an Amp thread, is woken when a person answers a change request review, without keeping a process polling"}
  - {id: G2, text: "A woken agent reads only its own change request's events, from where it left off"}
  - {id: G3, text: "The server's side matches the contract the goodflows CLI and its Amp plugin are built against (goodflows change add-change-request-webhooks)"}
non_goals:
  - {id: N1, text: "A dashboard page for webhooks; they are managed through the API and the goodflows CLI in v1"}
  - {id: N2, text: "Recording webhook registration or deletion as project events"}
  - {id: N3, text: "Signing payloads; the receiver's URL is the credential, and a secret field can be added later without breaking clients"}
  - {id: N4, text: "The goodflows CLI command and the Amp plugin; they live in agoodway/goodflows"}
  - {id: N5, text: "Ordered delivery"}
anti_goals:
  - {id: A1, text: "A webhook URL, which is a credential, appearing in an API response, a log line or an error message"}
  - {id: A2, text: "An API key making the server send requests to hosts on its own network"}
  - {id: A3, text: "An event of a rolled-back change being delivered"}
  - {id: A4, text: "One slow or failing receiver delaying delivery to the others"}
decisions:
  - id: D1
    question: What does a delivery carry?
    answer: "The whole event as a write key reads it from the feed (id, type, number, data, actor, inserted_at), wrapped in a body with format goodflows-webhook/1, the project slug and the webhook id"
    by: user
    why: "Accepted recommendation: the agent can act on an answer and its note without another read, and only write keys can register, so nothing reaches a receiver that its key could not read already"
    rejected: [a thin event with id, type and number only]
  - id: D2
    question: What happens to a webhook filtered to one change request once it merges or closes?
    answer: "It is deleted 7 days after the change request merges or closes, unless the change request is reopened first"
    by: user
    why: "Accepted recommendation: receivers such as Amp thread URLs go dead after the work is done, and leftover webhooks would pile up toward the project limit"
    rejected: [keep until deleted or disabled]
  - id: D3
    question: Does a new webhook receive events recorded before it was registered?
    answer: "No; only events recorded after registration. A receiver reads anything older through the filtered feed"
    by: user
    why: "Accepted recommendation: backfill would flood a new receiver, and the feed already serves history"
    rejected: [deliver the retained events that match]
  - id: D4
    question: How are delivery failures shown?
    answer: "On the webhook itself, through last_delivery, state and disabled_reason. Server logs name the webhook id and the URL host, never the full URL"
    by: user
    why: "Accepted recommendation: the CLI already lists webhooks, and the URL is a credential (A1)"
    rejected: [a project event per failed delivery]
  - id: D5
    question: What are the routes, the webhook object and the registration rules?
    answer: "POST, GET and DELETE under /api/v1/projects/:project/webhooks; registration upserts on the project, the URL and the change request; the object and fields are as the requirements give them"
    by: agent
    why: "Agreed with the CLI and plugin thread (T-8d973632) after tbrewer approved the outline; the upsert lets the plugin re-register on every load without creating duplicates"
    rejected: [a separate PATCH route for types, account-scoped webhooks]
  - id: D6
    question: Which URLs may a webhook use, and where may delivery connect?
    answer: "https only, except http to a loopback host while a loopback-webhooks setting is on (development and test only, D17). At delivery, a host with any unspecified, loopback, private, shared, link-local (including metadata), unique-local or multicast address, or the IPv4-mapped form of one, is refused and the webhook disabled; delivery connects only to an address it checked. Redirects are not followed"
    by: agent
    why: "Any sk_ key can register a URL, so without these checks a key could make the server reach internal services (A2); following a redirect would bypass the address check"
    rejected: ["checking the address only at registration", "following redirects", "refusing only some of a host's addresses"]
  - id: D7
    question: How does delivery treat each response?
    answer: "2xx is delivered. A timeout after 10 seconds, a connection error, 408 and 5xx retry with exponential backoff. 429 retries after Retry-After (seconds or HTTP date), or the next backoff step when it is missing or invalid. Retries stop 24 hours after the event, which is then dropped for that webhook. 404 and 410 disable the webhook. Any other response, including 3xx and any other 4xx, fails that event without retrying. Delivery is at least once and unordered"
    by: agent
    why: "Amp makes a webhook URL unavailable when its thread is archived; a 400 or a redirect will not change on retry; 24 hours covers an orb or a receiver being down overnight"
    rejected: ["retry every failure for 24 hours", "give up after 1 hour"]
  - id: D8
    question: Where does a filtered feed read leave its cursor?
    answer: "At the highest event id it examined, even when no event matched, so a quiet change request does not keep returning the same cursor"
    by: agent
    why: "The CLI's events --follow and the plugin's resync rely on the cursor moving past other change requests' events"
    rejected: [the id of the last returned event only]
  - id: D9
    question: What does the feed do with a change_request that names no change request?
    answer: "422 on change_request, as for a non-numeric value"
    by: agent
    why: "Matches registration, which refuses an unknown change request with 422, and tells a caller its CR number is wrong instead of returning an empty feed forever"
    rejected: [an empty page]
  - id: D10
    question: How many webhooks may a project hold?
    answer: "100; one more is refused with 422"
    by: agent
    why: "Bounds the work each event adds to its transaction and the listing, which has no pagination"
    rejected: ["no limit", "a limit of 20"]
  - id: D11
    question: When are two registrations the same webhook?
    answer: "When project, change_request and the submitted URL bytes are equal, with no normalization; url_sha256 is the SHA-256 of those bytes, and concurrent identical registrations leave one webhook"
    by: agent
    why: "The plugin re-registers on every load, and the CLI can compute url_sha256 itself to find its webhook; the URL is stored with a random IV, so sameness needs its own digest"
    rejected: ["normalizing the URL first"]
  - id: D12
    question: What does the event's transaction write for deliveries?
    answer: "Only what makes delivery happen once committed; fanning out to each webhook may happen after commit"
    by: agent
    why: "Bulk recorders such as a project-wide recompute record one event per change request inside the per-project advisory lock; one job per webhook per event there would hold every writer of the project for up to 100 times as long"
    rejected: ["one queued job per matching webhook inside the transaction"]
  - id: D13
    question: What happens to pending deliveries of a webhook that gets disabled?
    answer: "They are dropped. A re-registration delivers only events recorded after it, as D3 does for a new webhook"
    by: agent
    why: "A disabled receiver is gone or refused; replaying a backlog to a re-registered URL would flood it with stale events the feed already serves"
    rejected: ["keep them and resume on re-registration"]
  - id: D14
    question: Do disabled webhooks count toward the limit, and do they expire?
    answer: "They count, and a disabled webhook is deleted 7 days after it was disabled unless it is registered again first"
    by: agent
    why: "Amp disables project-wide plugin webhooks when a thread is archived; without expiry they would pile up toward the limit, the problem D2 solves for change request webhooks"
    rejected: ["disabled webhooks never expire", "disabled webhooks do not count"]
  - id: D15
    question: May a webhook name a change request that is already merged or closed, and when does its 7-day clock start?
    answer: "Yes. The clock starts at the later of the change request's latest merge or close and the webhook's registration"
    by: agent
    why: "A late reader may still want events such as defects; counting from registration keeps such a webhook from vanishing at once, and the latest close covers close, reopen, close"
    rejected: ["refuse registration for merged or closed change requests"]
  - id: D16
    question: What exact types do clients parse, and what does last_delivery describe?
    answer: "id and webhook_id are string UUIDs, timestamps are ISO 8601 UTC, a missing change_request is returned as null and missing types as []. last_delivery describes the latest attempt, including one that will be retried"
    by: agent
    why: "The client is already built against these types; a receiver that is down for hours would otherwise show no failure until the 24-hour cap (D4); dev request logs print POST bodies today (A1)"
    rejected: ["last_delivery only on final outcomes"]
  - id: D17
    question: How is the loopback exception switched on?
    answer: "By a server setting that is on only in development and test, not by detecting production"
    by: agent
    why: "QA can then exercise both sides on a local server without a release build"
    rejected: ["checking whether the server runs in production"]
  - id: D18
    question: What does re-registering an active webhook change, and which registration starts the 7-day clocks?
    answer: "Re-registering an active webhook replaces its types and keeps every delivery it still owes. Only a new webhook, or a disabled one registered again, starts from events recorded after that registration. The merged or closed clock counts from the webhook's first registration; registering a disabled webhook again cancels its disabled clock"
    by: agent
    why: "The plugin re-registers on every load; dropping owed deliveries would lose the answer event G1 exists for, and restarting the clock on every load would keep finished webhooks forever"
    rejected: ["every re-registration starts fresh", "every re-registration restarts the merged or closed clock"]
  - id: D19
    question: How are deliveries to one webhook paced?
    answer: "One delivery is in flight per webhook at a time, oldest event first; a 429 pauses every pending delivery to that webhook until Retry-After. Deliveries to different webhooks run concurrently"
    by: agent
    why: "Amp accepts a burst of 10 then 10 a minute; sending in parallel would turn most attempts into 429s and starve the answer event the agent waits for"
    rejected: ["parallel deliveries per webhook", "a 429 pauses only its own event"]
  - id: D20
    question: What do DNS failures and IP-literal URLs do?
    answer: "A host that does not resolve, or a resolver timeout, retries like a connection error. A URL whose host is an IP literal in a refused range is refused at registration with 422 on url"
    by: agent
    why: "A brief DNS outage must not disable every webhook and drop its deliveries; an IP literal can be checked up front"
    rejected: ["disable on DNS failure"]
  - id: D21
    question: What happens to the durable feed requirements the filter changes?
    answer: "The build rewrites openspec/specs/project-events 'The cursor never skips an event' and 'Long-poll waits up to 30 seconds' so they hold for unfiltered reads and defer to this change for filtered ones"
    by: agent
    why: "project-events lives only under openspec; leaving them unconditional would make a verifier flag correct code"
    rejected: ["leave them as they are"]
  - id: D22
    question: What happens to a webhook when the key that last registered it is revoked?
    answer: "The webhook records the key that last registered it, and is disabled with a reason when that key is revoked or expires, dropping its pending deliveries like any disable. Registering it again with a valid sk_ key makes it active"
    by: user
    why: "Accepted recommendation: D1 sends full payloads because only write keys can register; a revoked key's receiver must not keep getting review notes, and the plugin registers again with the current key on its next load"
    rejected: ["keep delivering after revocation"]
  - id: D23
    question: Where does the build make the durable feed rewrites D21 names?
    answer: "In goodflows/specs/project-events/spec.md: 'The cursor never skips an event' and 'Long-poll waits up to 30 seconds' keep today's rules without change_request and defer to 'A filtered read moves its cursor past the events it skips' with it"
    by: agent
    why: "Found while building: D21 names openspec/specs/project-events, which no longer exists; the project-events capability now lives under goodflows/specs/"
    rejected: ["recreating openspec/specs/project-events"]
  - id: D24
    question: What happens to a webhook when the key that last registered it is deleted?
    answer: "It is disabled with a reason, as for a revoked key, dropping its pending deliveries; registering it again with a valid sk_ key makes it active"
    by: agent
    why: "Found while building: a key is deleted with its membership or user, which leaves the webhook with no registering key; delivering on would send full payloads (D1) for a key that no longer exists, which D22 rules out for a revoked one"
    rejected: ["keep delivering until the webhook is deleted"]
  - id: D25
    question: Which Retry-After values on a 429 count as invalid?
    answer: "A header that is not delay-seconds or an HTTP date, or that names a time more than 24 hours ahead, in either form; the next backoff step applies instead"
    by: agent
    why: "Found while building: D7 does not define an invalid Retry-After, and retries stop 24 hours after the event, so a longer pause can never be honored; honoring one, such as an HTTP date in year 9999, would leave an active webhook never claimed while deliveries pile up toward nothing"
    rejected: ["honor any future time", "clamp the pause to 24 hours"]
  - id: D26
    question: "With change_request and an after above the project's newest event, where does next_cursor stay?"
    answer: "At after: next_cursor is the highest of after, the last returned id and the newest id read before the page"
    by: user
    why: "Answered on change request #15 (question 1): a reader must never see its cursor move backwards"
    rejected: ["fall back to the newest id"]
  - id: D27
    question: Which field carries the 422 for the 101st webhook?
    answer: "detail, not url, types or change_request; the requirement pins it"
    by: user
    why: "Answered on change request #15 (question 2): the goodflows CLI and the Amp plugin retry this 422 and stop for good on 422s keyed url, types or change_request"
    rejected: ["leave the error key unspecified"]
  - id: D28
    question: Does the requirement state POST /webhooks's body rules?
    answer: "Yes: the strict-JSON rules of change request routes, with a 64 KiB limit (413, 415, 400, 422 on body)"
    by: user
    why: "Answered on change request #15 (question 3): the other strict-JSON routes state them"
    rejected: ["leave them implied"]
  - id: D29
    question: What happens to a URL with userinfo?
    answer: "Registration refuses it with 422 on url"
    by: user
    why: "Answered on change request #15 (question 4): delivery would drop the userinfo silently, so the receiver would see unauthenticated requests the registrant did not expect"
    rejected: ["accept it and drop the userinfo at delivery"]
left_to_builder:
  - "The storage of webhooks and pending deliveries, the job queue and its concurrency, as long as D12 holds (A3), the 100 limit holds under concurrent registrations without locking the project row that event inserts share, and a slow or failing receiver never delays delivery to another (A4): at least 10 deliveries to different webhooks run at once per node, and one receiver that never answers delays no other webhook's delivery"
  - "The exact backoff schedule within D7, as long as retries back off exponentially and stop 24 hours after the event"
  - "How the 7-day cleanups in D2 and D14 run, as long as each deletes within a day of its deadline"
  - "The wording of error messages and disabled_reason, with the bar that each names the input or state at fault and what to do next, and none contains the webhook URL beyond its host"
  - "Keeping openspec/specs/project-events consistent with these requirements, besides the rewrites D21 names"
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test"
---

## Why

tbrewer wants an agent that ships a change request to learn when a person answers its review. The companion change block-verdict-on-requested-changes lets an agent poll with `goodflows cr wait`, but harnesses such as Amp end a turn after handing the review to a person and sleep, and nothing wakes them. Amp plugins can receive webhooks and wake their thread, so the server needs to send events out, and a woken agent needs to read only its own change request's events.

## Context

Every change request, review, lease and stored change write records a project event through `GoodFlows.ProjectEvents.record/5` inside the writer's transaction, and `pg_notify` tells waiting feed readers on commit. `GET /api/v1/projects/:project/events` returns events after a cursor, oldest first, with an optional long-poll of up to 30 seconds; it filters by nothing but the cursor, and its `next_cursor` is the last returned event's id. Public keys see notes and actors redacted. A project that has any change request cannot be deleted today. The server makes no outbound HTTP calls for events today; `Req` is a dependency, PgFlow runs background jobs such as the verdict recompute, and `GoodFlows.Vault` encrypts stored secrets.

The goodflows CLI and the Amp plugin side, goodflows change add-change-request-webhooks in agoodway/goodflows, is built against the contract in this change and tested against a stub. Its plugin calls `amp.createWebhook`, whose capability URL is a credential, accepts bursts of 10 events refilling at 10 a minute and answers 429 with `Retry-After` beyond that, and becomes unavailable when the owning thread is archived. The plugin accepts only bodies with format `goodflows-webhook/1` and an integer event id, and dedupes on the event id.

## Approaches

1. Record what makes delivery happen in the event's transaction (D12) and deliver from background jobs after commit. Picked: it meets A3 without holding the per-project event lock for each webhook.
2. Deliver from the existing notify listener. Rejected: every node would send the same event, and a restart mid-delivery loses it.
3. No webhooks; agents follow the filtered feed. Rejected: it does not wake a harness that sleeps, which is the goal.
