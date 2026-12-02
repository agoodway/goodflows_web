---
format: goodflows-change/1
id: add-event-actor-channel
status: archived
size: small
door: one_way
capabilities: [project-events]
depends_on: []
goals:
  - {id: G1, text: "A client reading the event feed or a webhook delivery can tell whether a person acted through the CLI, the dashboard or MCP, so a harness can say how a review answer or scenario set approval was given"}
non_goals:
  - {id: N1, text: "Filtering the event feed by channel"}
  - {id: N2, text: "Changes to the goodflows CLI, its Amp plugin, or the gf-change-land skill; reading the new field there is a follow-up in agoodway/goodflows"}
  - {id: N3, text: "Changing the channel stored on answers or scenario set decisions"}
anti_goals:
  - {id: A1, text: "A channel value that looks authoritative but was guessed"}
  - {id: A2, text: "A public key learning how a team's members act"}
decisions:
  - id: D1
    question: What does the event actor carry?
    answer: "actor is {user_id, key_id, channel}, with channel one of cli, dashboard, mcp or carried: the values answers in cr review already use"
    by: user
    why: "Accepted recommendation: one vocabulary across answers, scenario decisions and events"
    rejected: [a separate top-level channel field, a new set of values]
  - id: D2
    question: What channel do events recorded before this change show?
    answer: "null, with no backfill"
    by: user
    why: "Accepted recommendation: a backfill could only guess from key_id and would label every past MCP action as dashboard (A1); events age out within 90 days"
    rejected: [backfill from key_id]
  - id: D3
    question: What does the answer_recorded event of a carried answer show?
    answer: "channel carried, with user_id and key_id of whoever reported the new head, as today"
    by: user
    why: "Accepted recommendation: the event describes the carry, and the original answer's channel stays visible through carried_from_head and its own earlier event"
    rejected: [the original answer's channel]
  - id: D4
    question: Do public keys see the channel?
    answer: "No; pk_ keys keep seeing actor null"
    by: user
    why: "Accepted recommendation: how a person acted says something about how a team works, and public keys see no actor today (A2)"
    rejected: [show channel to pk_ keys]
  - id: D5
    question: Do webhook deliveries carry the channel?
    answer: "Yes; deliveries keep carrying the event exactly as an sk_ key reads it"
    by: user
    why: "Accepted recommendation: one rule for what a delivery holds; webhook receivers such as a harness gain the same information as the feed"
    rejected: [strip channel from deliveries]
  - id: D6
    question: Does the fixed-shape requirement name every channel?
    answer: "Yes; it is rewritten to describe API key, dashboard, MCP and carried actors"
    by: user
    why: "Accepted recommendation: today it describes only API-key and dashboard actors, so an MCP action reads as a dashboard one"
    rejected: [leave the requirement as it is]
  - id: D7
    question: What channel do events written by the old code during the deploy window show?
    answer: "null, like events from before the change. A feed read or webhook attempt served by old code during the deploy window, or after a rollback, renders the actor without a channel key, as today; clients treat a missing channel like null. Rolling back is harmless to stored data, and the channels come back with the new code"
    by: agent
    why: "Migrations run as a separate step before the new code serves, so a mixed window is real; requiring old nodes gone before any read would add deploy machinery for a field nothing depends on for correctness"
    rejected: [a non-null column with a default, serve reads only once every node runs the new code]
  - id: D10
    question: What actor do retarget, parent and task_completed events show when the change came from the dashboard or MCP?
    answer: "The member with key_id null and the matching channel, as the fixed-shape requirement gives; the durable text that names only the request's key is rewritten"
    by: agent
    why: "MCP already completes tasks with no key, so the durable 'request's key and that key's membership' wording contradicted the code and would contradict the rewritten actor rule"
    rejected: [leave the durable wording]
  - id: D9
    question: What does actor show once the member and key behind an event are deleted?
    answer: "An event with a stored channel keeps a non-null actor, {user_id: null, key_id: null, channel: <stored>}. An event without a stored channel whose membership and key were deleted keeps actor null, as today"
    by: agent
    why: "The event's membership and key are nilified on delete, so dropping the actor then would hide a channel that is still known; actor null stays reserved for events with nothing to show"
    rejected: [actor null whenever both ids are null, as today]
left_to_builder:
  - "The column type and migration details, as long as adding it needs no table rewrite or long lock on the events table"
  - "How the OpenAPI ProjectEvent schema documents channel, as long as its actor description covers events whose member was deleted"
  - "The wording of any error message, with the bar that it names the input or state at fault and what to do next"
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test"
---

## Why

tbrewer wants a person to stay in their agent harness while a change request goes from `needs_review` to merged. The gf-change-land skill reports who approved a scenario set or answered a review item, and when, from the event feed, but it cannot say whether that happened in the web UI, through MCP or with the CLI. On change request #23 the scenario set was approved outside the thread and the agent could not tell where.

## Context

Every recorded event goes through `GoodFlows.ProjectEvents.record/5` with either no actor (server-made events) or an actor that already carries a channel: `cli` for an API key, `dashboard` for a signed-in member, `mcp` for an OAuth MCP client, and `carried` for an answer copied to a new head. The events table stores only the membership and the key, so the feed's `actor` is `{user_id, key_id}`, and dashboard and MCP actions both show `key_id` null. Answers and scenario set decisions store their channel on their own rows and expose it in `cr review` and `cr scenarios list`. Events are kept 90 days. The durable change-request-review and qa-scenario-sets specs do not list `mcp` among answer and decision channels although the code stores it; N3 leaves that for another change. An event's membership and key are set to null when the member or key is deleted, and the feed then shows `actor` null.

## Approaches

1. Store the channel on each event when it is recorded. Picked.
2. Join the answer or decision row when the feed is read. Rejected: it covers only answer and scenario decision events, adds a join to every read and delivery, and must match rows by item, head or digest.
3. Derive the channel from `key_id`. Rejected: it cannot tell the dashboard from MCP.
