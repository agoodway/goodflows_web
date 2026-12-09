## MODIFIED Requirements

### Requirement: Stored change pushes and deletes are recorded in the project feed
Refs: D3, D35
The feed SHALL record `change_created` once for each created change, with `data` `change_id` and `title`; `change_pushed` once for each push that stores a new version of a stored change, with `data` `change_id`, `version`, `archived` and `valid`; `change_state_changed` once for each recorded move other than creation, with `data` `change_id`, `from`, `to`, `cause`, `version` (null when the move named none), `change_request_number` and `verdict_state` (both null unless `cause` is `change_request`); and `change_deleted` once for each successful delete of a stored change, with `data` `change_id`. It SHALL record `change_updated` once for each field edit that changes a field, with `data` `change_id` and only the fields that changed, each with its new value: `title`, `assignee` as `user_id` or null, `priority`, `tags` as the list of names, and `rank` as the neighbour sent; and once for each change unassigned because its assignee left the account, with `actor` null. It SHALL record `tag_created` with `data` `name` and `color`, `tag_updated` with `data` `from_name`, `name` and `color`, and `tag_deleted` with `data` `name`, and a tag delete SHALL record no `change_updated` for the changes it touched. It SHALL record `specs_uploaded` once for each upload that changes the project's current specs snapshot, with `data` `commit` and `files`, the number of spec files. Each is written in the transaction that creates, stores, moves, edits, deletes or uploads, with `number` null, and its `actor` is the acting key and its membership; for an action of a signed-in member in the dashboard, that member's `user_id` with `key_id` null and `channel` `dashboard`; and null for a move whose `cause` is `change_request` and for an unassignment because the assignee left. A push identical to the latest version, a move to the state the change is already in, a field edit that changes nothing, and a refused create, push, move, edit, delete or upload MUST record no event.

#### Scenario: Push stores a version
- **WHEN** a client pushes change `add-login` and version 1 is stored
- **THEN** the feed gains one `change_pushed` event with `number` null and `data` `{"change_id": "add-login", "version": 1, "archived": false, "valid": true}`

#### Scenario: Identical push
- **WHEN** a client pushes the files of `add-login`'s latest version again
- **THEN** no event is recorded

#### Scenario: Delete a stored change
- **WHEN** a client deletes stored change `add-logout`
- **THEN** the feed gains one `change_deleted` event with `number` null and `data` `{"change_id": "add-logout"}`
