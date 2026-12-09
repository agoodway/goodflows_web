## MODIFIED Requirements

### Requirement: Stored change pushes and deletes are recorded in the project feed
Refs: D10, D11
The feed SHALL record `change_created` once for each created change, with `data` `change_id` and `title`; `change_pushed` once for each push that stores a new version of a stored change, with `data` `change_id`, `version` and `archived`; `change_state_changed` once for each recorded move other than creation, with `data` `change_id`, `from`, `to`, `cause`, `version` (null when the move named none), `change_request_number` and `verdict_state` (both null unless `cause` is `change_request`); and `change_deleted` once for each successful delete of a stored change, with `data` `change_id`. Each is written in the transaction that creates, stores, moves or deletes, with `number` null, and its `actor` is the acting key and its membership, or null for a move whose `cause` is `change_request`. A push identical to the latest version, a move to the state the change is already in, and a refused create, push, move or delete MUST record no event.

#### Scenario: Push stores a version
- **WHEN** a client pushes change `add-login` and version 1 is stored
- **THEN** the feed gains one `change_pushed` event with `number` null and `data` `{"change_id": "add-login", "version": 1, "archived": false}`

#### Scenario: Identical push
- **WHEN** a client pushes the files of `add-login`'s latest version again
- **THEN** no event is recorded

#### Scenario: Delete a stored change
- **WHEN** a client deletes stored change `add-logout`
- **THEN** the feed gains one `change_deleted` event with `number` null and `data` `{"change_id": "add-logout"}`
