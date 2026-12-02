---
format: goodflows-verification/1
change: add-event-actor-channel
base: 634ce8a680a4f7ebc7a2424f00acdc488505bb19
deltas:
  "project-events": d00c98ca6ae3390d259ae2b0ed057fb0631fb45a66bb4073ef222e94d72b7171
files:
  "app/lib/good_flows/project_events.ex": 27423a826fb30d6fe9a3bdec5e943d4e1de739ce12d0d966a6c7c1c7043eeec4
  "app/lib/good_flows/project_events/event.ex": e10d555c75ccc803b61099d323290f0286a8e6df46903c6c9875aa3819cf8a84
  "app/lib/good_flows_web/controllers/api/v1/event_json.ex": 9ffd049449f331f973d21c6e17be0e14cec0b6c1354e63b8ef9d63304b256085
  "app/lib/good_flows_web/schemas/project_event.ex": 5b59f1ace8e05806a98e6ec0444cea58262763ba2042202fcad95e776e52df08
  "app/priv/repo/migrations/20261202190000_add_actor_channel_to_project_events.exs": d574a1b2e19e6e4e6fce13613dc60e1c21c2351fadc863271cf17d1c5fa5387a
  "app/test/good_flows/mcp/mcp_tools_test.exs": c3f24ac301dd46aa2e016e58589f9d58a124cc087ba062a5e76322a5921230f4
  "app/test/good_flows/merge_leases_test.exs": a3032198a854c4e33a88302864c035e6f72f591d961eb1dbb1e65a1848659a95
  "app/test/good_flows/webhooks_delivery_test.exs": b51df2273ab13803e117258dfd1f29baafd5ace0ad51be55ee3651f5f449207a
  "app/test/good_flows_web/controllers/api/v1/change_request_review_flow_test.exs": 7e046e5541a01e5993f5ed96ba7b897fe67dc5aa1765802a2e3e14d786d23faa
  "app/test/good_flows_web/controllers/api/v1/event_controller_test.exs": 93eec41aea1e70b506c82ad36b1516e094b5b3051c2406802ce9805109a1f9d7
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": f09f7d00db61872acb25fbf4b896fb6f2b2e07c5ff0db18b170daf6d4d86a1fa
  "app/test/good_flows_web/controllers/api/v1/review_carry_test.exs": ad14e55ed161bab34189bd45853961c4bfcc93890d612a953133957cc5516fc9
  "app/test/good_flows_web/controllers/api/v1/review_controller_test.exs": 8ae1df8d4bde65b1e7f5c481f1fb73d34a31e22edc4b97d00e4d06f0ab79c774
open: []
---

# Verification: add-event-actor-channel

- **Spec to code (verify-spec-1):** each modified requirement is built. "Events have a fixed shape" stores the channel when an event is recorded (cli, dashboard, mcp, carried; null for server-made events, with no backfill). The actor stays non-null once a member or key is deleted, webhooks carry the channel, and `pk_` keys still see a null actor. "Change request edits are recorded" covers MCP task completion as `mcp` and API edits as `cli`. "The event feed is in the OpenAPI document" adds the `channel` enum. The 8 changed test files ran: 210 tests, 0 failures.
- **Code to spec (verify-drift-1):** each behavior in the diff traces to a requirement in the delta or to a durable requirement. No rows.
- **Bars (verify-bars-1, verify-bars-2):** change.md is identical to the approved text, and every decision (D1–D10), goal, non-goal and anti-goal is followed. Each Must scenario is pinned by a test that fails on a wrong implementation. The one suggestion (bars-1, the `actor` OpenAPI description) was fixed and re-verified.
- **QA (verify-qa-1):** scenarios 1–6 passed in the running app through real paths: `sk_` and `pk_` keys, dashboard clicks, MCP over OAuth, webhook deliveries, and an upgrade from the base commit's database. The run predicted the verdict from a dirty tree, so it was not uploaded.

Not verified: none. Every check was reported as verified.
