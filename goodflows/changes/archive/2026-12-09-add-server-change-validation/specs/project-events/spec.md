## MODIFIED Requirements

### Requirement: Events have a fixed shape
Refs: D18, D40, D43
Each event SHALL have `id` (its cursor), `type`, `number` (the change request number, or null when the event concerns none), `data`, `actor` and `inserted_at`. `actor` SHALL be null for server-made events, and otherwise `user_id`, `key_id` and `channel`: `key_id` and `channel` `cli` for an event caused by an API key; `key_id` null and `channel` `dashboard` for an event caused by a signed-in member in the dashboard; `key_id` null and `channel` `mcp` for an event caused by a member through an MCP client; `channel` `carried` for the `answer_recorded` event of an answer carried to a new head, with the `user_id` and `key_id` of the request that reported that head; and `channel` `change` for the `scenario_set_approved` event of a change approval, with the `user_id` and `key_id` of the membership and key that made the change's approving move. `channel` SHALL be the channel of the action that recorded the event, stored with the event when it is recorded, and null for an event recorded without one, including every event recorded before this field existed. An event with a stored `channel` SHALL keep a non-null `actor` after its member or key is deleted, with `user_id` or `key_id` null for what was deleted; an event without one whose member and key are both deleted keeps `actor` null. Webhook deliveries SHALL carry `channel` as part of the event, which they carry exactly as an `sk_` key reads it. `type` MUST be one of the types listed in this requirement's scenarios.

#### Scenario: Event fields
- **WHEN** a client reads a `verdict_changed` event for change request 42
- **THEN** the event has `id`, `type` `verdict_changed`, `number` `42`, `data`, `actor` and `inserted_at`

#### Scenario: Event types
- **WHEN** a client reads the feed
- **THEN** each event's `type` is one of `cr_state_changed`, `cr_retargeted`, `cr_parent_changed`, `cr_dependencies_changed`, `verdict_changed`, `scenario_set_uploaded`, `scenario_set_approved`, `scenario_set_rejected`, `answer_recorded`, `answer_withdrawn`, `task_created`, `task_completed`, `policy_version_created`, `lease_acquired`, `lease_renewed`, `lease_expired`, `lease_released`, `merge_resolution_reported`, `defect_recorded`, `workflow_run_stored`, `verify_run_stored`, `change_created`, `change_pushed`, `change_state_changed`, `change_updated`, `change_deleted`, `release_published`, `deployment_status_changed`, `tag_created`, `tag_updated`, `tag_deleted` and `specs_uploaded`

#### Scenario: Event without a change request
- **WHEN** a client reads a `policy_version_created` event, a `change_created`, `change_pushed`, `change_state_changed`, `change_updated`, `change_deleted`, `release_published`, `deployment_status_changed`, `tag_created`, `tag_updated`, `tag_deleted` or `specs_uploaded` event, or the `defect_recorded` event of an unattributed defect
- **THEN** its `number` is null

#### Scenario: Lease event fields
- **WHEN** a client reads a `lease_acquired` event for change request 42
- **THEN** the change request number is the top-level `number` `42`, the acquiring key is the top-level `actor`, and `data` holds neither

#### Scenario: Dashboard answer event
- **WHEN** member M answers an item of change request 42 in the dashboard and an `sk_` client then reads the feed
- **THEN** the `answer_recorded` event has `number` `42` and `actor` with M's `user_id`, `key_id` null and `channel` `dashboard`

### Requirement: Stored change pushes and deletes are recorded in the project feed
Refs: D18, D42, D43
The feed SHALL record `change_created` once for each created change, with `data` `change_id` and `title`; `change_pushed` once for each push that stores a new version of a stored change, with `data` `change_id`, `version`, `archived` and `valid`; `change_state_changed` once for each recorded move other than creation, with `data` `change_id`, `from`, `to`, `cause`, `version` (null when the move named none), `change_request_number` and `verdict_state` (both null unless `cause` is `change_request`); and `change_deleted` once for each successful delete of a stored change, with `data` `change_id`. It SHALL record `change_updated` once for each field edit that changes a field, with `data` `change_id` and only the fields that changed, each with its new value: `title`, `assignee` as `user_id` or null, `priority`, `tags` as the list of names, and `rank` as the neighbour sent; and once for each change unassigned because its assignee left the account, with `actor` null. It SHALL record `tag_created` with `data` `name` and `color`, `tag_updated` with `data` `from_name`, `name` and `color`, and `tag_deleted` with `data` `name`, and a tag delete SHALL record no `change_updated` for the changes it touched. It SHALL record `specs_uploaded` once for each upload that changes the project's current specs snapshot, with `data` `commit` and `files`, the number of spec files. Each is written in the transaction that creates, stores, moves, edits, deletes or uploads, with `number` null, and its `actor` is the acting key and its membership, or null for a move whose `cause` is `change_request`. A push identical to the latest version, a move to the state the change is already in, a field edit that changes nothing, and a refused create, push, move, edit, delete or upload MUST record no event.

#### Scenario: Push stores a version
- **WHEN** a client pushes change `add-login` and version 1 is stored
- **THEN** the feed gains one `change_pushed` event with `number` null and `data` `{"change_id": "add-login", "version": 1, "archived": false, "valid": true}`

#### Scenario: Identical push
- **WHEN** a client pushes the files of `add-login`'s latest version again
- **THEN** no event is recorded

#### Scenario: Delete a stored change
- **WHEN** a client deletes stored change `add-logout`
- **THEN** the feed gains one `change_deleted` event with `number` null and `data` `{"change_id": "add-logout"}`

### Requirement: Stored change events are in the OpenAPI document
Refs: D18, D43
The OpenAPI document SHALL list `change_created`, `change_pushed`, `change_state_changed`, `change_updated`, `change_deleted`, `tag_created`, `tag_updated`, `tag_deleted` and `specs_uploaded` among the feed's event types, with the payload fields of each.

#### Scenario: OpenAPI lists stored change events
- **WHEN** a client reads the OpenAPI document
- **THEN** the project event types include `change_created`, `change_pushed`, `change_state_changed`, `change_updated`, `change_deleted`, `tag_created`, `tag_updated`, `tag_deleted` and `specs_uploaded`, with the payload fields of each
