## ADDED Requirements

### Requirement: Owners and admins archive and unarchive a project
Refs: D1, D2, D11, D20, D27, D32, D38, D39, G1, G2
The API SHALL provide `POST /api/v1/projects/:project/archive` and `POST /api/v1/projects/:project/unarchive`, each described in the OpenAPI document with its `403`, `404` and `422` answers, and unarchive also with its `503` answer. Archiving an active project SHALL set its `archived_at` to the current time and respond `200` with the project; unarchiving an archived project SHALL set `archived_at` to `null` and respond `200` with the project; each SHALL also set `updated_at`. Archiving an archived project or unarchiving an active project SHALL respond `200` with the project and change nothing, `archived_at` and `updated_at` included. Both MUST require a private key whose membership is owner or admin of the account; a `pk_` key or a plain member's `sk_` key MUST receive `403` and change nothing, and a project of another account MUST respond `404`. Neither SHALL delete or change any recipe, test report, workflow run, change request, verify run, stored change, tag, release, deployment, cache entry, cache key, webhook, review policy or feature index version of the project, or its `visibility` or metadata, and neither SHALL add an event of its own to the project feed; the verdict recompute and merge queue advance that run on unarchive SHALL record their usual events. When the verdict recompute of an unarchive can't be queued, unarchiving SHALL change nothing, leaving the project archived, and SHALL respond `503` with a `retry-after` header and a message naming the project and saying to retry. Projects that existed before this change SHALL start active, with `archived_at` `null`.

### Requirement: An archived project refuses writes
Refs: D4, D8, D9, D15, D16, D17, D24, D29, D30, D33, D34, D40, G1
While a project is archived, every API request that writes to the project or to anything under `/api/v1/projects/:project` SHALL respond `409` with error code `project_archived` and a message saying an owner or admin must unarchive the project first, and SHALL change nothing. This includes `POST /changes/validate`, cache writes made with a `ck_` key, reporting a deployment's status and reporting a merge. Only archive, unarchive, `DELETE /api/v1/projects/:project`, deleting a cache key, deleting a webhook and rotating a webhook secret SHALL be accepted. `GET` routes SHALL keep working, including those that require an `sk_` key. The refusal SHALL come after the request's authentication and its key, role and cache scope checks, so a `pk_` key, a plain member on an owner-or-admin route, or a `ck_` key outside its scope still receives `403`, and it SHALL come before any lookup of a resource under the project and any check of the request body other than the parsing the server does before routing: on those routes a body that does not parse still answers `400` and an unparsed content type `415`, while a route that reads its own body after loading the project answers the archived `409` first. Background work SHALL NOT be refused: sweeps that expire data, merge lease expiry and deliveries of webhooks already queued keep running. A verdict recompute SHALL skip an archived project's change requests, recording no event and moving no stored change, and unarchiving SHALL recompute the verdicts of the project's open change requests. The OpenAPI document SHALL describe the `409` `project_archived` answer.

### Requirement: MCP tools leave archived projects out and refuse their writes
Refs: D4, D5, D6, D8
The MCP `list_projects` tool SHALL list only the account's active projects. The MCP write tools SHALL refuse it with a tool error naming the project as archived and change nothing.

### Requirement: An archived project stays readable
Refs: D6, G3
Every read of an archived project SHALL answer as it would for an active project: `GET /api/v1/projects/:project`, every read route under it, the MCP read tools and every dashboard page of the project.

### Requirement: Deleting ignores whether a project is archived
Refs: D10, D26
`DELETE /api/v1/projects/:project` and the dashboard's delete, offered to owners and admins on each row of the Archived view, SHALL apply the same rule to an archived project as to an active one: `204` when it has none of the content that blocks deletion, and `409` naming the blocker otherwise.

### Requirement: The dashboard lists archived projects apart
Refs: D5, D22, G3
The dashboard Projects page and the breadcrumb project switcher SHALL leave archived projects out. The Projects page SHALL offer an Archived view that lists the account's archived projects, each with a link to its overview. Owners and admins SHALL see Unarchive and Delete buttons on each row of the Archived view, and plain members SHALL see the view without them.

### Requirement: Owners and admins archive from Project settings
Refs: D1, D12, G1
The Project settings page SHALL show owners and admins an Archive button on an active project. It SHALL open a confirmation dialog that says the project will leave the project lists and public pages and refuse writes until it is unarchived, and confirming SHALL archive it. Plain members SHALL NOT see the button.

### Requirement: An archived project's dashboard pages are read-only
Refs: D6, D8, D14
Every dashboard page of an archived project SHALL show a banner saying the project is archived, and SHALL NOT show controls that write to the project. A write event that reaches the server for an archived project, such as from a page opened before the project was archived, SHALL be refused with a flash saying the project is archived, and SHALL change nothing. Pages already open SHALL NOT be required to update when the project is archived.

### Requirement: A refused dashboard delete offers archiving
Refs: D13, D35, G1
When deleting an active project from the Projects page fails because the project still has content, the error SHALL offer to archive it instead to owners and admins, and taking the offer SHALL archive the project. When deleting an archived project from the Archived view fails, the error SHALL make no such offer.

## MODIFIED Requirements

### Requirement: A project belongs to one account
Refs: D3, D18, D20, D31
A project SHALL belong to exactly one account and SHALL have a required `slug` of 1 to 64 UTF-8 bytes matching `[a-z0-9][a-z0-9_-]*`. Slugs MUST be unique within an account. Different accounts MAY use the same slug. A project SHALL have a `default_branch` of 1 to 256 UTF-8 bytes with no control characters, which defaults to `main` and names the project's fallback cache scope: the scope whose string equals it. It is not validated as a Git branch name. A project SHALL have a `visibility` of `private` (default) or `public`, and optional metadata fields `name` (1 to 120 UTF-8 bytes), `description` (1 to 300 UTF-8 bytes), `homepage_url` (`https://` URL of at most 2,048 bytes), `repository_url` (`https://` URL of at most 2,048 bytes), and `install_command` (1 to 512 UTF-8 bytes). When present, `name`, `description`, and `install_command` MUST NOT contain control characters (including newlines) or be whitespace-only; when present, `homepage_url` and `repository_url` MUST use the `https` scheme with a non-empty host and MUST NOT contain userinfo, whitespace, or control characters. A project SHALL have an `archived_at` time while it is archived, and `null` while it is active; a new project is active. A project response MUST include `id`, `slug`, `default_branch`, `visibility`, `name`, `description`, `homepage_url`, `repository_url`, `install_command`, `public_url` (the absolute `/p/:account/:project` URL when `visibility` is `public` and the project is not archived, or `null` otherwise), `archived_at`, `inserted_at`, and `updated_at` under `data` and MUST NOT include `account_id`.

#### Scenario: Create a project
- **WHEN** a client with a private key posts `{"slug": "goodcases"}`
- **THEN** the API responds `201` with that slug, an id, `default_branch` `main`, `visibility` `private`, `public_url` `null`, `archived_at` `null`, and optional metadata fields `null`, stored under the key's account

#### Scenario: Create a project with a default branch
- **WHEN** a client with a private key posts `{"slug": "goodcases", "default_branch": "trunk"}`
- **THEN** the API responds `201` with `default_branch` `trunk`

#### Scenario: Duplicate slug
- **WHEN** the account already has a project with slug `goodcases` and a client creates that slug again
- **THEN** the API responds `422` with an error on `slug` and does not store a second row

#### Scenario: Same slug in another account
- **WHEN** account A has a project `goodcases` and a client authenticated to account B creates `goodcases`
- **THEN** the API responds `201`

#### Scenario: Invalid slug
- **WHEN** a client creates a project whose slug is `GoodCases`, `-app`, `"abc\n"` (a trailing newline), empty, or longer than 64 bytes
- **THEN** the API responds `422` with an error on `slug` and stores nothing

#### Scenario: Invalid default branch
- **WHEN** a client creates a project whose `default_branch` is empty, contains a newline, or is longer than 256 bytes
- **THEN** the API responds `422` with an error on `default_branch` and stores nothing

#### Scenario: Invalid visibility or metadata
- **WHEN** a client creates or updates a project with `visibility` `"unlisted"`, a `homepage_url` using `http://` or containing userinfo (`https://user:pass@example.com`), a multi-line `install_command`, or a whitespace-only `name`
- **THEN** the API responds `422` naming the invalid field and stores no change

### Requirement: Project endpoints
Refs: D5, D21, D31, D37, G3
The API SHALL provide `POST /api/v1/projects`, `GET /api/v1/projects`, `GET /api/v1/projects/:project`, `PATCH /api/v1/projects/:project`, and `DELETE /api/v1/projects/:project`. Each operation MUST be described in the OpenAPI document, including visibility and metadata fields, `public_url`, `archived_at`, and the `archived` filter. `POST` SHALL accept `slug` and optional `default_branch`, `visibility`, `name`, `description`, `homepage_url`, `repository_url`, and `install_command`; optional metadata fields MAY be omitted or `null`, while `visibility: null` or an empty string `""` on any optional metadata field MUST respond `422`. `PATCH` MUST accept any subset (including `{}` as a `200` no-op) of `default_branch`, `visibility`, `name`, `description`, `homepage_url`, `repository_url`, and `install_command`; setting an optional metadata field to `null` SHALL clear it, while `visibility: null` or setting an optional metadata field to `""` MUST respond `422`; a body with `slug` or any other key MUST respond `422`, so a project can't be renamed. Creating, updating and deleting MUST require a private key whose membership is owner or admin of the account; a private key of a plain member MUST receive `403` and change nothing. The dashboard's projects page SHALL show each project's visibility and apply the same role rule: every member can list projects, and only owners and admins can create, edit, or delete them. The dashboard SHALL also provide a Project settings page at `/dashboard/accounts/:account_slug/projects/:slug/settings` where owners and admins can edit `default_branch`, toggle visibility, edit public metadata (blank or whitespace-only inputs clear optional fields to `null`), and copy the `/p/:account/:project` URL when the project is public and not archived, while plain members see a read-only view of the same settings and cannot submit changes. If Project settings cannot find the project in the current account on load or save, it SHALL redirect to that account's Projects list and display a project-not-found message. Listing and showing MUST accept any valid `sk_` or `pk_` key for the account. Listing MUST return the account's active projects ordered by `slug`; with `archived=true` it MUST return only the account's archived projects ordered by `slug`, with `archived=false` it MUST return the active ones, and any other `archived` value MUST respond `422` naming `archived`. A project belonging to another account MUST respond `404`.

#### Scenario: List projects
- **WHEN** a client lists projects
- **THEN** the API responds `200` with that account's projects only, ordered by `slug`, including `visibility`, metadata fields, and `public_url`

#### Scenario: Show a project
- **WHEN** a client shows a project of its account
- **THEN** the API responds `200` with that project's `id`, `slug`, `default_branch`, `visibility`, metadata fields, and `public_url`

#### Scenario: Change the default branch
- **WHEN** a client with a private key patches a project with `{"default_branch": "trunk"}`
- **THEN** the API responds `200` with `default_branch` `trunk`, and later cache lookups fall back to the `trunk` scope

#### Scenario: Rename is refused
- **WHEN** a client patches a project with `{"slug": "renamed"}`
- **THEN** the API responds `422` and the slug is unchanged

#### Scenario: Public key cannot create
- **WHEN** a client with a `pk_` key creates a project
- **THEN** the API responds `403`

#### Scenario: Public key cannot update
- **WHEN** a client with a `pk_` key patches a project
- **THEN** the API responds `403` and the project is unchanged

#### Scenario: Public key cannot delete
- **WHEN** a client with a `pk_` key deletes a project
- **THEN** the API responds `403` and the project remains

#### Scenario: Plain member cannot write
- **WHEN** a client with an `sk_` key of a plain member of the account creates, patches, or deletes a project
- **THEN** the API responds `403` and no project is created, changed, or deleted

#### Scenario: Plain member can list
- **WHEN** a client with an `sk_` key of a plain member lists projects
- **THEN** the API responds `200`

#### Scenario: Public key can list
- **WHEN** a client with a `pk_` key lists projects
- **THEN** the API responds `200`

#### Scenario: Other account's project
- **WHEN** a client shows a slug that exists only on another account
- **THEN** the API responds `404`

#### Scenario: Invalid slug in the path
- **WHEN** a client shows, updates, or deletes a project whose path slug is `GoodCases` or `-app`
- **THEN** the API responds `422` and does not write
