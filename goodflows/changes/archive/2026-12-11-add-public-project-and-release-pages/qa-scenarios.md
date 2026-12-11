---
format: qa-scenarios/2
source: intent
change: "add-public-project-and-release-pages"
specs: "95e18eba7977b8802dad091c5028fd32eb3e7277"
review: null
scenarios:
  - id: 1
    name: "Project visibility and metadata API lifecycle and OpenAPI"
    priority: must
    covers:
      - capability: "projects"
        requirement: "A project belongs to one account"
        implied: true
      - capability: "projects"
        requirement: "Project endpoints"
        implied: true
  - id: 2
    name: "Dashboard project settings, overview links, and member read-only view"
    priority: must
    covers:
      - capability: "projects"
        requirement: "Project endpoints"
        implied: true
      - capability: "project-overview"
        requirement: "The overview links to project settings and the public page"
        implied: true
  - id: 3
    name: "Release version latest is rejected case-insensitively"
    priority: must
    covers:
      - capability: "releases"
        requirement: "Create a draft release"
        implied: true
  - id: 4
    name: "Public account page lists public projects and empty state"
    priority: must
    covers:
      - capability: "public-pages"
        requirement: "Public account page lists public projects"
        implied: true
      - capability: "public-pages"
        requirement: "Uniform 404 privacy and stateless public pipeline"
        implied: true
  - id: 5
    name: "Public project page, releases list, detail, and latest route across formats"
    priority: must
    covers:
      - capability: "public-pages"
        requirement: "Public project page shows metadata and published releases"
        implied: true
      - capability: "public-pages"
        requirement: "Public releases list and detail"
        implied: true
      - capability: "public-pages"
        requirement: "Public latest release route"
        implied: true
  - id: 6
    name: "Public Atom feed of published releases"
    priority: must
    covers:
      - capability: "public-pages"
        requirement: "Public Atom feed of published releases"
        implied: true
  - id: 7
    name: "Content negotiation, discovery headers, and error codes on public pages"
    priority: must
    covers:
      - capability: "public-pages"
        requirement: "Content negotiation and discovery on public pages"
        implied: true
  - id: 8
    name: "Public file downloads, presigned URL secrecy, and per-IP rate limiting"
    priority: must
    covers:
      - capability: "public-pages"
        requirement: "Public file downloads redirect to presigned GETs and are rate limited"
        implied: true
  - id: 9
    name: "Uniform 404 privacy, no deployments exposed, and stateless public requests"
    priority: must
    covers:
      - capability: "public-pages"
        requirement: "Uniform 404 privacy and stateless public pipeline"
        implied: true
      - capability: "public-pages"
        requirement: "Public releases list and detail"
        implied: true
---

# QA: add-public-project-and-release-pages

Run against an instance launched by the `verify-goodflows` skill (which starts its own local S3-compatible object store automatically). Use the seeded owner `user@example.com` (owner of `acme-corp`, plain member of `globex-industries`), admin `teammate@example.com` (admin of `acme-corp`), and the run's `verify-cli` private key (`sk_` for `acme-corp`).

## Scenarios

### 1. Project visibility and metadata API lifecycle and OpenAPI (Must)

1. With the `verify-cli` key (`sk_`), POST `/api/v1/projects` with `{"slug": "pub-cli", "visibility": "public", "name": "Pub CLI", "description": "Command line tool", "homepage_url": "https://example.com/pub-cli", "repository_url": "https://git.example.com/acme/pub-cli", "install_command": "curl -fsSL https://example.com/install.sh | sh"}`.
   - Expect: 201 with all submitted metadata fields, `visibility` `"public"`, `public_url` an absolute URL ending in `/p/acme-corp/pub-cli`, and no `account_id`.
2. POST `/api/v1/projects` with `{"slug": "priv-app"}`.
   - Expect: 201 with `visibility` `"private"`, `public_url` `null`, and `name`, `description`, `homepage_url`, `repository_url`, `install_command` all `null`.
3. PATCH `/api/v1/projects/pub-cli` with `{"description": "Updated tool", "homepage_url": null}`.
   - Expect: 200 with `description` `"Updated tool"`, `homepage_url` `null`, and `visibility` still `"public"`.
4. PATCH `/api/v1/projects/pub-cli` with `{"description": ""}`, then `{"homepage_url": "http://example.com"}`, then `{"repository_url": "https://user:pass@example.com/repo"}`, then `{"install_command": "echo a\necho b"}`, then `{"visibility": "unlisted"}`, then `{"slug": "renamed"}`.
   - Expect: 422 on each request naming the rejected field, and GET `/api/v1/projects/pub-cli` still shows `description` `"Updated tool"`.
5. GET `/api/v1/projects` and GET `/api/v1/openapi`.
   - Expect: project list includes `visibility`, metadata fields, and `public_url`; OpenAPI document describes `visibility`, the five metadata fields, and `public_url` on project schemas and `PATCH /api/v1/projects/{project}`.

### 2. Dashboard project settings, overview links, and member read-only view (Must)

1. Sign in as `user@example.com` (owner of `acme-corp`) and open `/dashboard/accounts/acme-corp/projects`.
   - Expect: the projects table shows a visibility column with `pub-cli` as public and `priv-app` as private.
2. Open `/dashboard/accounts/acme-corp/projects/pub-cli`.
   - Expect: the project overview header links to Settings and shows a Public indicator with a link to `/p/acme-corp/pub-cli`.
3. Open `/dashboard/accounts/acme-corp/projects/priv-app` and then follow its Settings link to `/dashboard/accounts/acme-corp/projects/priv-app/settings`.
   - Expect: the private project overview does not link to `/p/acme-corp/priv-app`; the Settings page allows editing visibility and metadata.
4. On `priv-app`'s Settings page, switch visibility to public, set `name` to `Private Turned Public`, and save; reload the page, then clear `name` to blank and switch visibility back to private and save.
   - Expect: after the first save and reload, the copyable `/p/acme-corp/priv-app` URL is shown and `GET /api/v1/projects/priv-app` returns `visibility` `"public"` and `name` `"Private Turned Public"`; after the second save, `GET /api/v1/projects/priv-app` returns `visibility` `"private"`, `name` `null`, and `public_url` `null`.
5. Open `/dashboard/accounts/globex-industries/projects/globex-api/settings` as `user@example.com` (a plain member of `globex-industries`).
   - Expect: the page renders read-only with no save button or editable controls, and the project remains private.

### 3. Release version latest is rejected case-insensitively (Must)

1. With the `verify-cli` key, POST `/api/v1/projects/pub-cli/releases` with `version` `"latest"`, a valid 40-hex `commit`, and `files: []`.
   - Expect: 422 with an error on `version`.
2. Repeat with `version` `"LATEST"` and `"Latest"`.
   - Expect: 422 with an error on `version` for both, and no release row is stored.

### 4. Public account page lists public projects and empty state (Must)

1. Without cookies or API keys, GET `/p/acme-corp` with `Accept: text/html`, `Accept: application/json`, and `Accept: text/markdown`.
   - Expect: 200 in each format listing `pub-cli` and not `priv-app`; `Cache-Control: no-cache` and `Vary: Accept` are set; JSON wraps the payload in `{"data": ...}` and omits `id`, `account_id`, and `default_branch`; Markdown begins with YAML front matter (`type`, `account`, `canonical_url`, `json_url`).
2. Without cookies or API keys, GET `/p/globex-industries` in HTML, JSON, and Markdown (an active account whose only project `globex-api` is private).
   - Expect: 200 with an empty state in HTML, `projects: []` in JSON, and an empty project list in Markdown, with no mention of `globex-api` or any count of private projects.

### 5. Public project page, releases list, detail, and latest route across formats (Must)

1. With the `verify-cli` key, create and publish release `1.0.0` of `pub-cli` with notes `"## First\n\n<script>alert(1)</script>\n\n[site](https://example.com) [bad](javascript:alert(1))"` and one uploaded 64-byte file `pub-cli-1.0.0.tar.gz`, then create and publish release `1.1.0` with notes `"## Second"` and one uploaded 64-byte file `pub-cli-1.1.0.tar.gz`, and create an unpublished draft `1.2.0-draft` with one uploaded 64-byte file `draft.bin`. Also record a succeeded deployment of `1.1.0` to `production`.
   - Expect: `1.0.0` and `1.1.0` are `published`, `1.2.0-draft` stays `draft` with `draft.bin` uploaded, and the deployment is recorded in the private API.
2. Without auth, GET `/p/acme-corp/pub-cli` in HTML, JSON (`?format=json`), and Markdown (`?format=md`).
   - Expect: 200 in all three formats showing `Pub CLI`, description, repository URL, install command, latest release `1.1.0` with `pub-cli-1.1.0.tar.gz` and its `/p/acme-corp/pub-cli/releases/1.1.0/files/pub-cli-1.1.0.tar.gz` download URL, recent published releases (`1.1.0` before `1.0.0`), and neither `1.2.0-draft` nor `production` nor any presigned S3 URL.
3. Without auth, GET `/p/acme-corp/pub-cli/releases?format=json&limit=1`, then fetch the returned `next_cursor`, and then GET `/p/acme-corp/pub-cli/releases?format=json&limit=0` and `?format=json&cursor=bogus`.
   - Expect: page 1 returns only `1.1.0` with a non-null `next_cursor`; page 2 returns only `1.0.0` with `next_cursor: null`; `limit=0` and `cursor=bogus` each return 422.
4. Without auth, GET `/p/acme-corp/pub-cli/releases/1.0.0` in HTML, Markdown, and JSON.
   - Expect: HTML renders `First` as a heading, strips `<script>` and `javascript:` links, and shows `pub-cli-1.0.0.tar.gz` with size, `sha256`, and `/p/.../files/pub-cli-1.0.0.tar.gz` link; Markdown has YAML front matter (`type`, `account`, `project`, `version`, `commit`, `published_at`, `canonical_url`, `json_url`), raw notes, and a file table with absolute download URL; JSON wraps the release in `{"data": ...}` with no `status`, `expires_at`, or deployments.
5. Without auth, GET `/p/acme-corp/pub-cli/releases/latest` with `Accept: text/html` (without following redirects), then with `Accept: text/markdown`, and then with `Accept: application/json`.
   - Expect: HTML returns 302 with `Location` `/p/acme-corp/pub-cli/releases/1.1.0`; Markdown and JSON each return 200 directly with `1.1.0`'s payload and `Content-Location` ending in `/p/acme-corp/pub-cli/releases/1.1.0`.

### 6. Public Atom feed of published releases (Must)

1. Without auth, GET `/p/acme-corp/pub-cli/releases.atom` and `/p/acme-corp/pub-cli/releases.atom?format=json`.
   - Expect: both return 200 with `Content-Type: application/atom+xml; charset=utf-8` and `Cache-Control: no-cache`; the XML parses as valid Atom 1.0 with entries for `1.1.0` then `1.0.0` (and not `1.2.0-draft`), sanitized HTML notes without `<script>` or `javascript:`, `<link rel="enclosure">` pointing to `/p/acme-corp/pub-cli/releases/<version>/files/<name>` with file length and content type, and no presigned URLs or deployments.

### 7. Content negotiation, discovery headers, and error codes on public pages (Must)

1. Without auth, GET `/p/acme-corp/pub-cli` with no `Accept` header and with `Accept: */*`.
   - Expect: 200 with `text/html`, `Vary: Accept`, HTTP `Link` headers for Markdown, JSON, and Atom, `<link rel="alternate">` tags in `<head>` for Markdown, JSON, and Atom, and footer links to Markdown, JSON, and Atom.
2. GET `/p/acme-corp/pub-cli?format=md` and `/p/acme-corp/pub-cli?format=markdown` with `Accept: text/html`.
   - Expect: 200 with `text/markdown; charset=utf-8` and `Vary: Accept` on both, proving `?format=` overrides `Accept`.
3. GET `/p/acme-corp/pub-cli?format=xml`.
   - Expect: 400.
4. GET `/p/acme-corp/pub-cli` with `Accept: image/png` and no `?format=`.
   - Expect: 406.

### 8. Public file downloads, presigned URL secrecy, and per-IP rate limiting (Must)

1. Without auth, GET `/p/acme-corp/pub-cli/releases/1.0.0/files/pub-cli-1.0.0.tar.gz` without following redirects, then follow its `Location`.
   - Expect: 302 with `Cache-Control: no-store` and a presigned S3 `Location` whose fetched bytes match the uploaded file's SHA-256.
2. Without auth, GET `/p/acme-corp/pub-cli/releases/latest/files/pub-cli-1.1.0.tar.gz` without following redirects, then follow its `Location`.
   - Expect: 302 with `Cache-Control: no-store` and a presigned S3 `Location` whose fetched bytes match `1.1.0`'s uploaded file SHA-256.
3. Inspect `server.log` for the presigned URL query parameters (`X-Amz-Signature`).
   - Expect: no presigned download URL appears in `server.log`.
4. Send 61 requests to `/p/acme-corp/pub-cli/releases/1.0.0/files/pub-cli-1.0.0.tar.gz` with header `X-Forwarded-For: 203.0.113.10` (from trusted loopback).
   - Expect: the first 60 return 302 and the 61st returns 429 with `Retry-After` and `Cache-Control: no-store`.
5. Send 61 requests to `/p/acme-corp/pub-cli/releases/1.0.0/files/nonexistent.bin` with header `X-Forwarded-For: 203.0.113.11`.
   - Expect: the first 60 return 404 and the 61st returns 429 with `Retry-After` and `Cache-Control: no-store`, proving rate limiting runs before database lookup.

### 9. Uniform 404 privacy, no deployments exposed, and stateless public requests (Must)

1. Using an authenticated browser session cookie for `user@example.com`, GET `/p/acme-corp/pub-cli` and inspect response headers and body.
   - Expect: 200 with no `Set-Cookie` header and no occurrence of `user@example.com` anywhere in the response.
2. Without auth, GET each of: `/p/no-such-account`, `/p/Invalid_Slug`, `/p/acme-corp/priv-app`, `/p/acme-corp/no-such-project`, `/p/acme-corp/pub-cli/releases/1.2.0-draft`, `/p/acme-corp/pub-cli/releases/9.9.9`, `/p/acme-corp/pub-cli/releases/1.0.0/files/missing.bin`, and `/p/acme-corp/pub-cli/releases/1.2.0-draft/files/draft.bin` in HTML, JSON (`?format=json`), and Markdown (`?format=md`) (for page routes).
   - Expect: every request returns 404 (never 403 or 422), and the 404 bodies for private versus nonexistent resources are identical within each format.
3. Create a public project `empty-pub` in `acme-corp` with zero published releases and GET `/p/acme-corp/empty-pub/releases/latest` (HTML, JSON, Markdown) and `/p/acme-corp/empty-pub/releases/latest/files/a.bin`.
   - Expect: 404 on every request.
4. Set `globex-industries` `status` to `'suspended'` with `psql` against the run's database (record as a setup write in `run.md`), GET `/p/globex-industries` in HTML and JSON, then restore `status = 'active'`.
   - Expect: 404 on both requests while suspended, matching the 404 returned for `/p/no-such-account`.
