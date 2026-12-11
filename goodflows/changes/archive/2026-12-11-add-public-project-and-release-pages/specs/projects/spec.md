## MODIFIED Requirements

### Requirement: A project belongs to one account
Refs: G1, D9, D10
A project SHALL belong to exactly one account and SHALL have a required `slug` of 1 to 64 UTF-8 bytes matching `[a-z0-9][a-z0-9_-]*`. Slugs MUST be unique within an account. Different accounts MAY use the same slug. A project SHALL have a `default_branch` of 1 to 256 UTF-8 bytes with no control characters, which defaults to `main` and names the project's fallback cache scope: the scope whose string equals it. It is not validated as a Git branch name. A project SHALL have a `visibility` of `private` (default) or `public`, and optional metadata fields `name` (1 to 120 UTF-8 bytes), `description` (1 to 300 UTF-8 bytes), `homepage_url` (`https://` URL of at most 2,048 bytes), `repository_url` (`https://` URL of at most 2,048 bytes), and `install_command` (1 to 512 UTF-8 bytes). When present, `name`, `description`, and `install_command` MUST NOT contain control characters (including newlines) or be whitespace-only; when present, `homepage_url` and `repository_url` MUST use the `https` scheme with a non-empty host and MUST NOT contain userinfo, whitespace, or control characters. A project response MUST include `id`, `slug`, `default_branch`, `visibility`, `name`, `description`, `homepage_url`, `repository_url`, `install_command`, `public_url` (the absolute `/p/:account/:project` URL when `visibility` is `public`, or `null` when `private`), `inserted_at`, and `updated_at` under `data` and MUST NOT include `account_id`.

#### Scenario: Create a project
- **WHEN** a client with a private key posts `{"slug": "goodcases"}`
- **THEN** the API responds `201` with that slug, an id, `default_branch` `main`, `visibility` `private`, `public_url` `null`, and optional metadata fields `null`, stored under the key's account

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
Refs: G1, D10, D15, D25, D29, D30
The API SHALL provide `POST /api/v1/projects`, `GET /api/v1/projects`, `GET /api/v1/projects/:project`, `PATCH /api/v1/projects/:project`, and `DELETE /api/v1/projects/:project`. Each operation MUST be described in the OpenAPI document, including visibility and metadata fields and `public_url`. `POST` SHALL accept `slug` and optional `default_branch`, `visibility`, `name`, `description`, `homepage_url`, `repository_url`, and `install_command`; optional metadata fields MAY be omitted or `null`, while `visibility: null` or an empty string `""` on any optional metadata field MUST respond `422`. `PATCH` MUST accept any subset (including `{}` as a `200` no-op) of `default_branch`, `visibility`, `name`, `description`, `homepage_url`, `repository_url`, and `install_command`; setting an optional metadata field to `null` SHALL clear it, while `visibility: null` or setting an optional metadata field to `""` MUST respond `422`; a body with `slug` or any other key MUST respond `422`, so a project can't be renamed. Creating, updating and deleting MUST require a private key whose membership is owner or admin of the account; a private key of a plain member MUST receive `403` and change nothing. The dashboard's projects page SHALL show each project's visibility and apply the same role rule: every member can list projects, and only owners and admins can create, edit, or delete them. The dashboard SHALL also provide a Project settings page at `/dashboard/accounts/:account_slug/projects/:slug/settings` where owners and admins can edit `default_branch`, toggle visibility, edit public metadata (blank or whitespace-only inputs clear optional fields to `null`), and copy the `/p/:account/:project` URL when public, while plain members see a read-only view of the same settings and cannot submit changes. If Project settings cannot find the project in the current account on load or save, it SHALL redirect to that account's Projects list and display a project-not-found message. Listing and showing MUST accept any valid `sk_` or `pk_` key for the account. Listing MUST return the account's projects ordered by `slug`. A project belonging to another account MUST respond `404`.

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
