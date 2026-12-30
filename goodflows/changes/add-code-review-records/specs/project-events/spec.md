## ADDED Requirements

### Requirement: Posted code reviews are recorded in the project feed
Refs: D14, A3
The feed SHALL record `code_review_posted` once for each stored code review, in the transaction that stores it, with the change request's `number`, the posting key and its membership as `actor`, and `data` with exactly `review_id`, `commit`, `dirty`, `outcome` and `finding_counts`. The OpenAPI document SHALL list the type with its payload fields.

## MODIFIED Requirements

### Requirement: Events have a fixed shape
Refs: D14
Each event SHALL have `id` (its cursor), `type`, `number` (the change request number, or null when the event concerns none), `data`, `actor` and `inserted_at`. `actor` SHALL be null for server-made events, and otherwise `user_id`, `key_id` and `channel`: `key_id` and `channel` `cli` for an event caused by an API key; `key_id` null and `channel` `dashboard` for an event caused by a signed-in member in the dashboard; `key_id` null and `channel` `mcp` for an event caused by a member through an MCP client; `channel` `carried` for the `answer_recorded` event of an answer carried to a new head, with the `user_id` and `key_id` of the request that reported that head; and `channel` `change` for the `scenario_set_approved` event of a change approval, with the `user_id` and `key_id` of the membership and key that made the change's approving move. `channel` SHALL be the channel of the action that recorded the event, stored with the event when it is recorded, and null for an event recorded without one, including every event recorded before this field existed. An event with a stored `channel` SHALL keep a non-null `actor` after its member or key is deleted, with `user_id` or `key_id` null for what was deleted; an event without one whose member and key are both deleted keeps `actor` null. Webhook deliveries SHALL carry `channel` as part of the event, which they carry exactly as an `sk_` key reads it. `type` MUST be one of the types listed in this requirement's scenarios.

#### Scenario: Event fields
- **WHEN** a client reads a `verdict_changed` event for change request 42
- **THEN** the event has `id`, `type` `verdict_changed`, `number` `42`, `data`, `actor` and `inserted_at`

#### Scenario: Event types
- **WHEN** a client reads the feed
- **THEN** each event's `type` is one of `cr_state_changed`, `cr_retargeted`, `cr_parent_changed`, `cr_dependencies_changed`, `verdict_changed`, `scenario_set_uploaded`, `scenario_set_approved`, `scenario_set_rejected`, `answer_recorded`, `answer_withdrawn`, `task_created`, `task_completed`, `policy_version_created`, `lease_acquired`, `lease_renewed`, `lease_expired`, `lease_released`, `merge_queue_ready`, `merge_queue_removed`, `merge_resolution_reported`, `question_asked`, `question_answered`, `merge_approved`, `defect_recorded`, `workflow_run_stored`, `verify_run_stored`, `code_review_posted`, `change_created`, `change_pushed`, `change_state_changed`, `change_updated`, `change_deleted`, `release_published`, `deployment_status_changed`, `tag_created`, `tag_updated`, `tag_deleted` and `specs_uploaded`

#### Scenario: Event without a change request
- **WHEN** a client reads a `policy_version_created` event, a `change_created`, `change_pushed`, `change_state_changed`, `change_updated`, `change_deleted`, `release_published`, `deployment_status_changed`, `tag_created`, `tag_updated`, `tag_deleted` or `specs_uploaded` event, or the `defect_recorded` event of an unattributed defect
- **THEN** its `number` is null

#### Scenario: Lease event fields
- **WHEN** a client reads a `lease_acquired` event for change request 42
- **THEN** the change request number is the top-level `number` `42`, the acquiring key is the top-level `actor`, and `data` holds neither

#### Scenario: Dashboard answer event
- **WHEN** member M answers an item of change request 42 in the dashboard and an `sk_` client then reads the feed
- **THEN** the `answer_recorded` event has `number` `42` and `actor` with M's `user_id`, `key_id` null and `channel` `dashboard`
