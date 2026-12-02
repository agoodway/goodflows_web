## MODIFIED Requirements

### Requirement: Events have a fixed shape
Refs: D1, D2, D3, D5, D6, D7, D9, G1, A1
Each event SHALL have `id` (its cursor), `type`, `number` (the change request number, or null when the event concerns none), `data`, `actor` and `inserted_at`. `actor` SHALL be null for server-made events, and otherwise `user_id`, `key_id` and `channel`: `key_id` and `channel` `cli` for an event caused by an API key; `key_id` null and `channel` `dashboard` for an event caused by a signed-in member in the dashboard; `key_id` null and `channel` `mcp` for an event caused by a member through an MCP client; and `channel` `carried` for the `answer_recorded` event of an answer carried to a new head, with the `user_id` and `key_id` of the request that reported that head. `channel` SHALL be the channel of the action that recorded the event, stored with the event when it is recorded, and null for an event recorded without one, including every event recorded before this field existed. An event with a stored `channel` SHALL keep a non-null `actor` after its member or key is deleted, with `user_id` or `key_id` null for what was deleted; an event without one whose member and key are both deleted keeps `actor` null. Webhook deliveries SHALL carry `channel` as part of the event, which they carry exactly as an `sk_` key reads it. `type` MUST be one of the types listed in this requirement's scenarios.

#### Scenario: Event fields
- **WHEN** a client reads a `verdict_changed` event for change request 42
- **THEN** the event has `id`, `type` `verdict_changed`, `number` `42`, `data`, `actor` and `inserted_at`

#### Scenario: Event types
- **WHEN** a client reads the feed
- **THEN** each event's `type` is one of `cr_state_changed`, `cr_retargeted`, `cr_parent_changed`, `cr_dependencies_changed`, `verdict_changed`, `scenario_set_uploaded`, `scenario_set_approved`, `scenario_set_rejected`, `answer_recorded`, `answer_withdrawn`, `task_created`, `task_completed`, `policy_version_created`, `lease_acquired`, `lease_renewed`, `lease_expired`, `lease_released`, `defect_recorded`, `workflow_run_stored`, `verify_run_stored`, `change_pushed` and `change_deleted`

#### Scenario: Event without a change request
- **WHEN** a client reads a `policy_version_created` event, a `change_pushed` or `change_deleted` event, or the `defect_recorded` event of an unattributed defect
- **THEN** its `number` is null

#### Scenario: Lease event fields
- **WHEN** a client reads a `lease_acquired` event for change request 42
- **THEN** the change request number is the top-level `number` `42`, the acquiring key is the top-level `actor`, and `data` holds neither

#### Scenario: Dashboard answer event
- **WHEN** member M answers an item of change request 42 in the dashboard and an `sk_` client then reads the feed
- **THEN** the `answer_recorded` event has `number` `42` and `actor` with M's `user_id`, `key_id` null and `channel` `dashboard`

### Requirement: Change request edits are recorded in the project feed
Refs: D6, D10
The feed SHALL record `cr_retargeted` when a retarget changes a change request's target branch, `cr_parent_changed` when setting or clearing a parent changes it, and `task_completed` when a task moves to `done`. Each is written in the transaction that makes the change, with the change request's `number`. Its `actor` is the one "Events have a fixed shape" gives the request that made the change: the request's key and that key's membership for an API request, or the member with `key_id` null for a change made in the dashboard or through an MCP client.

#### Scenario: Retarget records one event
- **WHEN** an `sk_` key retargets change request 42 from `main` to `release/2`
- **THEN** the feed gains one `cr_retargeted` event with `number` `42` and that key as `actor`

#### Scenario: Rejected retarget
- **WHEN** a retarget responds with an error
- **THEN** no `cr_retargeted` event is recorded

### Requirement: The event feed is in the OpenAPI document
Refs: D1, D4
`GET /api/v1/projects/{project}/events` SHALL be described in `/api/v1/openapi` with `after`, `limit` and `wait`, every event type and its `data`, the `actor` object with `user_id`, `key_id` and `channel` (`cli`, `dashboard`, `mcp`, `carried` or null), and responses `200`, `401`, `403`, `404`, `406`, `410` and `422`.

#### Scenario: OpenAPI lists the feed
- **WHEN** a client reads `/api/v1/openapi`
- **THEN** it describes the events route with the `410` response and its `latest_cursor`
