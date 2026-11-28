## MODIFIED Requirements

### Requirement: A push stores a new version of a change
Refs: D5, D11, D12, G1
`POST /api/v1/projects/:project/changes` SHALL accept a JSON body with `files`, an object from path to file text, `source`, `{commit, branch, dirty}`, and optional `artifacts`, a list of declared artifacts. It SHALL take the change id only from `change.md`'s front matter `id`, store the files byte for byte as the change's next version (version 1 for a new change), and answer `201` with the new version and `replaced_version`, the number of the version that was latest before the push, or null for a new change. A push with an artifact digest the project does not store SHALL instead answer as *Missing artifacts upload before the version exists* requires.

### Requirement: An identical push stores no version
Refs: D5, D12, A2
When a push's paths, every file's bytes, and every artifact's path and SHA-256 equal the change's latest version, the server SHALL store no version, record no event, and answer `200` with `duplicate: true` and the latest version unchanged, including the `source` of the push that created it, with `replaced_version` equal to that latest version's number.

### Requirement: The push source is stored as given
Refs: D5, D11
The server SHALL store `source` with the version it creates, accepting `commit` as a 7 to 64 character lowercase hex SHA or null, `branch` as 1 to 256 bytes without control characters or null, and `dirty` as a boolean, and SHALL NOT check them against anything else. A push without a well-formed `source`, or with any key other than `files`, `source` and `artifacts` at the top level or `commit`, `branch` and `dirty` in `source`, SHALL be `422`.
