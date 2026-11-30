---
format: qa-scenarios/2
source: intent
change: "add-change-artifacts"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Push with new artifacts uploads them, then commits a version"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "A push stores a new version of a change"
        implied: true
      - capability: "change-artifacts"
        requirement: "Missing artifacts upload before the version exists"
        implied: true
  - id: 2
    name: "Commit before every upload is done is refused"
    priority: must
    covers:
      - capability: "change-artifacts"
        requirement: "Missing artifacts upload before the version exists"
        implied: true
  - id: 3
    name: "Already stored digests skip the upload"
    priority: must
    covers:
      - capability: "change-artifacts"
        requirement: "Artifacts are stored once per digest"
        implied: true
      - capability: "stored-changes"
        requirement: "A push stores a new version of a change"
        implied: true
  - id: 4
    name: "Identical push compares artifact digests"
    priority: must
    covers:
      - capability: "stored-changes"
        requirement: "An identical push stores no version"
        implied: true
  - id: 5
    name: "Bad artifact declarations are refused"
    priority: must
    covers:
      - capability: "change-artifacts"
        requirement: "A push declares its artifacts"
        implied: true
      - capability: "stored-changes"
        requirement: "The push source is stored as given"
        implied: true
  - id: 6
    name: "Citations must match a declared artifact"
    priority: must
    covers:
      - capability: "change-artifacts"
        requirement: "Cited artifacts must be in the push"
        implied: true
  - id: 7
    name: "Concurrent commits keep consecutive versions"
    priority: must
    covers:
      - capability: "change-artifacts"
        requirement: "A pending push is checked again when it commits"
        implied: true
  - id: 8
    name: "Download artifacts with sk_ keys only"
    priority: must
    covers:
      - capability: "change-artifacts"
        requirement: "Versions list their artifacts and sk_ keys download them"
        implied: true
  - id: 9
    name: "Objects are deleted only when no version uses them"
    priority: must
    covers:
      - capability: "change-artifacts"
        requirement: "Artifacts are stored once per digest"
        implied: true
  - id: 10
    name: "No object store refuses only pushes with artifacts"
    priority: must
    covers:
      - capability: "change-artifacts"
        requirement: "Pushes with artifacts need an object store"
        implied: true
  - id: 12
    name: "Storage cap refuses pushes that would exceed it"
    priority: must
    covers:
      - capability: "change-artifacts"
        requirement: "Artifact storage is capped per project"
        implied: true
  - id: 11
    name: "OpenAPI describes the artifact routes"
    priority: must
    covers:
      - capability: "change-artifacts"
        requirement: "The artifact routes are in the OpenAPI document"
        implied: true
---

# QA: add-change-artifacts

Run these against a local GoodFlows Web server with a configured object store, one project `web`, an `sk_` and a `pk_` key of its account, and a change `add-login` with `artifacts/login.png` and `artifacts/bug/repro.mp4`.

## Scenarios

### 1. Push with new artifacts uploads them, then commits a version (Must)

1. With the `sk_` key, push `add-login` declaring both artifacts with their size, content type and SHA-256.
   - Expect: `202` with a pending push id, an expiry, and two presigned uploads; `GET .../changes/add-login` is still `404`.
2. Upload both objects, then commit the pending push.
   - Expect: `201` with version 1; the version read lists both artifacts with path, size, content type and SHA-256.
3. Commit the same pending push again.
   - Expect: the same `201` and body; still one version.

### 2. Commit before every upload is done is refused (Must)

1. Push declaring both artifacts, upload only `login.png`, and commit.
   - Expect: `409` with `errors.error` `uploads_missing` naming `artifacts/bug/repro.mp4`; no version is stored.
2. Send the same push again.
   - Expect: `202` with a fresh upload for `repro.mp4` only.
3. Commit with a different `sk_` key of the account.
   - Expect: `404`; no version is stored.
4. Wait past the expiry without uploading, then commit.
   - Expect: after expiry the commit is `404`; no version is stored.

### 3. Already stored digests skip the upload (Must)

1. After scenario 1, push a second change `add-logout` that declares `artifacts/login.png` with the same SHA-256.
   - Expect: `201` straight away, with no pending push and no upload asked for.
2. Push declaring `login.png`'s SHA-256 with a different `size`.
   - Expect: `422` with `errors.error` `artifact_size_mismatch` and the stored size; nothing is stored.
3. Push `add-logout` declaring `login.png`'s SHA-256 as `artifacts/shot.bin` with `content_type` `application/octet-stream`.
   - Expect: accepted; the version lists `artifacts/shot.bin` with the stored type `image/png`, and its download is served as `image/png`.

### 4. Identical push compares artifact digests (Must)

1. Push `add-login` again with the same files and artifacts.
   - Expect: `200` with `duplicate` true and the version unchanged.
2. Push with the same text files but a changed `login.png`, upload it and commit.
   - Expect: `201` with version 2.

### 5. Bad artifact declarations are refused (Must)

1. Push declaring both `artifacts/Shot.png` and `artifacts/shot.png`.
   - Expect: `422` naming both paths; nothing is stored.
2. Push declaring `assets/login.png`, then `artifacts/.hidden`, then a 52,428,801-byte artifact, then a `sha256` of 63 characters, then a `content_type` of `png`, then 201 artifacts, then an entry with an extra `url` key.
   - Expect: each is `422` naming the artifact; nothing is stored.
3. Push with 100 text files and 200 artifacts.
   - Expect: accepted; artifacts do not count toward the text file limit.

### 6. Citations must match a declared artifact (Must)

1. Push a `qa-scenarios.md` citing `artifacts/login.png#sha256=<digest A>` while declaring `login.png` with digest B.
   - Expect: `422` naming the citation; nothing is stored.
2. Push citing `artifacts/login.png#sha256=` with 63 hex characters, inside a code fence.
   - Expect: `422` naming the citation; nothing is stored.
3. Push citing `artifacts/missing.png#sha256=<digest A>` without declaring it.
   - Expect: `422`; nothing is stored.
4. Push with the citation and declaration both at digest A.
   - Expect: accepted.

### 7. Concurrent commits keep consecutive versions (Must)

1. Start five pending pushes of `add-login`, each with a different new artifact, upload all objects, and commit all five at once.
   - Expect: five versions numbered consecutively with no gap or repeat.

### 8. Download artifacts with sk_ keys only (Must)

1. With the `sk_` key, `GET .../changes/add-login/versions/1/artifacts/bug/repro.mp4`.
   - Expect: a redirect to a download whose bytes have the declared SHA-256.
2. Request `.../versions/1/artifacts/none.png` with the `sk_` key.
   - Expect: `404`.
3. Request both paths with the `pk_` key.
   - Expect: `403` for both.

### 9. Objects are deleted only when no version uses them (Must)

1. Delete `add-logout`, which shares `login.png` with `add-login`.
   - Expect: `add-login`'s `login.png` still downloads.
2. Delete `add-login` too, then trigger unused-object cleanup.
   - Expect: the `login.png` object is gone from the store.

### 10. No object store refuses only pushes with artifacts (Must)

1. Start the server without an object store and push a change with an artifact.
   - Expect: `503`; nothing is stored.
2. Push a change without artifacts.
   - Expect: `201`.

### 12. Storage cap refuses pushes that would exceed it (Must)

1. Set the project cap to 10 MiB and push a change with an 8 MiB artifact; leave it pending.
   - Expect: `202`.
2. Push another change with a new 3 MiB artifact.
   - Expect: `507`; nothing is stored or reserved.
3. Push a change that declares only the 8 MiB artifact's digest.
   - Expect: not refused by the cap.

### 11. OpenAPI describes the artifact routes (Must)

1. Fetch the OpenAPI document.
   - Expect: it describes the push body's `artifacts`, the `202` response, the commit route and the download route with their response statuses.
