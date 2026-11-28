---
format: goodflows-change/1
id: add-change-artifacts
status: archived
size: project
door: one_way
capabilities: [stored-changes, change-artifacts]
depends_on: [add-stored-changes]
goals:
  - {id: G1, text: "Screenshots, videos and other files can be added to a goodflows change and stored on the server with each version"}
  - {id: G2, text: "The builder uses a change's artifacts as input, and the build must match the artifacts its scenarios cite"}
  - {id: G3, text: "A UI can list and show a stored change's artifacts through the same API the CLI uses"}
non_goals:
  - {id: N1, text: "Teaching gf-change-write and gf-change-build to use artifacts and making goodflows change push upload them; a companion change in agoodway/goodflows does that"}
  - {id: N2, text: "Comparing images or videos on the server; the verify agent judges a match"}
  - {id: N3, text: "Uploading artifacts from the UI or anywhere but a push"}
anti_goals:
  - {id: A1, text: "A cited artifact replaced without the intent set being approved again"}
  - {id: A2, text: "A version visible before all of its artifacts are stored"}
decisions:
  - id: D1
    question: What does incorporated into the build mean?
    answer: The builder uses the artifacts as input, and the build must match them
    by: user
    why: Artifacts carry intent that text cannot, such as a mockup or a recording of a bug
    rejected: [the files ship in the built code]
  - id: D2
    question: Where do artifacts live?
    answer: In the repository under goodflows/changes/<id>/artifacts/, uploaded by each push; the server stays a mirror
    by: user
    why: "Accepted recommendation: the repository stays the source of truth and the builder sees the files in its checkout"
    rejected: [upload artifacts only to the server]
  - id: D3
    question: What are the artifact limits, and how are they stored?
    answer: At most 200 artifacts per version, each 1 byte to 50 MiB (52,428,800 bytes), any content type, stored once per project and SHA-256
    by: user
    why: "Accepted recommendation: these are the verify-run artifact limits, and an unchanged screenshot should not upload again with every version"
    rejected: [a new object for every version]
  - id: D4
    question: Does replacing a cited artifact need the intent set approved again?
    answer: Yes. A cited artifact's SHA-256 is part of what the intent set approval covers
    by: user
    why: "Accepted recommendation: replacing a cited screenshot changes what the build must match"
    rejected: [approval covers only qa-scenarios.md text]
  - id: D5
    question: How does a push with artifacts upload them?
    answer: The push declares each artifact's path, size, content type and SHA-256 and gets one presigned upload for each digest the project does not store yet. The version exists only once every upload is done, and an unfinished push expires like an uploading verify run. An identical push compares artifact paths and digests as well as file bytes
    by: user
    why: "Accepted recommendation: it reuses the verify-run upload path and never shows a version with missing files"
    rejected: [send artifact bytes in the push body]
  - id: D6
    question: Who may read artifacts?
    answer: sk_ keys download them; pk_ keys get 403, as for file text
    by: user
    why: "Accepted recommendation: artifacts are change content, like file text"
    rejected: [pk_ keys download artifacts]
  - id: D7
    question: How long are artifacts kept?
    answer: As long as any version that uses their digest; they have no time-based expiry, and an object is deleted only when no stored version of the project uses its digest
    by: user
    why: "Accepted recommendation: versions are kept forever, and the bar the build must match should not vanish after 30 days"
    rejected: [the 30-day verify-run retention]
  - id: D8
    question: Which artifact paths are allowed?
    answer: "Any path under artifacts/, with nested folders, each segment matching [A-Za-z0-9][A-Za-z0-9._-]*, counted against their own limit of 200 rather than the 100 text files"
    by: user
    why: "Accepted recommendation: artifacts need file extensions and capitals, and they should not eat into the text file limit"
    rejected: [a flat artifacts/ folder, one shared file limit]
  - id: D9
    question: What happens when the server has no object store?
    answer: A push that declares artifacts is 503; a push without artifacts still works
    by: user
    why: "Accepted recommendation: verify runs behave the same way, and text-only changes should not depend on an object store"
    rejected: [refuse every push]
  - id: D10
    question: How does a scenario cite an artifact so the approval covers it?
    answer: "qa-scenarios.md names a cited artifact as artifacts/<path>#sha256=<64 lowercase hex> in its body. The intent set approval already covers the file's raw bytes, so a replaced artifact changes the citation and needs a new approval. A push whose qa-scenarios.md cites an artifact the push does not carry with that digest is 422"
    by: agent
    why: "It meets D4 without changing the scenario-set digest or upload format, and the server can check every citation at push time"
    rejected: [add an artifacts map to the scenario-set upload and its digest, cite by path alone]
  - id: D11
    question: What do the push and its completion answer?
    answer: "A push whose artifacts are all stored already answers as add-stored-changes does (201, or 200 for a duplicate). Otherwise it answers 202 with a pending push id, its expiry, and one presigned upload per missing digest; POST /api/v1/projects/:project/changes/pushes/:push_id/commit then stores the version and answers 201, or 200 with duplicate true when the latest version became identical meanwhile. A commit before every object is in the store with its declared size and SHA-256 is 409 naming the missing paths; an unknown or expired push is 404"
    by: agent
    why: "It follows the verify-run upload flow, answering 202 and 409 where verify runs answer 201 and 422, so the CLI reuses one flow while a pending push stays distinct from a stored version"
    rejected: [a single long request, a version that is visible while uploading]
  - id: D12
    question: When does a pending push get its version number and its comparison?
    answer: At commit. The duplicate check, the archived check and the version number all run when the push commits, so concurrent pushes keep consecutive numbers
    by: agent
    why: "add-stored-changes promises consecutive versions with none lost, and a version number handed out at reservation would leave gaps when a push expires"
    rejected: [assign the version at reservation]
  - id: D13
    question: How is a pending push's expiry and an artifact's content type set?
    answer: "A pending push expires after the cache reservation TTL, as uploading verify runs do. content_type is a type/subtype media type of at most 255 bytes, stored as given and sent back on download"
    by: agent
    why: "Both match the verify-run artifact rules already in the server"
    rejected: [a separate TTL setting, sniff the content type]
  - id: D14
    question: How are artifacts downloaded?
    answer: "Each version read lists its artifacts with path, size, content_type and sha256. GET /api/v1/projects/:project/changes/:change_id/versions/:n/artifacts/*path redirects an sk_ key to a presigned download; *path is the artifact's path without its leading artifacts/; an unknown path is 404"
    by: agent
    why: "Presigned redirects are how verify-run evidence downloads work, and the server never streams the bytes"
    rejected: [return presigned URLs inside the version read]
  - id: D15
    question: Who may commit a pending push, and what does a repeated commit answer?
    answer: "Only the sk_ key that made the push commits it; another sk_ key gets 404, as for an unknown push, and a pk_ key 403. Until the pending push expires, a commit after its first successful commit (201 or 200) answers with that status and body and stores nothing new. A commit answered 409 for missing uploads or 503 leaves the push committable; a commit answered 409 because the change is archived ends the push, so later commits are 404. Deleting a change ends its pending pushes"
    by: agent
    why: "Verify runs let only the uploading key commit and answer a retried commit the same way, so a CLI that lost a response does not report a stored version as failed"
    rejected: [any sk_ key commits, 404 after a successful commit]
  - id: D16
    question: What happens when the object store cannot answer during a push or a commit?
    answer: "503 with retry-after 1, storing nothing; a pending push stays open until its expiry"
    by: agent
    why: Verify runs answer an unreachable store the same way, and the CLI already retries it
    rejected: [fail the pending push]
  - id: D17
    question: When is a digest stored, and how does a client get fresh upload URLs?
    answer: "A digest is stored when its object is in the store and a stored version or an unexpired pending push of the project uses it. No object an unexpired pending push declares is deleted, and a digest queued or being deleted counts as missing. Sending the same push again from the same key, with byte-for-byte the same body, while it is pending answers 202 with fresh URLs for the digests still missing and resets its expiry; any other push opens a new pending push"
    by: agent
    why: "Without it, cleanup can delete an object a pending push relied on and a version becomes visible with a missing file (A2); upload URLs expire long before a 10 GiB push can finish"
    rejected: [count only stored versions, a separate re-presign route]
  - id: D18
    question: Where do content_type and size live when versions share a digest?
    answer: "A digest's size and content_type are fixed by the first declaration that stores or reserves it. A later declaration of that digest with a different content_type is accepted, and every version lists and downloads the digest with the stored content_type. A later declaration with a different size is 422 with errors.error artifact_size_mismatch, the sha256 and the stored size"
    by: agent
    why: "The object store fixes Content-Type at upload and R2 does not document response-content-type overrides, so one object per digest (D3) carries one type; the CLI picks types from file extensions, so refusing a different type would leave the user a 422 they can fix only by changing the bytes. Equal SHA-256 with a different size can only be a broken declaration"
    rejected: [422 for a different content_type, content_type per version with a download override, one object per digest and content type]
  - id: D19
    question: How does A1 hold when nobody pushes the stored change?
    answer: The companion change in agoodway/goodflows makes the verify step compare each cited artifact's checkout SHA-256 with its citation and fail that Must scenario on a mismatch; the server checks citations only on push
    by: agent
    why: A change request does not need a stored change, so the server sees no push in that case
    rejected: [make change requests require a stored change]
  - id: D20
    question: Which refusal wins, and how does a client tell the two 409s apart?
    answer: "413, then 422 for the body, paths, artifacts and citations, then 422 for qa-scenarios.md, then 503 without an object store, then 507 over the storage cap, then 409 for an archived change, then 202, 201 or 200. Each 409 body carries a stable code: one for missing uploads with their paths, one for an archived change"
    by: agent
    why: "It extends the add-stored-changes order, validates before storage as verify runs do, and the CLI matches conflicts by code"
    rejected: [503 before validation]
  - id: D21
    question: What are the pending-push and conflict wire fields?
    answer: "The 202 body has push_id, expires_at and uploads, each upload with sha256, the paths that declare it, url and headers. Each 409 body is errors {error, detail}: error is uploads_missing with paths for missing uploads, and change_archived for an archived change, including the push-time 409 of add-stored-changes"
    by: agent
    why: "The companion CLI reads these fields, two paths may share one upload, and the other 409s of this server already carry an errors.error code"
    rejected: [leave the field names to the builder]
  - id: D22
    question: What counts as a citation in qa-scenarios.md?
    answer: "In the text after the front matter, including code fences, every token starting with artifacts/ and containing #sha256= is a citation, where a token is a maximal run of characters other than whitespace and ()[]<>`\"'. A citation whose path breaks D8 or whose digest is not exactly 64 lowercase hex characters is 422, like one that names no declared artifact"
    by: agent
    why: "The server and the companion's writer and verify step must find the same citations, and a mistyped citation must fail rather than be skipped"
    rejected: [ignore malformed citations, skip code fences]
  - id: D23
    question: How long may store checks take on a push or commit?
    answer: "Store lookups run with bounded concurrency; a push or commit that cannot finish them within 30 seconds answers 503 with retry-after 1, storing nothing"
    by: agent
    why: "A commit may check up to 200 objects, and a request that hangs gets retried by clients and proxies anyway"
    rejected: [no bound]
  - id: D24
    question: May one version hold artifact paths that differ only by ASCII case?
    answer: "No. A push whose artifact paths include two that are equal ignoring ASCII case is 422 naming both"
    by: agent
    why: "A pull to a case-insensitive file system, as on macOS or Windows, cannot write both, and the CLI refuses such a push locally too"
    rejected: [accept them]
  - id: D25
    question: Is a project's artifact storage capped?
    answer: "Yes. Each project has a configurable cap on the bytes of its distinct artifact objects, default 50 GiB (53,687,091,200 bytes), counting digests reserved by unexpired pending pushes. A push whose new digests would exceed it is 507, storing nothing"
    by: user
    why: "Accepted recommendation: versions are kept forever and any sk_ key can push, so storage would otherwise grow without bound; the default matches the cache quota"
    rejected: [unbounded storage]
  - id: D26
    question: "Where do the 202 body's fields sit, and what does a resend of a pending push answer once nothing is missing?"
    answer: "Under data, like every other response: data holds push_id, expires_at and uploads. A resend of a pending push's body when no digest is still missing answers as a push whose digests are all stored"
    by: user
    why: "Found while building: every response of this API wraps its body in data, and a resend after every upload landed has nothing left to upload. Accepted recommendation"
  - id: D27
    question: What does a push that declares one sha256 with two sizes answer?
    answer: "422 naming both paths, storing nothing, without errors.error artifact_size_mismatch, since no stored size exists to report"
    by: user
    why: "Found while building: artifact_size_mismatch reports a stored size, which such a push does not have. Accepted recommendation"
  - id: D28
    question: What does the artifact download route answer while no object store is configured?
    answer: "503 for an sk_ key"
    by: user
    why: "Found while building: there is no store to sign a download from. Accepted recommendation"
  - id: D29
    question: What does a commit answer while no object store is configured?
    answer: "503 with retry-after 1, storing nothing and leaving the push committable"
    by: user
    why: "Found while building: a commit cannot check its uploads without a store, and the push and commit 503s for a store that cannot answer already send retry-after 1. Accepted recommendation"
  - id: D30
    question: Does a resend that stores or matches a version count as the pending push's commit?
    answer: "Yes. A resend of a pending push's body that stores (201) or matches (200 duplicate) a version counts as that pending push's first successful commit, so until it expires a commit of that push answers with the resend's status and body and stores nothing new"
    by: user
    why: "Found while building: without it, a commit after the resend could store the same content again as a new version once another push landed. Accepted recommendation"
left_to_builder:
  - "Table layout for artifacts, pending pushes and digest reference counts, and how an unused object is found and deleted, as long as no object a stored version or unexpired pending push uses is ever deleted, an object nothing uses is eventually deleted, including one uploaded after its pending push expired, and a test can trigger the cleanup"
  - Response field names not fixed by D11, D14 and D21, and the OpenAPI schema names
  - "Wording of errors a person reads, with the bar that each error names the input or state at fault and what to do next: the artifact path, the limit, the missing upload or the bad citation"
  - How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test
---

## Why

tbrewer wants screenshots, videos and other artifacts added to a change and incorporated into its build; a reviewer needs to know the result was checked against them.

## Context

This change depends on `add-stored-changes`, which adds the stored-changes API and is being built. That change accepts only four text paths and 2 MiB of text per push, so binary media needs its own upload path. Amending it would have reopened an approved change mid-build and changed the CLI's wire contract, so this is a separate change written on top of its delta.

Verify runs already store binary artifacts: the run declares each artifact's size, content type and SHA-256, gets one presigned PUT per artifact, stays `uploading` until a commit finds every object, and expires otherwise. Evidence downloads redirect to presigned GETs. The intent scenario set's approval is tied to the SHA-256 of `qa-scenarios.md`'s raw bytes, and a failed Must scenario already blocks a change request's verdict.

No durable OpenSpec spec needs an edit; stored changes already block project deletion through `add-stored-changes`.

The build skills (`gf-change-write`, `gf-change-build`) and `goodflows change push` live in agoodway/goodflows.

## Approaches

- **Scenarios cite artifacts (picked).** A Must scenario's expected result names the artifact it must match, so the existing verdict rules block a merge that does not match.
- **Pixel diffs on the server.** Precise for screenshots, useless for videos and logs, and fragile across fonts and window sizes.
- **A new artifact-matched verdict rule.** More explicit, but it needs new fields in the verify-run and scenario-set formats and repeats what scenario results already carry.
