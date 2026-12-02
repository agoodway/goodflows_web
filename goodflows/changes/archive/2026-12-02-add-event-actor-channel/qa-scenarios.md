---
format: qa-scenarios/2
source: intent
change: "add-event-actor-channel"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Each channel shows on its events"
    priority: must
    covers:
      - capability: "project-events"
        requirement: "Events have a fixed shape"
        implied: true
  - id: 2
    name: "A carried answer's event shows carried"
    priority: must
    covers:
      - capability: "project-events"
        requirement: "Events have a fixed shape"
        implied: true
  - id: 3
    name: "Older and server-made events carry no guessed channel"
    priority: must
    covers:
      - capability: "project-events"
        requirement: "Events have a fixed shape"
        implied: true
  - id: 4
    name: "Public keys see no actor, webhooks see the channel"
    priority: must
    covers:
      - capability: "project-events"
        requirement: "Events have a fixed shape"
        implied: true
  - id: 6
    name: "An MCP task completion shows the member and mcp"
    priority: must
    covers:
      - capability: "project-events"
        requirement: "Change request edits are recorded in the project feed"
        implied: true
  - id: 5
    name: "The OpenAPI document describes channel"
    priority: must
    covers:
      - capability: "project-events"
        requirement: "The event feed is in the OpenAPI document"
        implied: true
---

# QA: add-event-actor-channel

Run these against a local server with a seeded project and change request, a member who can sign in to the dashboard and to an MCP client, that member's `sk_` key, a `pk_` key, and a webhook receiver on loopback.

## Scenarios

### 1. Each channel shows on its events (Must)

1. With the `sk_` key, answer one review item; in the dashboard, answer another; through the MCP client, approve the intent set.
   - Expect: reading the feed with the `sk_` key, the CLI answer's `answer_recorded` event has `channel` `cli` and a `key_id`; the dashboard answer's has `channel` `dashboard` and `key_id` null; the `scenario_set_approved` event has `channel` `mcp` and `key_id` null; all three carry the member's `user_id`.

### 2. A carried answer's event shows carried (Must)

1. Approve an item at head H1, then push a head H2 with the same patch so the answer carries.
   - Expect: the `answer_recorded` event for H2 has `channel` `carried`, `carried_from_head` H1, and the `user_id` and `key_id` of the key that reported H2; the earlier H1 event still shows its original channel.

### 3. Older and server-made events carry no guessed channel (Must)

1. On a database with events recorded before the migration, including one from the dashboard and one from an API key, read the feed after migrating.
   - Expect: both events have `channel` null; the API-key event keeps its `key_id`.
2. Let a merge lease expire.
   - Expect: the `lease_expired` event has `actor` null.
3. Have a second member answer an item in the dashboard after the migration, then remove that member from the account and read the feed.
   - Expect: that `answer_recorded` event has `actor` with `user_id` null, `key_id` null and `channel` `dashboard`, not `actor` null.

### 4. Public keys see no actor, webhooks see the channel (Must)

1. Register a webhook for every type, then answer an item in the dashboard.
   - Expect: the delivery's `event.actor.channel` is `dashboard`.
2. Read the same event with the `pk_` key.
   - Expect: `actor` is null.

### 6. An MCP task completion shows the member and mcp (Must)

1. Through the MCP client, mark one of the change request's tasks done; then, with the `sk_` key, retarget the change request.
   - Expect: the `task_completed` event has the member's `user_id`, `key_id` null and `channel` `mcp`; the `cr_retargeted` event has the key's `key_id` and `channel` `cli`.

### 5. The OpenAPI document describes channel (Must)

1. Fetch `/api/v1/openapi`.
   - Expect: the ProjectEvent `actor` lists `channel` with the values `cli`, `dashboard`, `mcp`, `carried` and null.
