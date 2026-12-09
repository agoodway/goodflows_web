## ADDED Requirements

### Requirement: A change request links only an approved change
Refs: D6, D16, D22, D25, D32, D38, A3
Creating a change request with a `change_id` SHALL, after the body checks, be `404` with `errors.error` `change_not_found` when the project has no stored change with that id, `409` with `errors.error` `change_done` when that change is `done`, and `409` with `errors.error` `change_not_approved` naming its state when it is `backlog`, `ready_for_human` or `abandoned`, creating nothing and using no number. Reopening a closed change request whose linked change is `backlog`, `ready_for_human` or `abandoned` SHALL be `409` `change_not_approved`, changing nothing; reopening one whose linked change is `done` SHALL succeed and leave the change `done`. Reopening a closed change request whose `change_id` names no stored change SHALL succeed and move no change. A change request without `change_id` SHALL be created and reopened as before. The MCP `reopen_change_request` tool SHALL refuse the same reopens with `change_not_approved`, changing nothing.

## MODIFIED Requirements

### Requirement: Change request fields are validated
Refs: D6
The create body MUST accept only `title` (required, 1 to 256 UTF-8 bytes, no control characters), `source_branch` (required) and `target_branch` (optional, defaults to the project's `default_branch`), both 1 to 256 UTF-8 bytes with no control characters, `change_id` (optional, 1 to 64 bytes matching `[a-z0-9][a-z0-9-]*`), and `links` (optional, the workflow-run `links` shape). Any other key or a rule violation MUST return `422` on that key.

#### Scenario: Default target branch
- **WHEN** a client creates `{"title": "Add login", "source_branch": "feat/login"}` in a project whose `default_branch` is `trunk`
- **THEN** the API responds `201` with `target_branch` `trunk`

#### Scenario: Linked change and links
- **WHEN** the project has stored change `add-login` in `ready_for_agent` and a client creates a change request with `change_id` `add-login` and `links` `{"tickets": ["GOO-291"]}`
- **THEN** the API responds `201` and stores both as given

#### Scenario: Several changes
- **WHEN** a client creates a change request with `change_id` `["add-login", "add-logout"]`
- **THEN** the API responds `422` with an error on `change_id` and stores nothing

#### Scenario: Unknown key
- **WHEN** a client creates a change request with a `state` key
- **THEN** the API responds `422` with `has an unknown field` on `body` and stores nothing

#### Scenario: Invalid title
- **WHEN** a client creates a change request whose `title` is empty, contains a newline, or is 257 bytes long
- **THEN** the API responds `422` with an error on `title` and stores nothing

#### Scenario: Empty links
- **WHEN** a client creates a change request with `links` `{}`
- **THEN** the API responds `422` with an error on `links` and stores nothing

### Requirement: Change request states and transitions
Refs: D7, D22
A change request SHALL be in exactly one of `draft`, `open`, `merged` or `closed`. `POST .../change-requests/:number/ready` MUST move `draft` to `open`, `.../draft` MUST move `open` to `draft`, `.../close` MUST move `draft` or `open` to `closed`, and `.../reopen` MUST move `closed` back to the state it had when closed. A request for the current state MUST respond `200` and record nothing. Any other transition MUST respond `409`. A `reopen` SHALL instead be `409` where *A change request links only an approved change* requires it.

#### Scenario: Ready a draft
- **WHEN** a client with an `sk_` key posts `ready` for a `draft` change request
- **THEN** the API responds `200` with `state` `open`

#### Scenario: Back to draft
- **WHEN** a client posts `draft` for an `open` change request
- **THEN** the API responds `200` with `state` `draft`

#### Scenario: Reopen restores the previous state
- **WHEN** an `open` change request is closed and a client posts `reopen`
- **THEN** the API responds `200` with `state` `open`

#### Scenario: Ready while open
- **WHEN** a client posts `ready` for an `open` change request
- **THEN** the API responds `200` with `state` `open` and no state change is recorded

#### Scenario: Ready a closed change request
- **WHEN** a client posts `ready` for a `closed` change request
- **THEN** the API responds `409` and the state stays `closed`

#### Scenario: Merged is terminal
- **WHEN** a client posts `close`, `reopen`, `ready` or `draft` for a `merged` change request
- **THEN** the API responds `409` and the state stays `merged`
