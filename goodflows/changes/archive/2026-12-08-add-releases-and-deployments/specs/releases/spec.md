## ADDED Requirements

### Requirement: Release routes require a key of the account
Refs: D2, G1
Release routes under `/api/v1/projects/:project/releases` SHALL accept any active `sk_` or `pk_` key of the project's account for reads (list, show, file download) and only `sk_` keys for writes (create, publish, delete). A `pk_` key on a write MUST get `403`, a cache key `403` on every release route, a missing or revoked key `401`, and a project of another account `404`.

### Requirement: Create a draft release
Refs: D1, D4, D8, G1
`POST /api/v1/projects/:project/releases` SHALL take a strict JSON body with `version`, `commit`, optional `notes` and `files` (a list of `name`, `size`, `sha256`, `content_type`), store a `draft` release with those files, and respond `201` with the release and `uploads`: for each file its `name`, a presigned `upload_url`, the `upload_headers` the PUT must send, and `upload_url_expires_at`. An invalid field, more than 100 files, two files with the same name, or a size outside 1 to 5,368,709,120 bytes MUST be `422` naming the field. A body with files when no object store is configured MUST be `503`; a release with no files needs no store.

### Requirement: Creating an existing version
Refs: D9
A create whose `version` the project already has SHALL respond `200` with the stored release when its `commit`, `notes` and files are the same: a draft with fresh `uploads` for every file, a published release with `uploads` empty. A different body MUST be `409` and change nothing. A draft past its expiry SHALL be deleted and the version created again with `201`.

### Requirement: Publish checks every file
Refs: D1, A1, D7, D22
`POST /api/v1/projects/:project/releases/:version/publish` SHALL check that each file's object is in the store with its declared size and SHA-256, then set the release `published` with `published_at` and record a `release_published` event, responding `200` with the release. When any object is missing or differs it MUST respond `422` on `files` naming those files, and the release stays `draft`. Publishing a published release SHALL return it with `200` and record no event. An unreachable store MUST be `503` with `retry-after`, an unknown or expired draft `404`.

### Requirement: Drafts expire
Refs: D10, D21
A draft release SHALL expire 24 hours after it was created. Publish, show, list and download MUST treat an expired draft as absent, and the sweep SHALL delete expired drafts and queue their objects for deletion. Create, publish and show SHALL report the release's `expires_at`, which is null once it is published.

### Requirement: List and show releases
Refs: D11, G1, D23
`GET /api/v1/projects/:project/releases` SHALL return the project's releases newest first, keyset-paged, each with `version`, `commit`, `status`, `published_at`, `inserted_at` and `file_count`, filtered exactly by optional `commit` and `status` (`draft` or `published`). A `commit` filter that is not 40 or 64 lowercase hex characters, or a `status` other than `draft` or `published`, MUST be `422` on that parameter. `GET .../releases/:version` SHALL return one release with its `notes` and its files (`name`, `size`, `sha256`, `content_type`); an unknown version is `404`.

### Requirement: Download a release file
Refs: D2, D3, D11, A2, G1
`GET /api/v1/projects/:project/releases/:version/files/:name` SHALL respond `302` with `location` a short-lived presigned GET of the file's object when the release is `published`. A draft release, an unknown version or an unknown file name MUST be `404`. Presigned URLs MUST NOT be logged.

### Requirement: Delete a release
Refs: D12
`DELETE /api/v1/projects/:project/releases/:version` with an `sk_` key SHALL delete the release and its files, queue each file's object for deletion, and respond `204`. A release that any deployment names MUST be `409` and stay. An unknown version is `404`.

### Requirement: Releases in the dashboard
Refs: D2, G3
A signed-in member of the account SHALL see a Releases page for each project listing its releases with version, commit, status and file count, and a page per release with its notes rendered as Markdown, its files with size and SHA-256, and, for a published release, a download link per file that redirects to a presigned GET. A non-member is sent to `/dashboard`.

### Requirement: Release routes are in the OpenAPI document
Refs: G1
The OpenAPI document SHALL describe every release route with its parameters, request body and responses.
