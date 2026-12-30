---
format: qa-scenarios/2
source: intent
change: "add-project-archiving"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Archiving and unarchiving keeps everything the project holds"
    priority: must
    covers:
      - capability: "projects"
        requirement: "Owners and admins archive and unarchive a project"
        implied: true
      - capability: "projects"
        requirement: "A project belongs to one account"
        implied: true
  - id: 2
    name: "Repeating archive or unarchive changes nothing"
    priority: must
    covers:
      - capability: "projects"
        requirement: "Owners and admins archive and unarchive a project"
        implied: true
  - id: 3
    name: "Public keys and plain members cannot archive, unarchive or write"
    priority: must
    covers:
      - capability: "projects"
        requirement: "Owners and admins archive and unarchive a project"
        implied: true
      - capability: "projects"
        requirement: "An archived project refuses writes"
        implied: true
  - id: 4
    name: "Every write to an archived project answers 409 project_archived"
    priority: must
    covers:
      - capability: "projects"
        requirement: "An archived project refuses writes"
        implied: true
  - id: 5
    name: "Cache keys restore but cannot save on an archived project"
    priority: must
    covers:
      - capability: "projects"
        requirement: "An archived project refuses writes"
        implied: true
  - id: 6
    name: "Reads of an archived project keep working"
    priority: must
    covers:
      - capability: "projects"
        requirement: "An archived project stays readable"
        implied: true
  - id: 7
    name: "Project lists leave archived projects out"
    priority: must
    covers:
      - capability: "projects"
        requirement: "Project endpoints"
        implied: true
  - id: 8
    name: "An unreadable archived filter is refused"
    priority: must
    covers:
      - capability: "projects"
        requirement: "Project endpoints"
        implied: true
  - id: 9
    name: "MCP lists only active projects and refuses archived writes"
    priority: must
    covers:
      - capability: "projects"
        requirement: "MCP tools leave archived projects out and refuse their writes"
        implied: true
  - id: 10
    name: "Deleting an archived project follows the delete rule"
    priority: must
    covers:
      - capability: "projects"
        requirement: "Deleting ignores whether a project is archived"
        implied: true
  - id: 11
    name: "An archived project's slug stays taken"
    priority: must
    covers:
      - capability: "projects"
        requirement: "A project belongs to one account"
        implied: true
  - id: 12
    name: "The dashboard lists archived projects in the Archived view"
    priority: must
    covers:
      - capability: "projects"
        requirement: "The dashboard lists archived projects apart"
        implied: true
  - id: 13
    name: "An owner archives from Project settings and unarchives from the Archived view"
    priority: must
    covers:
      - capability: "projects"
        requirement: "Owners and admins archive from Project settings"
        implied: true
  - id: 14
    name: "Plain members see archived projects read-only"
    priority: should
    covers:
      - capability: "projects"
        requirement: "The dashboard lists archived projects apart"
        implied: true
      - capability: "projects"
        requirement: "Owners and admins archive from Project settings"
        implied: true
  - id: 15
    name: "An archived project's pages show a banner and no write controls"
    priority: must
    covers:
      - capability: "projects"
        requirement: "An archived project's dashboard pages are read-only"
        implied: true
  - id: 16
    name: "A write from a page opened before the archive is refused"
    priority: must
    covers:
      - capability: "projects"
        requirement: "An archived project's dashboard pages are read-only"
        implied: true
  - id: 17
    name: "A refused delete offers to archive instead"
    priority: must
    covers:
      - capability: "projects"
        requirement: "A refused dashboard delete offers archiving"
        implied: true
  - id: 18
    name: "An archived public project leaves the public pages until unarchived"
    priority: must
    covers:
      - capability: "public-pages"
        requirement: "Public account page lists public projects"
        implied: true
      - capability: "public-pages"
        requirement: "Uniform 404 privacy and stateless public pipeline"
        implied: true
  - id: 19
    name: "An archived project's merge queue stands still"
    priority: must
    covers:
      - capability: "merge-coordination"
        requirement: "An archived project's merge queue stands still"
        implied: true
      - capability: "projects"
        requirement: "An archived project refuses writes"
        implied: true
  - id: 20
    name: "The OpenAPI document describes archiving"
    priority: should
    covers:
      - capability: "projects"
        requirement: "Owners and admins archive and unarchive a project"
        implied: true
      - capability: "projects"
        requirement: "Project endpoints"
        implied: true
  - id: 21
    name: "A plain member of the account cannot write to an archived project"
    priority: should
    covers:
      - capability: "projects"
        requirement: "An archived project refuses writes"
        implied: true
  - id: 22
    name: "An owner deletes an empty archived project from the Archived view"
    priority: must
    covers:
      - capability: "projects"
        requirement: "Deleting ignores whether a project is archived"
        implied: true
      - capability: "projects"
        requirement: "The dashboard lists archived projects apart"
        implied: true
  - id: 23
    name: "A ready entry keeps its turn across an archive"
    priority: should
    covers:
      - capability: "merge-coordination"
        requirement: "An archived project's merge queue stands still"
        implied: true
  - id: 24
    name: "Credentials can be revoked on an archived project"
    priority: must
    covers:
      - capability: "projects"
        requirement: "An archived project refuses writes"
        implied: true
  - id: 25
    name: "The overview hides the public link of an archived project"
    priority: must
    covers:
      - capability: "project-overview"
        requirement: "The overview links to project settings and the public page"
        implied: true
  - id: 26
    name: "An unarchive whose recompute can't be queued changes nothing"
    priority: should
    covers:
      - capability: "projects"
        requirement: "Owners and admins archive and unarchive a project"
        implied: true
---

# QA: add-project-archiving

Run against the isolated instance the verify-goodflows skill launches, on its freshly seeded database, as the seeded people of Acme Corp (owner `user@example.com`, admin `teammate@example.com`) and with the run's disposable `verify-cli` key. Public keys, and the plain member key of `user@example.com` in Globex Industries, are created in the run's dashboard as the API keys recipe does.

## Scenarios

### 1. Archiving and unarchiving keeps everything the project holds (Must)

1. With the `verify-cli` key, create project `old-app` in Acme Corp with `visibility` `public` and a `name`, then add a recipe, a stored change, a draft release and a tag to it.
   - Expect: each create answers `201`, and showing `old-app` answers `archived_at` `null`.
2. `POST /api/v1/projects/old-app/archive`.
   - Expect: `200` with `archived_at` set to a time, `visibility` still `public`, `public_url` `null`, and a later `updated_at`.
3. Count the project's recipes, stored changes, releases and tags in the database, and read the project feed.
   - Expect: the same counts as before archiving, and no new feed event.
4. `POST /api/v1/projects/old-app/unarchive`.
   - Expect: `200` with `archived_at` `null`, `visibility` `public`, `public_url` set to the `/p` URL again, the same `name`, and the same counts in the database; the feed still has no new event.

### 2. Repeating archive or unarchive changes nothing (Must)

1. Archive `old-app` and note `archived_at`, then archive it again.
   - Expect: the second call answers `200` with the same `archived_at` as the first.
2. Unarchive it twice.
   - Expect: both calls answer `200` with `archived_at` `null`.

### 3. Public keys and plain members cannot archive, unarchive or write (Must)

1. With a `pk_` key of Acme Corp, archive active project `old-app`.
   - Expect: `403`, and showing the project answers `archived_at` `null`.
2. With the plain member `sk_` key of `user@example.com` in Globex Industries, archive and then unarchive `globex-api`.
   - Expect: both answer `403`, and `globex-api` still answers `archived_at` `null`.
3. Archive `old-app` with the `verify-cli` key, then with the Acme `pk_` key unarchive it, patch its `name` and create a recipe.
   - Expect: every one of those calls answers `403`, not `409`, and the project is still archived with its `name` unchanged and no new recipe.
4. With the Globex Industries key, archive `old-app`.
   - Expect: `404`.

### 4. Every write to an archived project answers 409 project_archived (Must)

1. Archive `old-app` with the `verify-cli` key.
   - Expect: `200`.
2. With the `verify-cli` key, `PATCH` the project, create a recipe, delete its recipe, upload a test report, push a new version of its stored change, validate a change with `POST /changes/validate`, delete its stored change, create a tag, delete its release, upload specs, register a webhook, start a deployment, and report the status of a deployment started before the archive.
   - Expect: each answers `409` with error code `project_archived` and a message naming the project and saying an owner or admin must unarchive it.
3. Count the project's rows in the database again.
   - Expect: nothing was added, changed or deleted.
4. Unarchive `old-app` and create a recipe.
   - Expect: `201`.

### 5. Cache keys restore but cannot save on an archived project (Must)

1. While `old-app` is active, create a cache key for it, then with that `ck_` key reserve, upload and commit an entry.
   - Expect: the commit succeeds.
2. Archive `old-app` and look the entry up with the `ck_` key.
   - Expect: the lookup finds the entry, as it did before archiving.
3. With the `ck_` key, reserve a new entry; with the `verify-cli` key, delete the existing entry.
   - Expect: both answer `409` with error code `project_archived`, and the existing entry is still found by a lookup.

### 6. Reads of an archived project keep working (Must)

1. Archive `old-app`, then show it with the `verify-cli` key and with a `pk_` key, and read its recipes, stored changes and releases.
   - Expect: each answers `200` with the same data as before archiving.
2. With the `verify-cli` key, read a change request's review packet, the cache entry list and the cache keys.
   - Expect: each answers `200`, not `409`.
3. Open the project's overview, Changes and Releases pages in the dashboard as the owner.
   - Expect: each page loads with the project's data, not a not-found redirect.

### 7. Project lists leave archived projects out (Must)

1. Create projects `alpha` and `beta` in Acme Corp and archive `beta`.
   - Expect: `200` for the archive.
2. List projects with the `verify-cli` key, then with `?archived=true`, then with `?archived=false`.
   - Expect: the first and third lists hold `alpha` and not `beta`, and the second holds `beta` and not `alpha`.
3. Open the `alpha` overview in the dashboard and open the breadcrumb project switcher.
   - Expect: the switcher lists `alpha` and not `beta`.

### 8. An unreadable archived filter is refused (Must)

1. List projects with `?archived=yes`.
   - Expect: `422` with an error naming `archived`.

### 9. MCP lists only active projects and refuses archived writes (Must)

The verify skill has no MCP recipe yet. An agent drives this one without a person: it signs in as the owner in the run's browser, approves the MCP OAuth consent for Acme Corp with both scopes, and calls the account's MCP endpoint over HTTP with the token it receives.

1. With `alpha` active and `beta` archived, call `list_projects`.
   - Expect: the result lists `alpha` and not `beta`.
2. Call `list_change_requests` for `beta`.
   - Expect: a normal result, not a tool error.
3. Call `close_change_request` for a change request of `beta`.
   - Expect: a tool error naming `beta` as archived, and the change request's state in the database is unchanged.

### 10. Deleting an archived project follows the delete rule (Must)

1. Archive `old-app`, which still has a recipe, and delete it with the `verify-cli` key.
   - Expect: `409` naming the recipe blocker, and the project is still there and still archived.
2. Create project `empty-app`, archive it, and delete it.
   - Expect: `204`, and a later show of `empty-app` answers `404`.

### 11. An archived project's slug stays taken (Must)

1. Archive `old-app`, then create a project with slug `old-app` in Acme Corp.
   - Expect: `422` with an error on `slug`, and the database holds one `old-app` row, still archived.

### 12. The dashboard lists archived projects in the Archived view (Must)

1. As the owner, archive `beta` and open the Acme Corp Projects page.
   - Expect: `alpha` is listed and `beta` is not.
2. Open the Archived view.
   - Expect: `beta` is listed with a link to its overview and Unarchive and Delete buttons, and `alpha` is not listed.

### 13. An owner archives from Project settings and unarchives from the Archived view (Must)

1. As the owner, open `alpha`'s Project settings and press Archive.
   - Expect: a confirmation dialog says the project will leave the project lists and public pages and refuse writes until it is unarchived.
2. Confirm.
   - Expect: showing `alpha` through the API answers a non-null `archived_at`, and the Projects page no longer lists it.
3. Open the Archived view and press Unarchive on `alpha`.
   - Expect: the API answers `archived_at` `null`, and `alpha` is back on the Projects page and in the breadcrumb switcher.
4. Open a Projects page row's actions.
   - Expect: the row offers Edit and Delete and no Archive.

### 14. Plain members see archived projects read-only (Should)

A person must set this up: the verify run seeds no plain member of Acme Corp, and Globex Industries has no owner or admin to archive its project. It becomes a Must once the verify skill seeds a plain member of Acme Corp.

1. As a plain member of Acme Corp, open the Archived view with `beta` archived.
   - Expect: `beta` is listed and no Unarchive button is shown.
2. Open `alpha`'s Project settings.
   - Expect: no Archive button is shown.

### 15. An archived project's pages show a banner and no write controls (Must)

1. As the owner, archive `old-app` and open its overview, Changes board, Releases page and Project settings.
   - Expect: each page shows a banner saying the project is archived.
2. Look for the controls that write: New change and the board's moves, the tags page's create and delete, a change request page's answer controls, and the settings form's Save.
   - Expect: none of them is shown.

### 16. A write from a page opened before the archive is refused (Must)

1. As the owner, open `old-app`'s Changes board while it is active.
   - Expect: the New change control is shown.
2. As the teammate, archive `old-app` through the API.
   - Expect: `200`.
3. On the owner's open page, create a new change.
   - Expect: a flash says the project is archived, and the database holds no new change for `old-app`.

### 17. A refused delete offers to archive instead (Must)

1. As the owner, delete active project `old-app`, which has a recipe, from the Projects page.
   - Expect: the error names what blocks deletion and offers to archive the project instead.
2. Take the offer.
   - Expect: the API shows `old-app` with a non-null `archived_at`, and the Projects page no longer lists it.

### 18. An archived public project leaves the public pages until unarchived (Must)

1. With public project `old-app` holding a published release, request `/p/acme-corp`, `/p/acme-corp/old-app`, its releases list, its Atom feed and a file download, anonymously.
   - Expect: the account page lists `old-app`, and the other routes answer as public pages do.
2. Archive `old-app` and request the same URLs again, and `/p/acme-corp` as JSON.
   - Expect: the account page answers `200` without `old-app` and the JSON `projects` list does not hold it; every other route answers the same `404` body and headers as a private project's.
3. Unarchive `old-app` and request the same URLs again.
   - Expect: the answers match step 1.

### 19. An archived project's merge queue stands still (Must)

1. In `old-app`, set a short lease TTL in the review policy, make change requests `1` and `2` mergeable, take the merge lease for `1`, and join the merge queue with `2`.
   - Expect: `GET /api/v1/projects/old-app/merge-queue` lists `2` in the queue.
2. Archive `old-app`, then heartbeat the lease for `1`.
   - Expect: the heartbeat answers `409` with error code `project_archived`.
3. Wait past the lease TTL and the next 30-second expiry sweep, then read the lease, the queue and the project feed.
   - Expect: the lease is expired with one `lease_expired` event, the queue lists `2` in the same position and state as in step 1, and the feed has no `merge_queue_ready` or `merge_queue_removed` event for `2`.
4. Unarchive `old-app` and wait for the next sweep.
   - Expect: `2` is promoted and a `merge_queue_ready` event is recorded for it.

### 23. A ready entry keeps its turn across an archive (Should)

1. In `old-app`, let a lease expire so queued change request `2` is promoted to `ready`, then archive the project at once.
   - Expect: the queue shows `2` as `ready`.
2. Wait past the claim window, then read the queue and the feed.
   - Expect: `2` is still in the queue and no `merge_queue_removed` event is recorded.
3. Unarchive `old-app` and read the queue.
   - Expect: `2` is `ready` with a claim window starting at the unarchive, and it can take the lease.

### 20. The OpenAPI document describes archiving (Should)

1. Read the OpenAPI document at `/api/v1/openapi`.
   - Expect: it describes `POST /api/v1/projects/{project}/archive` and `/unarchive`, `archived_at` on the project schema, the `archived` list filter and the `409` `project_archived` answer on project write routes.

### 21. A plain member of the account cannot write to an archived project (Should)

A person must set this up: the verify run seeds no plain member of Acme Corp. It becomes a Must once the verify skill seeds one.

1. Archive `old-app`, then with a plain member's `sk_` key of Acme Corp, unarchive it.
   - Expect: `403`, not `409`, and the project is still archived.
2. With the same key, create a recipe.
   - Expect: `409` with error code `project_archived`, since recipe writes have no owner-or-admin rule, and no recipe is stored.

### 22. An owner deletes an empty archived project from the Archived view (Must)

1. As the owner, create project `empty-app` with the API, archive it, and open the Projects page's Archived view.
   - Expect: the `empty-app` row shows Unarchive and Delete.
2. Press Delete and confirm.
   - Expect: `empty-app` leaves the Archived view, and showing it through the API answers `404`.
3. Archive `old-app`, which has a recipe, and press Delete on its row in the Archived view, then confirm.
   - Expect: the error names the recipe blocker, and `old-app` is still listed in the Archived view.

### 24. Credentials can be revoked on an archived project (Must)

1. While `old-app` is active, create a cache key and register a webhook, then archive the project.
   - Expect: `200` for the archive.
2. Rotate the webhook's secret with the `verify-cli` key.
   - Expect: `200` with a new `signing_secret`.
3. Delete the webhook and the cache key.
   - Expect: both succeed, the webhook list no longer holds the webhook, and the deleted `ck_` key gets `401` on its next cache lookup.
4. Show `old-app`.
   - Expect: `archived_at` is still set.


### 25. The overview hides the public link of an archived project (Must)

1. As the owner, open the overview of public project `old-app` while it is active.
   - Expect: the overview shows the Public indicator and a link to `/p/acme-corp/old-app`.
2. Archive `old-app` and open its overview again.
   - Expect: the overview shows no link to `/p/acme-corp/old-app`.
3. Unarchive `old-app` and open its overview again.
   - Expect: the link to `/p/acme-corp/old-app` is back.

### 26. An unarchive whose recompute can't be queued changes nothing (Should)

A person or a test harness must make the job queue refuse work: the verify skill has no way to make queueing fail on its isolated server.

1. Archive `old-app`, make the background job queue refuse new jobs, and unarchive `old-app`.
   - Expect: `503` with a `retry-after` header and a message naming `old-app`, and showing it still answers a non-null `archived_at`.
2. Let the queue accept jobs again and unarchive `old-app`.
   - Expect: `200` with `archived_at` `null`.
