---
format: goodflows-change/1
id: add-releases-and-deployments
status: archived
size: project
door: one_way
capabilities: [releases, deployments, project-events, projects]
depends_on: []
goals:
  - {id: G1, text: "A project stores versioned releases (version, commit, Markdown notes, files) in GoodFlows instead of GitHub Releases, and anyone with a key of the account lists them and downloads their files"}
  - {id: G2, text: "A deploy script records each deployment of a release to a named environment and whether it succeeded, so GoodFlows shows what each environment runs, instead of GitHub Deployments"}
  - {id: G3, text: "Members see releases, their files and each environment's current release in the dashboard"}
non_goals:
  - {id: N1, text: "Public, unauthenticated download links"}
  - {id: N2, text: "Files over 5 GiB (multipart upload)"}
  - {id: N3, text: "Editing a published release"}
  - {id: N4, text: "Prerelease flags, a latest pointer, and notes generated from change requests"}
  - {id: N5, text: "Links from a release to workflow runs, verify runs or change requests"}
  - {id: N6, text: "Deployment approvals, protection rules, or GoodFlows running the deploy"}
  - {id: N7, text: "Deployments of a bare commit without a release"}
  - {id: N8, text: "Retention of published releases"}
  - {id: N9, text: "goodflows CLI commands and MCP tools"}
  - {id: N10, text: "Importing GitHub Releases or Deployments"}
  - {id: N11, text: "Creating, publishing or deleting releases from the dashboard"}
anti_goals:
  - {id: A1, text: "A published release whose files are missing from the bucket or differ from their declared size and SHA-256"}
  - {id: A2, text: "A presigned URL in a log, a rendered page, or a response to a key that may not read the release"}
  - {id: A3, text: "An environment shown as running a release whose deployment did not succeed"}
links:
  threads: ["https://ampcode.com/threads/T-078dfc63-0ad1-4fef-8add-8546663f9ab7"]
decisions:
  - id: D1
    question: How do release files reach storage?
    answer: "The client declares each file (name, size, SHA-256, content type) when it creates a draft release, uploads each one by presigned PUT to the existing object store bucket, then publishes. Publish checks every object's size and SHA-256 and refuses with 422 naming the files that are missing or differ, leaving the release a draft."
    by: user
    why: "Accepted recommendation: tbrewer approved the plan as written in this thread. It is the verify run upload flow the server already has."
    rejected: [upload through the app server]
  - id: D2
    question: Who may read and write releases and deployments?
    answer: "Private (sk_) keys create, publish and delete releases and record deployments. Any key of the account (sk_ or pk_) lists and shows them and downloads files. Cache keys get 403. Dashboard pages need a signed-in member of the account."
    by: user
    why: "Accepted recommendation: tbrewer approved the plan as written in this thread."
    rejected: [new key types or scopes]
  - id: D3
    question: Do releases get public, unauthenticated download links?
    answer: "No. Every download needs a key of the account or a signed-in member."
    by: user
    why: "Accepted recommendation: tbrewer approved the plan as written, which left public links out."
    rejected: [a per-release public switch]
  - id: D4
    question: How large may a release file be?
    answer: "1 byte to 5 GiB (5,368,709,120 bytes), the store's single PUT limit; at most 100 files per release."
    by: user
    why: "Accepted recommendation: tbrewer approved the plan as written, which kept multipart upload out."
    rejected: [multipart upload in the first slice]
  - id: D5
    question: What may a deployment name?
    answer: "Only a published release of the project, by version."
    by: user
    why: "Accepted recommendation: tbrewer approved the plan as written."
    rejected: [a bare commit]
  - id: D6
    question: What does a deployment record?
    answer: "A release, a named environment, an optional URL, and a status that starts in_progress and is set once to succeeded or failed. An environment's current release is its latest succeeded deployment."
    by: user
    why: "Accepted recommendation: tbrewer approved the plan as written in this thread."
    rejected: [deployment approvals or protection rules]
  - id: D7
    question: Which project events do releases and deployments record?
    answer: "release_published when a release is published, and deployment_status_changed when a deployment starts and when it finishes. Both have number null, so webhooks receive them like any other event."
    by: user
    why: "Accepted recommendation: tbrewer approved the plan as written in this thread."
    rejected: []
  - id: D8
    question: What is a valid release version, commit and file name?
    answer: "version is 1 to 128 bytes matching [A-Za-z0-9][A-Za-z0-9._+-]*, unique per project and case-sensitive. commit is 40 or 64 lowercase hex characters. A file name is 1 to 255 bytes matching [A-Za-z0-9][A-Za-z0-9._+-]*, unique per release. content_type is a type/subtype media type of at most 255 bytes. notes is optional Markdown of at most 102,400 bytes, an empty string when absent."
    by: agent
    why: "A version and a file name appear in URL paths, so they keep to characters that need no escaping; the media type and digest rules match stored change artifacts."
    rejected: [free-form versions]
  - id: D9
    question: What does creating a version that already exists do?
    answer: "When the stored release has the same commit, notes and files, create returns it with 200: a draft with fresh upload URLs for every file, a published release with no uploads. A different body is 409. A draft past its expiry is deleted and the version created again (201)."
    by: agent
    why: "A release script that retries after a network failure must not fail, and a different release must never replace one under the same version."
    rejected: [always 409 on an existing version]
  - id: D10
    question: What happens to drafts nobody publishes?
    answer: "A draft expires 24 hours after it was created. The existing sweep deletes expired drafts and queues their objects for deletion; publish and every read treat an expired draft as not found."
    by: agent
    why: "Matches uploading verify runs, which expire and are swept the same way."
    rejected: [keep drafts forever]
  - id: D11
    question: Who can see a draft?
    answer: "Lists and shows include drafts with status draft, and a status filter selects either. Downloading a draft's file is 404."
    by: agent
    why: "The release script needs to see its own draft; a file is only served once publish has checked it."
    rejected: [hide drafts from reads]
  - id: D12
    question: What does deleting a release do?
    answer: "An sk_ key deletes a draft or published release (204) and its file objects are queued for the existing object sweep. A release that any deployment names is 409 and stays. No event is recorded."
    by: agent
    why: "Deployment history must keep pointing at a real release."
    rejected: [cascade deployments]
  - id: D13
    question: How does a deployment finish?
    answer: "POST .../deployments/:id/status with status succeeded or failed sets it and finished_at once. Sending the status it already has returns it again with 200 and records no event; any other change from a finished status is 409."
    by: agent
    why: "A deploy script that retries its last call must not fail, and a finished deployment's outcome must not flip."
    rejected: [allow any transition]
  - id: D14
    question: What do the event payloads carry?
    answer: "release_published: version, commit, file_count. deployment_status_changed: deployment_id, version, environment, from (null when it starts), to."
    by: agent
    why: "Enough for a webhook receiver to act without another API call."
    rejected: []
  - id: D15
    question: Does an environment with no successful deployment appear in GET /environments?
    answer: "Yes. Every environment the project has any deployment for is listed, sorted by name, with current null until a deployment there succeeds."
    by: agent
    why: "A failed first deployment is still something people need to see."
    rejected: [list only environments with a success]
  - id: D16
    question: What is a deployment's environment and url?
    answer: "environment follows the workflow run name rule (1 to 64 UTF-8 bytes, no control characters, not only whitespace). url is optional, an http or https URL of at most 2,048 bytes."
    by: agent
    why: "Reuses the name rule workflow runs already apply to environment."
    rejected: []
  - id: D17
    question: Does a release or deployment block deleting its project?
    answer: "Yes. Deleting a project with any release or deployment is 409, like stored runs and change requests."
    by: user
    why: "Accepted recommendation: tbrewer approved the plan as written in this thread."
    rejected: []
  - id: D18
    question: Which succeeded deployment is an environment's latest, and so its current release?
    answer: "The succeeded deployment there that finished last (latest finished_at, ties broken by the larger id), not the one that started last."
    by: user
    why: "Accepted recommendation: tbrewer answered \"Yes to 1-7\" in this thread. Found while building: two deployments to one environment can overlap, and the spec said only \"latest\". The one that finished last is what the environment runs, and its finished_at is the deployed_at the response already reports."
    rejected: [latest started_at]
  - id: D19
    question: What is an empty project in the "Delete an empty project" scenario?
    answer: "A project with no recipes, test reports, workflow runs, change requests, verify runs, stored changes, releases, or deployments."
    by: agent
    why: "Found while building: the scenario still defined empty without releases and deployments, which the requirement text (D17) now lists as blockers, so its WHEN line now names them too."
    rejected: []
  - id: D20
    question: Does the durable project-events spec list the two new event types?
    answer: "Yes. Events have a fixed shape lists release_published and deployment_status_changed among the types and the events with number null, and Each event type carries its change gives each one's data."
    by: user
    why: "Accepted recommendation: tbrewer answered \"Yes to 1-7\" in this thread. Without it the durable spec would forbid types the server sends."
    rejected: []
  - id: D21
    question: Does a release report its expiry?
    answer: "Create, publish and show report expires_at, null once the release is published."
    by: user
    why: "Accepted recommendation: tbrewer answered \"Yes to 1-7\" in this thread. A release script can see how long it has to finish uploading."
    rejected: [drop the field]
  - id: D22
    question: What does publish answer when the store is unreachable?
    answer: "503 with retry-after, as verify run commits do."
    by: user
    why: "Accepted recommendation: tbrewer answered \"Yes to 1-7\" in this thread."
    rejected: []
  - id: D23
    question: What does a malformed list filter return?
    answer: "422 on that parameter, naming the accepted values, rather than an empty list."
    by: user
    why: "Accepted recommendation: tbrewer answered \"Yes to 1-7\" in this thread. A typo in a filter should not look like an empty project."
    rejected: [an empty list]
left_to_builder:
  - "Wording of every error a person reads, as long as each names the field or state at fault and what to do next"
  - "How each requirement is tested, as long as breaking the behavior of any Must scenario fails an automated test"
  - "Table, module, controller and LiveView names and layout"
  - "Paging: newest first with an opaque keyset cursor, limit 1 to 200, default 50, matching the other project lists"
  - "Dashboard layout and navigation, as long as the release page shows rendered notes, a file table with size and SHA-256 and a download link per file of a published release, and the project page shows each environment's current version"
  - "How a duplicate create of the same version racing another is resolved, as long as one release exists afterwards and the loser gets 200 for the same body or 409 for a different one"
  - "Upload and download URL lifetimes, reusing the cache upload and download TTL settings"
---

## Why

Tim wants goodflows_web to replace GitHub Releases and GitHub Deployments. Teams use GitHub for two things at release time: somewhere to keep versioned binaries with notes, and a record of what runs in each environment. This change is the smallest slice that does both through the API, with read-only dashboard pages.

## Context

Projects already hold workflow runs, verify runs, change requests and stored changes. Verify runs and stored changes upload files the same way this change will: the client declares each file, the server hands back presigned PUT URLs on the S3-compatible bucket behind caches (`GoodFlows.Caches.ObjectStore`), and a commit step HEADs each object to check its size and SHA-256. Deleting a row queues its object in `cache_object_deletions`, which `GoodFlows.Caches.Sweep` empties, and `GoodFlows.Caches.SweepJob` already runs the verify run and stored change sweeps.

API routes under `/api/v1/projects/:project` resolve the project with `:load_project`; writes go through `:api_write` (sk_ keys only). Project events go through `GoodFlows.ProjectEvents.record/5`, which also fills the webhook outbox. The dashboard's project pages live under `/dashboard/accounts/:account_slug/projects/:slug`, and `GoodFlowsWeb.VerifyRunArtifactController` already redirects a member to a presigned download.

## Approaches

Files could stream through the app server, which needs no bucket but puts multi-gigabyte bodies on the web nodes and duplicates the upload code. Presigned uploads to the bucket reuse what verify runs and stored changes already do, so this change picks them. Deployments could be a status field on the release, but a release goes to several environments over time, so each deployment is its own row pointing at a release.
