## ADDED Requirements

### Requirement: Links are read when well formed
Refs: D1, D6, D8, G2
The server SHALL store `links` from `change.md`'s front matter with each version when it passes the rules a workflow run's `links` must pass, and null when it is missing or breaks any of them in a front matter that parses (a front matter that does not parse is refused as today), without refusing the push and with the same push response as when it is well formed.

#### Scenario: One bad ticket
- **WHEN** a pushed `change.md` has `links` with tickets `GOO-1` and `GOO,2` and a valid thread URL
- **THEN** the push answers `201` and the version's `links` is null

### Requirement: Change and version reads return links
Refs: D2, D3, D8, G2
`GET /api/v1/projects/:project/changes/:change_id` and `GET /api/v1/projects/:project/changes/:change_id/versions/:n` SHALL return the version's `links`, as stored, with `tickets` and `threads` as given, or null. The change list, the versions list and every push response, including a duplicate push and a committed pending push, SHALL NOT include `links`.

### Requirement: Versions stored before links were read have none
Refs: D4
Every version stored before the server read `links` SHALL return `links` null, whatever its `change.md` holds.
