---
format: qa-scenarios/2
source: intent
change: "add-releases-and-deployments"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Create, upload, publish and download a release"
    priority: must
    covers:
      - capability: "releases"
        requirement: "Create a draft release"
        implied: true
      - capability: "releases"
        requirement: "Publish checks every file"
        implied: true
      - capability: "releases"
        requirement: "Download a release file"
        implied: true
  - id: 2
    name: "Publish refuses a missing or wrong file"
    priority: must
    covers:
      - capability: "releases"
        requirement: "Publish checks every file"
        implied: true
  - id: 3
    name: "Retrying a create and reusing a version"
    priority: must
    covers:
      - capability: "releases"
        requirement: "Creating an existing version"
        implied: true
  - id: 4
    name: "Invalid release bodies are refused"
    priority: must
    covers:
      - capability: "releases"
        requirement: "Create a draft release"
        implied: true
  - id: 5
    name: "Keys and accounts on release routes"
    priority: must
    covers:
      - capability: "releases"
        requirement: "Release routes require a key of the account"
        implied: true
  - id: 6
    name: "List, filter and show releases, drafts included"
    priority: must
    covers:
      - capability: "releases"
        requirement: "List and show releases"
        implied: true
      - capability: "releases"
        requirement: "Download a release file"
        implied: true
  - id: 7
    name: "Expired drafts disappear and are swept"
    priority: must
    covers:
      - capability: "releases"
        requirement: "Drafts expire"
        implied: true
  - id: 8
    name: "Delete a release"
    priority: must
    covers:
      - capability: "releases"
        requirement: "Delete a release"
        implied: true
  - id: 9
    name: "Deploy a release and finish the deployment"
    priority: must
    covers:
      - capability: "deployments"
        requirement: "Start a deployment of a published release"
        implied: true
      - capability: "deployments"
        requirement: "Finish a deployment once"
        implied: true
      - capability: "deployments"
        requirement: "List deployments"
        implied: true
  - id: 10
    name: "Environments show only succeeded deployments"
    priority: must
    covers:
      - capability: "deployments"
        requirement: "Each environment shows its current release"
        implied: true
  - id: 11
    name: "Keys and bad input on deployment routes"
    priority: must
    covers:
      - capability: "deployments"
        requirement: "Deployment routes require a key of the account"
        implied: true
      - capability: "deployments"
        requirement: "Start a deployment of a published release"
        implied: true
  - id: 12
    name: "Release and deployment events reach the feed"
    priority: must
    covers:
      - capability: "project-events"
        requirement: "Release and deployment events are recorded in the project feed"
        implied: true
      - capability: "project-events"
        requirement: "Events have a fixed shape"
        implied: true
      - capability: "project-events"
        requirement: "Each event type carries its change"
        implied: true
  - id: 13
    name: "Releases and deployments block project deletion"
    priority: must
    covers:
      - capability: "projects"
        requirement: "Recipes, test reports, and workflow runs protect a project from deletion"
        scenario: "Delete a project with only a release"
      - capability: "releases"
        requirement: "Delete a release"
        implied: true
  - id: 14
    name: "Releases and environments in the dashboard"
    priority: must
    covers:
      - capability: "releases"
        requirement: "Releases in the dashboard"
        implied: true
      - capability: "deployments"
        requirement: "Environments and deployment history in the dashboard"
        implied: true
  - id: 15
    name: "OpenAPI documents the new routes and events"
    priority: must
    covers:
      - capability: "releases"
        requirement: "Release routes are in the OpenAPI document"
        implied: true
      - capability: "deployments"
        requirement: "Deployment routes are in the OpenAPI document"
        implied: true
      - capability: "project-events"
        requirement: "Release and deployment events are recorded in the project feed"
        implied: true
---

# QA: add-releases-and-deployments

Run against an instance the verify-goodflows skill launches, with MinIO started by `app/scripts/minio.sh` and its `CACHE_S3_*` settings exported before launch, so the server has object storage. Use the run's `verify-cli` key (an `sk_` key of Acme Corp) and a project `rel` created with it, plus a `pk_` key created on the API keys page. `$P` stands for `/api/v1/projects/rel`.

## Scenarios

### 1. Create, upload, publish and download a release (Must)

1. Make a 1 KiB file `app.tar.gz` and note its size and SHA-256. POST `$P/releases` with `version` `1.0.0`, a 40-hex `commit`, `notes` `"# Hello"` and that file.
   - Expect: 201; `status` `draft`; `uploads` has one entry for `app.tar.gz` with an `upload_url`, `upload_headers` and `upload_url_expires_at`.
2. PUT the file's bytes to `upload_url` with every header in `upload_headers`.
   - Expect: MinIO answers 200.
3. POST `$P/releases/1.0.0/publish`.
   - Expect: 200; `status` `published` and `published_at` set.
4. GET `$P/releases/1.0.0/files/app.tar.gz` without following redirects, then fetch its `location`.
   - Expect: 302; the fetched bytes have the declared SHA-256.
5. Search `server.log` for the host and query of the upload and download URLs.
   - Expect: neither presigned URL appears in the log.

### 2. Publish refuses a missing or wrong file (Must)

1. Create release `1.1.0` with two files `a.bin` and `b.bin`. Upload `a.bin` correctly and do not upload `b.bin`.
2. POST `$P/releases/1.1.0/publish`.
   - Expect: 422 on `files` naming `b.bin` and not `a.bin`; GET `$P/releases/1.1.0` still shows `status` `draft`.
3. GET `$P/releases/1.1.0/files/a.bin`.
   - Expect: 404, because the release is a draft.
4. Upload `b.bin` and publish again.
   - Expect: 200 and `status` `published`.

### 3. Retrying a create and reusing a version (Must)

1. Create draft `2.0.0` with one file, then send the identical body again.
   - Expect: 200 with the same release and fresh `uploads` for the file; one `2.0.0` row in the database.
2. Send a body for `2.0.0` with a different `commit`.
   - Expect: 409; GET `$P/releases/2.0.0` still shows the first commit.
3. Send the identical body for published release `1.0.0` again.
   - Expect: 200 with `status` `published` and `uploads` empty.

### 4. Invalid release bodies are refused (Must)

1. POST `$P/releases` with `version` `../x`.
   - Expect: 422 on `version`.
2. POST with a `commit` of 39 hex characters.
   - Expect: 422 on `commit`.
3. POST with two files named `a.bin`.
   - Expect: 422 naming the files, and no release stored.
4. POST with a file of size 5,368,709,121.
   - Expect: 422 on the file's size.
5. POST a valid release with `files` `[]`.
   - Expect: 201 with `uploads` empty, and publishing it is 200.

### 5. Keys and accounts on release routes (Must)

1. With the `pk_` key, POST `$P/releases`, POST publish and DELETE a release.
   - Expect: 403 on each, and nothing changes.
2. With the `pk_` key, list, show and download a file of `1.0.0`.
   - Expect: 200, 200 and 302.
3. With no key, GET `$P/releases`.
   - Expect: 401.
4. With a key of Globex Industries, GET `/api/v1/projects/rel/releases`.
   - Expect: 404.

### 6. List, filter and show releases, drafts included (Must)

1. GET `$P/releases`.
   - Expect: 200; newest first, drafts included with `status` `draft`, each with `file_count`.
2. GET `$P/releases?status=published` and `?commit=<1.0.0's commit>`.
   - Expect: only published releases; only `1.0.0`.
3. GET `$P/releases?limit=1`, then the `next_cursor` page.
   - Expect: one release per page and no release on both pages.
4. GET `$P/releases/1.0.0` and `$P/releases/nope`.
   - Expect: 200 with `notes` and each file's `name`, `size`, `sha256`, `content_type`; 404.
5. GET `$P/releases/1.0.0/files/missing.bin`.
   - Expect: 404.

### 7. Expired drafts disappear and are swept (Must)

1. Create draft `3.0.0` with one uploaded file, then set its `expires_at` into the past with `psql` against the run's database (named in `run.md`). Record it in the run as a setup write: the verify skill's `db` helper only reads, and this is the one write the scenario needs.
2. GET `$P/releases/3.0.0` and POST its publish.
   - Expect: 404 on both, and the list no longer includes it.
3. Run the cache sweep once.
   - Expect: the release row is gone and its file's object key is queued in `cache_object_deletions`.
4. Create `3.0.0` again with a different commit.
   - Expect: 201.

### 8. Delete a release (Must)

1. DELETE `$P/releases/2.0.0` with the `sk_` key.
   - Expect: 204; a later GET is 404; its file's object key is in `cache_object_deletions`.
2. DELETE `$P/releases/nope`.
   - Expect: 404.

### 9. Deploy a release and finish the deployment (Must)

1. POST `$P/deployments` with `version` `1.0.0`, `environment` `production` and `url` `https://app.example.com`.
   - Expect: 201 with an `id`, `status` `in_progress` and `started_at`.
2. POST `$P/deployments/<id>/status` with `status` `succeeded`.
   - Expect: 200 with `status` `succeeded` and `finished_at` set.
3. Send `succeeded` again.
   - Expect: 200, and no second finish event in the feed.
4. Send `failed`.
   - Expect: 409, and the deployment stays `succeeded`.
5. Send `status` `done` to another deployment, and any status to an unknown id.
   - Expect: 422 on `status`; 404.
6. GET `$P/deployments?environment=production`.
   - Expect: the deployment, with `version`, `environment`, `status`, `url`, `started_at` and `finished_at`.

### 10. Environments show only succeeded deployments (Must)

1. Deploy `1.1.0` to `production` and leave it `in_progress`. Deploy `1.0.0` to `staging` and mark it `failed`.
2. GET `$P/environments`.
   - Expect: `production` and `staging` in name order; `production`'s `current.version` is `1.0.0`; `staging`'s `current` is null.
3. Mark the `1.1.0` production deployment `succeeded` and read environments again.
   - Expect: `production`'s `current.version` is `1.1.0`, with that deployment's id and `finished_at`.

### 11. Keys and bad input on deployment routes (Must)

1. With the `pk_` key, POST `$P/deployments` and POST a status.
   - Expect: 403 on both.
2. With the `pk_` key, GET `$P/deployments` and `$P/environments`.
   - Expect: 200 on both.
3. With the `sk_` key, create draft `5.0.0` with no files and deploy it without publishing, then deploy version `9.9.9`, which does not exist.
   - Expect: 422 on `version` for both.
4. Deploy with `environment` `""` and with `url` `ftp://x`.
   - Expect: 422 on `environment`; 422 on `url`.
5. DELETE the release `1.0.0`, which deployments name.
   - Expect: 409, and the release remains.

### 12. Release and deployment events reach the feed (Must)

1. Register a webhook for the project with the verify skill's webhook receiver, then publish a new release `4.0.0` and deploy it to `qa`, then mark that deployment `succeeded`.
2. GET `$P/events`.
   - Expect: one `release_published` with `number` null and `data` `version` `4.0.0`, its `commit` and `file_count`; two `deployment_status_changed` with `from` null then `to` `in_progress`, and `from` `in_progress` then `to` `succeeded`, each with `deployment_id`, `version` and `environment` `qa`; `actor.channel` `cli`.
3. Read the webhook receiver's log.
   - Expect: it received all three events.

### 13. Releases and deployments block project deletion (Must)

1. Create project `rel-empty` and a draft release in it, then DELETE the project.
   - Expect: 409, and the project and release remain.
2. Delete the release, then delete the project.
   - Expect: 204 on both, and a later GET of the project is 404.
3. DELETE project `rel`, which has deployments.
   - Expect: 409.

### 14. Releases and environments in the dashboard (Must)

1. Sign in as `user@example.com` and open project `rel`'s Releases page.
   - Expect: a row per release with version, commit, status and file count.
2. Open release `1.0.0`.
   - Expect: the notes render "Hello" as a heading; the file table shows `app.tar.gz` with its size and SHA-256 and a download link; its deployments list `production` with status `succeeded`.
3. Follow the download link.
   - Expect: a redirect to a presigned URL that serves the file's bytes.
4. Open the page of draft `5.0.0`.
   - Expect: no download links.
5. Open project `rel`'s overview page.
   - Expect: each environment with its current version and deployed time; `staging` shows none.

### 15. OpenAPI documents the new routes and events (Must)

1. GET `/api/v1/openapi`.
   - Expect: paths for every release, deployment and environment route with their parameters and responses, and the project event type enum includes `release_published` and `deployment_status_changed`.
