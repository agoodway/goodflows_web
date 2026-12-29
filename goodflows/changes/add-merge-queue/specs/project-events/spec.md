## MODIFIED Requirements

### Requirement: Events have a fixed shape
Refs: D3, G2
Each event SHALL have `id` (its cursor), `type`, `number` (the change request number, or null when the event concerns none), `data`, `actor` and `inserted_at`. `actor` SHALL be null for server-made events, and otherwise `user_id`, `key_id` and `channel`: `key_id` and `channel` `cli` for an event caused by an API key; `key_id` null and `channel` `dashboard` for an event caused by a signed-in member in the dashboard; `key_id` null and `channel` `mcp` for an event caused by a member through an MCP client; `channel` `carried` for the `answer_recorded` event of an answer carried to a new head, with the `user_id` and `key_id` of the request that reported that head; and `channel` `change` for the `scenario_set_approved` event of a change approval, with the `user_id` and `key_id` of the membership and key that made the change's approving move. `channel` SHALL be the channel of the action that recorded the event, stored with the event when it is recorded, and null for an event recorded without one, including every event recorded before this field existed. An event with a stored `channel` SHALL keep a non-null `actor` after its member or key is deleted, with `user_id` or `key_id` null for what was deleted; an event without one whose member and key are both deleted keeps `actor` null. Webhook deliveries SHALL carry `channel` as part of the event, which they carry exactly as an `sk_` key reads it. `type` MUST be one of the types listed in this requirement's scenarios.

#### Scenario: Event fields
- **WHEN** a client reads a `verdict_changed` event for change request 42
- **THEN** the event has `id`, `type` `verdict_changed`, `number` `42`, `data`, `actor` and `inserted_at`

#### Scenario: Event types
- **WHEN** a client reads the feed
- **THEN** each event's `type` is one of `cr_state_changed`, `cr_retargeted`, `cr_parent_changed`, `cr_dependencies_changed`, `verdict_changed`, `scenario_set_uploaded`, `scenario_set_approved`, `scenario_set_rejected`, `answer_recorded`, `answer_withdrawn`, `task_created`, `task_completed`, `policy_version_created`, `lease_acquired`, `lease_renewed`, `lease_expired`, `lease_released`, `merge_queue_ready`, `merge_queue_removed`, `merge_resolution_reported`, `defect_recorded`, `workflow_run_stored`, `verify_run_stored`, `change_created`, `change_pushed`, `change_state_changed`, `change_updated`, `change_deleted`, `release_published`, `deployment_status_changed`, `tag_created`, `tag_updated`, `tag_deleted` and `specs_uploaded`

#### Scenario: Event without a change request
- **WHEN** a client reads a `policy_version_created` event, a `change_created`, `change_pushed`, `change_state_changed`, `change_updated`, `change_deleted`, `release_published`, `deployment_status_changed`, `tag_created`, `tag_updated`, `tag_deleted` or `specs_uploaded` event, or the `defect_recorded` event of an unattributed defect
- **THEN** its `number` is null

#### Scenario: Lease event fields
- **WHEN** a client reads a `lease_acquired` event for change request 42
- **THEN** the change request number is the top-level `number` `42`, the acquiring key is the top-level `actor`, and `data` holds neither

#### Scenario: Dashboard answer event
- **WHEN** member M answers an item of change request 42 in the dashboard and an `sk_` client then reads the feed
- **THEN** the `answer_recorded` event has `number` `42` and `actor` with M's `user_id`, `key_id` null and `channel` `dashboard`

### Requirement: Each event type carries its change
Refs: D3, D4, D6, G2
The `data` of each event type SHALL hold the fields in this requirement's scenarios and no others. A `verdict_changed` event SHALL be written whenever a recompute changes anything the stored verdict shows: its state, head, policy version, reasons, scenarios, coverage, counted runs or review counts. A recompute that changes none of these MUST write no `verdict_changed` event.

#### Scenario: Queue turn ready
- **WHEN** a CR becomes ready to acquire
- **THEN** exactly one `merge_queue_ready` event commits with that transition for that CR with `data` containing its `entry_id`, queued `head`, `target_branch` and `claim_by`, available to matching webhook subscriptions

#### Scenario: Queue entry removed
- **WHEN** a CR leaves without acquiring because it left explicitly, closed, merged, changed head, changed target, lost eligibility or missed its turn
- **THEN** exactly one `merge_queue_removed` event commits with removal for that CR with `data` containing its `entry_id`, queued `head`, `target_branch` and `reason` of `left`, `closed`, `merged`, `head_changed`, `retargeted`, `ineligible` or `claim_expired` respectively, available to matching webhook subscriptions

#### Scenario: State change
- **WHEN** change request 42 moves from `draft` to `open`
- **THEN** a `cr_state_changed` event has `data` `{"from": "draft", "to": "open"}`

#### Scenario: Verdict change
- **WHEN** change request 42's verdict at head `a1b2c3d…` and policy version 7 changes from `needs_review` to `mergeable`
- **THEN** a `verdict_changed` event has `data` with `from` `needs_review`, `to` `mergeable`, `head` `a1b2c3d…` and `policy_version` `7`

#### Scenario: Recomputed verdict with the same state
- **WHEN** a verify run on change request 42's head clears its `should_not_run` reason, and the verdict stays `needs_review` because of a `one_way_door` reason
- **THEN** a `verdict_changed` event has `data` with `from` `needs_review` and `to` `needs_review`

#### Scenario: Recomputed verdict with nothing changed
- **WHEN** a verdict is recomputed and its state, head, policy version, reasons, scenarios, coverage, counted runs and review counts are unchanged
- **THEN** no `verdict_changed` event is written

#### Scenario: Retarget
- **WHEN** change request 42's target branch changes from `main` to `release/2`
- **THEN** a `cr_retargeted` event has `data` `{"from": "main", "to": "release/2"}`

#### Scenario: Parent set, changed or cleared
- **WHEN** change request 42's parent changes from none to 41, then from 41 to 40, then to none
- **THEN** three `cr_parent_changed` events have `data` `{"from": null, "to": 41}`, `{"from": 41, "to": 40}` and `{"from": 40, "to": null}`

#### Scenario: Task completed
- **WHEN** task `T1`, created for item `one_way_door:<digest>` of change request 42, is completed
- **THEN** a `task_completed` event has `data` `{"task_id": "T1", "item_id": "one_way_door:<digest>"}`

#### Scenario: Scenario set uploaded
- **WHEN** a new version of change request 42's intent set is stored
- **THEN** a `scenario_set_uploaded` event has `data` with `source` `intent`, `digest` and `version`

#### Scenario: Scenario set approved
- **WHEN** digest `5e1c…` of change request 42's intent set is approved
- **THEN** a `scenario_set_approved` event has `data` with `source` `intent` and `digest` `5e1c…`

#### Scenario: Scenario set approved with the change
- **WHEN** digest `5e1c…` of change request 42's intent set is approved through version 3 of change `add-x`
- **THEN** a `scenario_set_approved` event has `data` with `source` `intent`, `digest` `5e1c…`, `via` `change`, `change_id` `add-x` and `change_version` `3`

#### Scenario: Scenario set rejected
- **WHEN** digest `5e1c…` of change request 42's intent set is rejected with note `S2 tests the wrong path`, through the rejection call or a `reject` answer
- **THEN** a `scenario_set_rejected` event has `data` with `source` `intent`, `digest` `5e1c…` and `note` `S2 tests the wrong path`

#### Scenario: Diff set accepted
- **WHEN** digest `d2` of change request 43's diff set is accepted through `diff_set_weakened` answers
- **THEN** a `scenario_set_approved` event has `data` with `source` `diff` and digest `d2`

#### Scenario: Diff set weakening rejected
- **WHEN** a `reject` answer with note `S3 must stay a Must` is given on a `diff_set_weakened` item of digest `d2`
- **THEN** a `scenario_set_rejected` event has `data` with `source` `diff`, `digest` `d2` and that `note`

#### Scenario: Merge report
- **WHEN** change request 42 is reported merged from `open`
- **THEN** a `cr_state_changed` event has `data` `{"from": "open", "to": "merged"}`

#### Scenario: Answer recorded
- **WHEN** an answer is stored on an item of change request 42
- **THEN** an `answer_recorded` event has `data` with `item_id`, `kind`, `head`, `answer`, `option`, `note`, `carried_from_head` (null) and `reapplied_from_head` (null)

#### Scenario: Carried answer recorded
- **WHEN** an approval at head `H1` carries to head `H2` under the change-request-review requirement "Answers carry to a head with an identical diff"
- **THEN** an `answer_recorded` event has `head` `H2`, `answer` `approve` and `carried_from_head` `H1`, and its `actor` is the key that reported `H2`'s git facts; carrying several answers records one event per answer, each with `reapplied_from_head` null

#### Scenario: Re-applied answer recorded
- **WHEN** an approval from head `H1` is re-applied at head `H2`
- **THEN** one `answer_recorded` event per re-applied answer has `head` `H2`, `answer` `approve`, `reapplied_from_head` `H1` and `carried_from_head` null

#### Scenario: Task created
- **WHEN** a `request_change` answer creates a task
- **THEN** a `task_created` event has `data` with `task_id`, `item_id`, `head` and `note`

#### Scenario: Policy version created
- **WHEN** an admin writes policy version 8 with note `tighten migrations`
- **THEN** a `policy_version_created` event has `number` null and `data` `{"version": 8, "note": "tighten migrations"}`

#### Scenario: Lease acquired, renewed or expired
- **WHEN** lease `L1` of change request 42 on `main` is acquired, renewed or expired
- **THEN** the `lease_acquired`, `lease_renewed` or `lease_expired` event has `data` `{"lease_id": "L1", "target_branch": "main", "expires_at": <the lease's expires_at after the change>}`

#### Scenario: Lease released
- **WHEN** lease `L1` of change request 42 on `main` is released by the release route, a merge report, a close or a heartbeat while its verdict needs review
- **THEN** a `lease_released` event has `data` with `lease_id`, `target_branch`, `expires_at` and `release_reason` `released`, `merged`, `closed` or `needs_review`

#### Scenario: Defect recorded
- **WHEN** a defect is stored
- **THEN** a `defect_recorded` event has `data` with `defect_id`, `commit` (or null), `attribution`, `severity` (or null) and `ticket` (or null)

#### Scenario: Resolution reported
- **WHEN** CR 42 reports a resolution with commit `M` and 3 paths under lease `L1` on `main` at base `B`
- **THEN** a `merge_resolution_reported` event has `data` `{"lease_id": "L1", "target_branch": "main", "base": "B", "commit": "M", "path_count": 3}`

#### Scenario: Release published
- **WHEN** release `1.4.0` with commit `c0ffee…` and two files is published
- **THEN** a `release_published` event has `data` `{"version": "1.4.0", "commit": "c0ffee…", "file_count": 2}`

#### Scenario: Deployment status changed
- **WHEN** deployment `D` of release `1.4.0` to `production` finishes as `succeeded`
- **THEN** a `deployment_status_changed` event has `data` with `deployment_id` `D`, `version` `1.4.0`, `environment` `production`, `from` `in_progress` and `to` `succeeded`
