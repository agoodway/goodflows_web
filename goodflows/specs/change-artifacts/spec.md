# change-artifacts Specification

## Requirements

### Requirement: A push declares its artifacts
Each entry of a push's `artifacts` SHALL have exactly `path`, `size`, `content_type` and `sha256`. A push SHALL be refused with `422`, storing nothing, when an entry's `path` is not under `artifacts/` with every segment matching `[A-Za-z0-9][A-Za-z0-9._-]*` and at most 512 bytes in all, when two entries share a path or have paths equal ignoring ASCII case, when `size` is not 1 to 52,428,800, when `content_type` is not a `type/subtype` media type of at most 255 bytes, when `sha256` is not 64 lowercase hex characters, when two entries declare one `sha256` with different `size`s, naming both paths, or when it declares more than 200 artifacts. A declaration of a stored or reserved digest with a different `size` SHALL be `422` with `errors.error` `artifact_size_mismatch`, its `sha256` and the stored `size`; one with a different `content_type` SHALL be accepted, and the version SHALL list the digest with its stored `content_type`. Artifacts SHALL NOT count toward the text file limits.

### Requirement: Missing artifacts upload before the version exists
A push with an artifact digest the project does not store SHALL answer `202` with `data` holding `push_id`, `expires_at`, and `uploads`, one presigned upload per missing digest with its `sha256` and the paths that declare it, signed with its size, content type and SHA-256. `POST /api/v1/projects/:project/changes/pushes/:push_id/commit` SHALL store the version and answer as a push does once every missing object is in the store with its declared size and SHA-256, and SHALL otherwise answer `409` with `errors.error` `uploads_missing` naming the missing paths, storing nothing, and leaving the push committable. Only the `sk_` key that made the push SHALL commit it; another `sk_` key's commit SHALL be `404`, as for an unknown, expired or ended push, and a `pk_` key's `403`. A commit after the first successful commit SHALL answer as that commit did and store nothing new. Sending the same body again from the same key while it is pending SHALL answer `202` with fresh uploads for the digests still missing and reset its expiry; when no digest is still missing it SHALL answer as a push whose digests are all stored, and that answer SHALL count as the pending push's first successful commit, so until it expires a commit of that push SHALL answer with the resend's status and body and store nothing new. When the object store cannot answer, or its lookups do not finish within 30 seconds, a push or commit SHALL be `503` with `retry-after: 1`, storing nothing. A pending push SHALL expire after the cache reservation TTL, and no read SHALL show its version.

### Requirement: A pending push is checked again when it commits
When a pending push commits, the archived check (a `409` with `errors.error` `change_archived`, which ends the push), the duplicate check and the version number SHALL be decided at that moment, so concurrent pushes and commits of one change get consecutive version numbers with none lost.

### Requirement: Artifacts are stored once per digest
The server SHALL store one object per project and SHA-256 and reuse it for every version and change of the project that declares that digest, without asking for it again. A digest counts as stored while its object is in the store, is not queued for deletion, and a stored version or an unexpired pending push of the project uses it. The server SHALL never delete an object a stored version or unexpired pending push uses, SHALL delete one that nothing uses, and SHALL never delete an object by age alone.

### Requirement: Cited artifacts must be in the push
Every citation in the body of a pushed `qa-scenarios.md`, as D22 defines it, SHALL have the form `artifacts/<path>#sha256=<64 lowercase hex>` with a path under D8's rule and SHALL name an artifact the same push declares with that path and SHA-256; otherwise the push SHALL be refused with `422`, naming the citation, storing nothing.

### Requirement: Versions list their artifacts and sk_ keys download them
The change read and the single-version read SHALL list the version's artifacts with `path`, `size`, `content_type` and `sha256`. `GET /api/v1/projects/:project/changes/:change_id/versions/:n/artifacts/*path` where `*path` is the artifact's `path` without its leading `artifacts/`, SHALL redirect an `sk_` key to a presigned download of the artifact served with its digest's `content_type`, SHALL be `404` for an unknown change, version or path, SHALL be `403` for a `pk_` key whether or not the artifact exists, and SHALL be `503` for an `sk_` key while no object store is configured. Presigned URLs SHALL never be logged.

### Requirement: Pushes with artifacts need an object store
While no object store is configured, a push that declares at least one artifact SHALL be `503`, storing nothing, a commit of a pending push SHALL be `503` with `retry-after: 1`, storing nothing and leaving the push committable, and a push without artifacts SHALL behave as it does with a store.

### Requirement: Artifact storage is capped per project
The server SHALL refuse with `507`, storing nothing, a push whose digests not yet stored or reserved would bring the project's distinct artifact bytes, counting digests reserved by unexpired pending pushes, over the project cap: configurable, 53,687,091,200 bytes by default. A push whose digests are all stored SHALL not be refused by the cap.

### Requirement: The artifact routes are in the OpenAPI document
The push body's `artifacts`, the `202` pending-push response, the commit route and the artifact download route SHALL be described in the OpenAPI document with every response status they return.
