# stored-changes Specification

## Requirements

### Requirement: A push stores a new version of a change
`POST /api/v1/projects/:project/changes/:change_id/versions` SHALL accept a JSON body with `files`, an object from path to file text, `source`, `{commit, branch, dirty}`, `base_version`, optional `archive`, a boolean, and optional `artifacts`, a list of declared artifacts. An id the project has not created SHALL be `404`, and a `change.md` whose front matter `id` differs from `:change_id` SHALL be `422`, storing nothing. A push SHALL store the files byte for byte as the change's next version (version 1 for a change with none), and answer `201` with the new version, the change's `state` and `approved_version` after the push, and `replaced_version`, the number of the version that was latest before the push, or null for a change with no version before it. A push with an artifact digest the project does not store SHALL instead answer as *Missing artifacts upload before the version exists* requires.

### Requirement: A push is checked only for what the server relies on
A push SHALL be refused with `422`, storing nothing, unless `change.md` is present with front matter whose `format` is `goodflows-change/2` and that has no `status` key, and whose `id` is 1 to 64 bytes matching `[a-z0-9][a-z0-9-]*`, and unless `qa-scenarios.md`, when present, passes the front matter check the scenario-set upload applies, with `source: intent` and `change` equal to that id. No other `goodflows change validate` rule SHALL refuse a push.

### Requirement: Size, door, capabilities and depends_on are read when well formed
The server SHALL store `size`, `door`, `capabilities` and `depends_on` from `change.md`'s front matter with each version when each has its `goodflows-change/2` shape, and null for each that is missing or malformed, without refusing the push.

### Requirement: A push carries only the files of a goodflows change
A push SHALL be refused with `422`, storing nothing, when any path is not `change.md`, `qa-scenarios.md`, `verification.md`, or `specs/<capability>/spec.md` where `<capability>` is one or more `/`-separated segments, each matching `[a-z0-9][a-z0-9-]*`, or any path longer than 512 bytes, or any file containing U+0000, naming the path at fault.

### Requirement: A push is limited in files and bytes
A push SHALL be refused with `422`, storing nothing, when it has more than 100 files or more than 2,097,152 UTF-8 bytes of file text in total, and with `413` when its request body exceeds 16 MiB. A body that is not valid JSON SHALL be `400`, and one that is not `application/json` SHALL be `415`, as on the other strict JSON routes. Every stored version SHALL be kept until its change is deleted.

### Requirement: An identical push stores no version
When a push's paths, every file's bytes, every artifact's path and SHA-256, and its `archive` flag equal the change's latest version, the server SHALL store no version, record no event and no move, and answer `200` with `duplicate: true`, the latest version unchanged and the change's `state` and `approved_version`, including the `source` of the push that created it, with `replaced_version` equal to that latest version's number.

### Requirement: The push source is stored as given
The server SHALL store `source` with the version it creates, accepting `commit` as a 7 to 64 character lowercase hex SHA or null, `branch` as 1 to 256 bytes without control characters or null, and `dirty` as a boolean, and SHALL NOT check them against anything else. A push without a well-formed `source`, or with any key other than `files`, `source`, `base_version`, `archive` and `artifacts` at the top level or `commit`, `branch` and `dirty` in `source`, SHALL be `422`.

### Requirement: An archived change takes no further pushes
Once a change has a version stored by an archive push, every later push SHALL be refused with `409`, storing nothing, with the body `errors: {error: "change_archived", detail}`, unless it is identical to that version; a push that also fails a `422` check SHALL be `422`.

### Requirement: Changes are listed page by page
`GET /api/v1/projects/:project/changes` SHALL list the project's stored changes newest first by latest push time, or creation time for a change with no version, with ties broken by id, taking `limit` (1 to 200, default 50), `cursor`, and `state`, one or more comma-separated states of `backlog`, `ready_for_human`, `ready_for_agent`, `in_progress`, `in_review`, `done` and `abandoned`, and SHALL return `next_cursor`, null on the last page. Each row SHALL carry `state`, `title`, `approved_version` (null when none stands), the latest version's listing fields (null for a change with no version), and `change_requests`: every change request of the project whose `change_id` equals the row's id, as number and state ordered by number, and `[]` when there is none, for `sk_` and `pk_` keys alike. Rows SHALL NOT carry `status`. A malformed parameter, an unknown state, and a `status` parameter SHALL be `422`.

### Requirement: Reading a change returns its latest version and linked change requests
`GET /api/v1/projects/:project/changes/:change_id` SHALL return the change's `state`, `title` and `approved_version`, and its latest version: the id, its version number, `archived`, `approved`, size, door, capabilities, depends_on, `pushed_at`, `source`, the pusher, each file's path and text, and every change request of the project whose `change_id` equals the id, as number and state. A change with no version SHALL return its id, `state`, `title`, `approved_version` null, its change requests, `links` null, no artifacts, no files, and every other version field null. No read SHALL carry `status`. An unknown id SHALL be `404`.

### Requirement: A change's versions can be listed and read one by one
`GET /api/v1/projects/:project/changes/:change_id/versions` SHALL list the versions newest first, page by page with `limit` (1 to 200, default 50), `cursor` and `next_cursor`, each with its number, `archived` (true only for a version stored by an archive push), `approved` (true only for the change's `approved_version`), `pushed_at`, `source`, the pusher and `latest` (true only for the latest version). `GET /api/v1/projects/:project/changes/:change_id/versions/:n` SHALL return version `n` with its files, `archived`, `approved`, the pusher, and the change's `state`. An unknown id or version SHALL be `404`; on the versions list an unknown id SHALL be `404` for every key. A malformed `limit` or `cursor` on the versions list SHALL be `422`.

### Requirement: Key access to stored changes
Any `sk_` key of the account SHALL create, push, move, read and delete the project's stored changes and see each version's pusher, and SHALL make the approving move only as *Only a member the approver policy allows approves a change* allows. A `pk_` key SHALL list changes and list versions, with the pusher null. In the versions list a `pk_` key SHALL see only each version's number, `archived`, `approved`, `pushed_at`, `source` and `latest`, with the pusher null. A `pk_` request for the change, for one version, or for the change's moves SHALL be `403`, whether or not the id exists, and a `pk_` create, push or move SHALL be `403`. `ck_` keys and other accounts' keys SHALL be refused as on the other project routes.

### Requirement: A delete removes the change unless a change request links it
`DELETE /api/v1/projects/:project/changes/:change_id` SHALL remove the change, every version and every recorded move, in any state, and answer `204`; an unknown id SHALL be `404`. While any change request of the project, in any state, has that `change_id`, it SHALL be refused with `409`, removing nothing, and the body SHALL list those change requests as number and state. A delete SHALL be serialized with creates, pushes, moves and change request opens of the same id: a change request committed before the delete commits makes it `409`, and a create committed after it starts a new change in `backlog`.

### Requirement: Stored changes block project deletion
Deleting a project SHALL be refused while the project has any stored change, as it is while the project has change requests.

### Requirement: Opening a change request does not need a stored change
Opening a change request with a `change_id` SHALL succeed whether or not a stored change with that id exists.

### Requirement: Pushes and deletes are recorded as project events
A push that stores a version and a successful delete SHALL each record one event in the project event feed, with no change request number, naming the change id and, for a push, the version number. A refused request SHALL record none.

### Requirement: Concurrent pushes never lose a version
Creates, pushes, pending push commits, moves, deletes and change request opens of one change id SHALL take effect one at a time. Of concurrent pushes sent with the same `base_version`, at most one that is not a duplicate SHALL be stored, and each other SHALL be `409` `version_conflict`. No version SHALL be lost or overwrite another, and no interleaving SHALL leave `approved_version` on a version other than the one its approving move named or leave a change in `ready_for_agent` with a version newer than `approved_version`.

### Requirement: The stored-change routes are in the OpenAPI document
Every stored-change route SHALL be described in the OpenAPI document with its parameters, request body, and every response status it returns.

### Requirement: Links are read when well formed
The server SHALL store `links` from `change.md`'s front matter with each version when it passes the rules a workflow run's `links` must pass, and null when it is missing or breaks any of them in a front matter that parses (a front matter that does not parse is refused as today), without refusing the push and with the same push response as when it is well formed.

#### Scenario: One bad ticket
- **WHEN** a pushed `change.md` has `links` with tickets `GOO-1` and `GOO,2` and a valid thread URL
- **THEN** the push answers `201` and the version's `links` is null

### Requirement: Change and version reads return links
`GET /api/v1/projects/:project/changes/:change_id` and `GET /api/v1/projects/:project/changes/:change_id/versions/:n` SHALL return the version's `links`, as stored, with `tickets` and `threads` as given, or null. The change list, the versions list and every push response, including a duplicate push and a committed pending push, SHALL NOT include `links`.

### Requirement: Versions stored before links were read have none
Every version stored before the server read `links` SHALL return `links` null, whatever its `change.md` holds.

### Requirement: A change is created in Backlog before it has content
`POST /api/v1/projects/:project/changes` SHALL take a JSON body with exactly `id` and `title`, require an `sk_` key of the account, and create a change in state `backlog` with no version and `approved_version` null, answering `201` with the change. `id` SHALL follow the change id rule (1 to 64 bytes matching `[a-z0-9][a-z0-9-]*`) and `title` SHALL be 1 to 200 characters after trimming, with no control characters, stored trimmed; any other body is `422` on the field at fault. Creating an id the project already has, in any state, SHALL be `409` with `errors.error` `change_exists` and that change's `state` and `title`, creating nothing.

### Requirement: A push names the version it was written against
Every push SHALL carry `base_version`, a non-negative integer: the latest version number its writer started from, or `0` for a change with no version. A push whose `base_version` is not the change's latest version number (`0` when it has none) SHALL be `409` with `errors.error` `version_conflict`, the latest version's number, its files and its artifacts, storing nothing. A push without `base_version` SHALL be `422`. A push to a change with no version and a `base_version` other than `0` SHALL be `409` `version_conflict` with latest version `0` and no files or artifacts. A push SHALL be decided in this order: `413`, `415` and `400` on the request; `404` for an id never created; `422` on the body, including a missing `verification.md` on an archive push; identical to the latest version, counting its `archive` flag (`200` duplicate); the change has an archived version (`409` `change_archived`); the lock or `archive_not_allowed`; a stale `base_version` (`409` `version_conflict`); and last, for an archive push, a `qa-scenarios.md` that differs from the approved version's (`422`).

### Requirement: A person moves a change among the states before In progress
`POST /api/v1/projects/:project/changes/:change_id/state` SHALL take a JSON body of exactly `to`, an optional `version`, a positive integer, and an optional `note`; any other key, or a null `version` or `note`, is `422`. The route SHALL require an `sk_` key of the account and allow only these moves: `backlog` to `ready_for_human` (only when the change has a version) and back; `ready_for_agent` to `backlog` or `ready_for_human`; `backlog`, `ready_for_human` or `ready_for_agent` to `abandoned`; `abandoned` to `backlog`; and the approving move of *Moving a change into Ready for agent approves its latest version*. Any other move, including any into or out of `in_progress`, `in_review` or `done`, SHALL be `409` with `errors.error` `transition_not_allowed` naming the from and to states, recording nothing. A move from `ready_for_agent` to `backlog`, `ready_for_human` or `abandoned` SHALL clear `approved_version`; `approved_version` SHALL otherwise stay set, including through `in_progress`, `in_review` and `done`. `note`, when given, SHALL be 1 to 4,000 characters without U+0000 (`422` otherwise). A move to the state the change is already in, with the same `version` for `ready_for_agent`, SHALL answer `200` and record nothing. Each recorded move SHALL have cause `person`, and creating a change SHALL be recorded as a move from null to `backlog` with cause `person`. `version` is optional on moves to `backlog`, `ready_for_human` and `abandoned`, and when given SHALL be the latest version number (`409` `version_conflict` otherwise). A move SHALL be decided in this order: `404` for an unknown id; `422` on the body; `transition_not_allowed`; the `200` that records nothing; the approver policy (`403`); `version_conflict`; and a missing `qa-scenarios.md` (`422`). A move SHALL answer `200` with the change's `state`, `title` and `approved_version`.

### Requirement: Moving a change into Ready for agent approves its latest version
A move to `ready_for_agent` SHALL be allowed only from `backlog` or `ready_for_human`, and SHALL name `version`, which MUST be the change's latest version number; a missing `version` is `422`, and a `version` that is not the latest, including one a concurrent push replaced before the move commits, is `409` with `errors.error` `version_conflict` and the latest version number, recording nothing. A move naming a version that has no `qa-scenarios.md` SHALL be `422` naming that file. A move that succeeds SHALL set the change's `approved_version` to that version. No other action SHALL set `approved_version`.

### Requirement: Only a member the approver policy allows approves a change
The approving move SHALL apply the project's current `scenarios.approver` to the key's membership when the move is made: `any` allows any membership of the account, `admin` allows an owner or admin, and `other_member` allows any membership other than the one whose key pushed the version being approved. A refused key SHALL get `403` with `errors.error` `approver_forbidden`, recording nothing. A membership deleted since it pushed the version SHALL count as other than the mover. Every other move SHALL be allowed to any `sk_` key of the account.

### Requirement: A push in Ready for agent sends the change back to Ready for human
A push that stores a version of a change in `ready_for_agent` SHALL, in the same transaction, move the change to `ready_for_human`, clear `approved_version`, and record the move with cause `push` and the new version. A push that stores a version of a change in `backlog` or `ready_for_human` SHALL leave its state unchanged.

### Requirement: Changes in progress and later take no ordinary pushes
A push without `"archive": true` to a change in `in_progress`, `in_review`, `done` or `abandoned` SHALL be `409` with `errors.error` `change_locked` naming the state, storing nothing, except that a push to a change with an archived version SHALL answer as *An archived change takes no further pushes* requires.

### Requirement: An archive push stores the build's final version
A push with `"archive": true` SHALL be accepted only while the change is `in_progress` or `in_review` and only for a change that has no archived version; in any other state, a change with no archived version SHALL answer `409` with `errors.error` `archive_not_allowed` naming the state, and a change with an archived version SHALL answer as *An archived change takes no further pushes* requires. It MUST carry `verification.md` and a `qa-scenarios.md` byte-equal to the `qa-scenarios.md` of the change's `approved_version`, and SHALL otherwise be `422` on the file at fault; its other files may differ. It SHALL store the version marked archived and SHALL NOT change the state or record a move.

### Requirement: A change's moves can be read
`GET /api/v1/projects/:project/changes/:change_id/transitions` SHALL list the change's recorded moves newest first, paged with `limit` (1 to 200, default 50), `cursor` and `next_cursor`, each with `from`, `to`, `cause`, `version`, `note`, the membership, the key and the time. An unknown id SHALL be `404` and a malformed `limit` or `cursor` `422`.

### Requirement: Changes stored before states existed get a state
Every change stored before this change SHALL read back with state `backlog` when its latest version's status was `proposed`, `ready_for_human` when it was `approved`, and `done` when it was `archived`, with that archived version marked archived, `title` equal to its id, `approved_version` null, no recorded moves, and every version's files unchanged byte for byte. The migration SHALL keep the old `status` columns of stored changes and their versions, nullable and with their stored values, and no code of this change SHALL read or write them; a later migration drops them. Every pending push not yet committed when the migration runs SHALL be ended, so its commit answers `404`; a push already committed SHALL keep answering a repeated commit as it did.

### Requirement: The filtered change list stays fast
Listing 50 changes with a `state` filter from a project with 10,000 stored changes SHALL take under 100 ms as the API's median response time over 5 calls on the isolated server the verify skill launches, and the filtered list query SHALL use an index.
