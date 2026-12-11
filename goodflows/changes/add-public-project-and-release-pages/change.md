---
format: goodflows-change/1
id: add-public-project-and-release-pages
status: approved
size: project
door: one_way
capabilities: [projects, project-overview, releases, public-pages]
depends_on: []
goals:
  - {id: G1, text: "Account owners and admins can mark a project public with optional metadata through the API and dashboard and share its /p/:account/:project URL"}
  - {id: G2, text: "Unauthenticated visitors and coding agents can read an active account's public projects, project pages, published releases, latest release, and Atom feed in HTML, Markdown, or JSON and download published release files"}
non_goals:
  - {id: N1, text: "Exposing draft releases, expired drafts, private projects, or non-release project data such as runs, change requests, changes, caches, or webhooks on /p"}
  - {id: N2, text: "A cross-account public project directory or search"}
  - {id: N3, text: "Custom domains or per-release visibility toggles"}
anti_goals:
  - {id: A1, text: "Revealing whether a private project, draft release, suspended account, or missing file exists through 403 responses, differing 404 bodies, or account-page hints"}
  - {id: A2, text: "Rendering or logging presigned S3 download URLs in HTML, Markdown, JSON, Atom, or application logs"}
  - {id: A3, text: "Exposing deployments, environments, or private project fields (id, account_id, default_branch, status, expires_at) on /p routes"}
decisions:
  - id: D1
    question: What URL structure serves public account, project, release, feed, and file download pages?
    answer: "Use the compact /p prefix with eight primary GET routes plus the two legacy paths in D31: /p/:account, /p/:account/:project, /p/:account/:project/releases, /p/:account/:project/releases.atom, /p/:account/:project/releases/latest, /p/:account/:project/releases/latest/files/:name, /p/:account/:project/releases/:version, and /p/:account/:project/releases/:version/files/:name."
    by: user
    why: "User specified the compact /p URL surface for public project and release pages."
    rejected: [top-level /:account/:project routes, /public prefix]
  - id: D2
    question: What should GET /p/:account return when an active account has zero public projects versus when the account is unknown or suspended?
    answer: "Return 200 with an empty state (projects: [] in JSON and an empty project list in Markdown) for any active account without revealing whether private projects exist. Return 404 for unknown or suspended accounts."
    by: user
    why: "User locked 200 empty-state behavior for active accounts and 404 for unknown or suspended accounts."
    rejected: [404 when an active account has no public projects]
  - id: D3
    question: Should deployments or environments appear anywhere on public pages or public machine-readable outputs?
    answer: "No. Deployments and environments must not be exposed on any /p route or in public HTML, Markdown, JSON, or Atom responses."
    by: user
    why: "User locked excluding deployments and environments from the public surface."
    rejected: [public environment summary on project pages]
  - id: D4
    question: May a release be named latest?
    answer: "No. Release creation rejects version latest case-insensitively with 422 on version so it never collides with /releases/latest."
    by: user
    why: "User locked disallowing latest case-insensitively on GoodFlows.Releases validation."
    rejected: [allowing new releases named latest]
  - id: D5
    question: How should /p routes render and negotiate content formats?
    answer: "Use standard Phoenix controllers (not LiveView) supporting HTTP Accept negotiation for text/html, text/markdown, and application/json with Vary: Accept, plus explicit ?format=md|markdown|json|html overrides. Unknown ?format= values return 400; unsupported Accept headers return 406; Accept: */* or a missing Accept header defaults to text/html. /releases.atom always serves application/atom+xml; charset=utf-8 and ignores ?format=."
    by: user
    why: "Accepted recommendation: combines user-locked controller/negotiation rules with explicit 400/406/default handling."
    rejected: [LiveView public pages, silently falling back to HTML on bad ?format= or Accept]
  - id: D6
    question: What metadata and discovery links should Markdown and HTML responses carry?
    answer: "Markdown responses begin with YAML front matter (type, account, project where applicable, version/commit/published_at on release detail pages, canonical URL, and JSON URL) followed by structured Markdown (and raw release notes plus a file table with name, size, sha256, and absolute download URL on release detail pages). HTML responses include <link rel=\"alternate\"> tags and HTTP Link headers for Markdown, JSON, and Atom (where applicable), plus a compact terminal-style footer row linking to Markdown, JSON, and Atom."
    by: user
    why: "User specified YAML front matter, structured Markdown, alternate link tags/headers, and footer format links for agent and tool discovery."
    rejected: [HTML-only pages without alternate discovery links]
  - id: D7
    question: What does the Atom feed at /p/:account/:project/releases.atom contain?
    answer: "An Atom 1.0 feed of up to 50 newest published releases, with release notes rendered as sanitized HTML via ScenarioMarkdown and file enclosures pointing to GoodFlows' /p/.../files/:name URLs (never presigned S3 URLs)."
    by: user
    why: "User locked Atom 1.0 feed limits, ScenarioMarkdown sanitization, and GoodFlows enclosure URLs."
    rejected: [RSS 2.0, presigned enclosure URLs]
  - id: D8
    question: How do /releases/latest and /releases/latest/files/:name resolve and respond?
    answer: "Resolve the published release with the newest published_at (ties broken by id desc); return 404 when no release is published. On /releases/latest, respond 302 to canonical /p/:account/:project/releases/:version for HTML, and 200 directly with a Content-Location header pointing to the canonical URL for Markdown and JSON. On /releases/latest/files/:name, respond 302 to a fresh short-lived presigned GET for that file on the latest published release."
    by: user
    why: "User locked latest ordering, HTML 302 versus Markdown/JSON 200 with Content-Location, and latest file redirect."
    rejected: [302 redirect for all formats on /releases/latest]
  - id: D9
    question: What visibility and metadata fields are added to projects, and how are they validated?
    answer: "Add visibility ('private' default or 'public') and optional name (1..120 UTF-8 bytes), description (1..300 UTF-8 bytes), homepage_url (https://, max 2,048 bytes), repository_url (https://, max 2,048 bytes), and install_command (1..512 bytes). Text fields reject control characters (including newlines, keeping install_command single-line) and whitespace-only values. URL fields require an https scheme, a non-empty host, and no userinfo, whitespace, or control characters."
    by: user
    why: "Accepted recommendation: locks user-requested columns and byte limits with strict single-line text and safe HTTPS URL validation."
    rejected: [multi-line install_command, allowing http:// or userinfo in public project URLs]
  - id: D10
    question: How do the project JSON API endpoints and OpenAPI document expose visibility and metadata?
    answer: "POST /api/v1/projects accepts optional visibility and metadata fields (defaulting visibility to 'private'). PATCH /api/v1/projects/:project accepts any subset of default_branch, visibility, name, description, homepage_url, repository_url, and install_command (owner/admin sk_ only), clears optional metadata fields when set to null, and rejects empty strings, slug, and unknown keys with 422. GET /api/v1/projects, GET /api/v1/projects/:project, POST, and PATCH responses include visibility, name, description, homepage_url, repository_url, install_command, and public_url (absolute /p/:account/:project URL when public, null when private), documented in OpenAPI."
    by: user
    why: "Accepted recommendation: extends existing strict PATCH allowlist and project responses consistently."
    rejected: [separate metadata endpoint, accepting empty string to clear fields on the API]
  - id: D11
    question: What is the public JSON envelope, release ordering, paging, and project-page release scope?
    answer: "Wrap public JSON responses in {\"data\": ...} (and include next_cursor on /releases), returning name: null when unset (HTML, Markdown, and Atom fall back to slug for display) and omitting private fields (id, account_id, default_branch, status, expires_at). Order all public release queries by published_at desc, id desc with keyset paging on /releases (limit 1..200, default 50; 422 on invalid limit or cursor). Show up to 5 recent published releases on /p/:account/:project and include the latest release's files with download links in the latest-release highlight."
    by: user
    why: "Accepted recommendation: matches /api/v1 JSON conventions while letting agents fetch latest release files directly from the project page."
    rejected: [bare JSON objects without data wrapper, ordering public releases by inserted_at]
  - id: D12
    question: How do public routes handle private or missing resources and presigned URLs?
    answer: "Private projects, unknown or suspended accounts, draft or expired releases, and missing files all return uniform 404 in the negotiated format, never 403. Presigned S3 download URLs are minted per download request and never rendered into pages, feeds, or logs."
    by: user
    why: "User locked uniform 404 privacy and strict presigned URL secrecy."
    rejected: [403 for private projects, rendering presigned URLs into release pages]
  - id: D13
    question: How are public file download redirects rate limited?
    answer: "Protect both /files/:name routes with a per-IP ETS fixed-window rate limiter defaulting to 60 requests per 60-second window (configurable via runtime config/env), resolving client IP through GoodFlowsWeb.ClientIP.resolve/1 and checking the limit before database lookup. Exceeding the limit responds 429 with Retry-After and Cache-Control: no-store."
    by: user
    why: "Accepted recommendation: throttles both download redirects and 404 probing without database load per download."
    rejected: [database-backed rate limit table for downloads, rate limiting only after DB lookup]
  - id: D14
    question: Should /p routes use a stateless pipeline and what Cache-Control headers should they send?
    answer: "Run /p routes on a stateless pipeline (no session cookie read or written and no signed-in viewer email in the header). Send Cache-Control: no-cache on public HTML, Markdown, JSON, and Atom responses so toggling a project back to private takes effect immediately, and Cache-Control: no-store on download redirects and 429 responses."
    by: user
    why: "Accepted recommendation: prevents viewer data leakage on public pages and avoids stale cached public pages after reverting to private."
    rejected: [reusing :browser session pipeline, public max-age caching]
  - id: D15
    question: Where in the dashboard do owners and admins manage project visibility and public metadata?
    answer: "Add a Project settings page at /dashboard/accounts/:account_slug/projects/:slug/settings where owners and admins can toggle visibility, edit metadata (blank inputs clear to null), and copy the /p/:account/:project URL, while plain members see a read-only view. Link Settings from ProjectLive.Show alongside a Public badge and link when the project is public, and add a Visibility column to ProjectLive.Index."
    by: user
    why: "Accepted recommendation: keeps ProjectLive.Show a focused overview while giving owners/admins a dedicated settings screen."
    rejected: [inline edit form panel on ProjectLive.Show]
  - id: D16
    question: What should /p routes return when the account or project path segment has invalid slug syntax?
    answer: "Return the same uniform 404 in the negotiated format rather than 422."
    by: agent
    why: "Keeps public routes free of validation hints on path segments and matches the uniform 404 rule for unknown resources."
    rejected: [422 on malformed /p path slugs]
  - id: D17
    question: What should public file download routes return if object storage is not configured or presigning fails?
    answer: "Respond 503 with Cache-Control: no-store immediately after per-IP rate limiting and before database lookup when object storage is not configured (and also map any runtime presign error to 503 with Cache-Control: no-store), without leaking internal configuration details."
    by: agent
    why: "A published release with files cannot be presigned without an object store; checking right after rate limiting avoids leaking resource existence via 404 versus 503 and matches existing API storage errors cleanly."
    rejected: [500 crash when presigning without object store, checking storage after database lookup]
  - id: D18
    question: How must user-supplied metadata and notes be encoded in Markdown YAML front matter and Atom XML?
    answer: "Escape or quote all dynamic values in YAML front matter so no value can inject keys or break the front-matter fence, and XML-escape all text and sanitized HTML content in Atom feeds."
    by: agent
    why: "Project metadata and release notes are user-controlled strings that would otherwise allow YAML front-matter injection or malformed XML."
    rejected: [unquoted YAML string interpolation]
  - id: D19
    question: What are the exact JSON payload and error schemas for all /p routes?
    answer: "Use absolute URLs throughout public JSON: GET /p/:account returns {\"data\": {\"account\": {\"slug\": ...}, \"projects\": [{\"slug\", \"name\", \"description\", \"homepage_url\", \"repository_url\", \"install_command\", \"url\", \"latest_release\"}]}}; GET /p/:account/:project returns {\"data\": {\"account\": {\"slug\": ...}, \"slug\", \"name\", \"description\", \"homepage_url\", \"repository_url\", \"install_command\", \"url\", \"releases_url\", \"atom_url\", \"latest_release\", \"recent_releases\"}}; GET /p/:account/:project/releases returns {\"data\": [{\"version\", \"commit\", \"published_at\", \"file_count\", \"url\"}], \"next_cursor\": ...}; GET /p/:account/:project/releases/:version and /releases/latest return {\"data\": {\"version\", \"commit\", \"published_at\", \"notes\", \"url\", \"files\": [{\"name\", \"size\", \"sha256\", \"content_type\", \"download_url\"}]}}. Format non-422 JSON errors as {\"errors\": {\"detail\": \"...\"}} and 422 errors as field-keyed {\"errors\": {...}}."
    by: agent
    why: "Fixes the machine-readable wire contract for coding agents and tools while matching existing ReleaseJSON and ErrorJSON conventions."
    rejected: [leaving JSON key names and nesting to the builder, relative URLs in JSON]
  - id: D20
    question: What are the Markdown YAML front matter type values, URL semantics, and /releases pagination rules in HTML and Markdown?
    answer: "Use type values account, project, releases, and release in YAML front matter. Keep canonical_url and json_url absolute; on /releases/latest (200 direct) both point to the canonical /releases/:version URL, and on /releases json_url preserves limit and cursor. When next_cursor is non-null on /releases, HTML renders a next-page link preserving any explicit limit, and Markdown includes next_cursor and next_url in front matter plus a next-page link in the body."
    by: agent
    why: "Ensures projects with more than 50 releases remain navigable in HTML and Markdown and gives agents deterministic front matter keys."
    rejected: [omitting pagination links outside JSON, leaving front matter type enum undefined]
  - id: D21
    question: In what order do /p page routes run negotiation and parameter validation, how are Accept ties broken, what URLs do alternate links use, and what Content-Type do non-negotiated error responses use?
    answer: "Validate ?format= (400), negotiate Accept (406), and on /releases validate limit and cursor (422) before any database lookup so invalid inputs never leak whether a private project exists. Negotiate Accept using RFC 9110 q-weights (excluding q=0) and break equal-q ties as text/html, then text/markdown, then application/json. Use absolute URLs with ?format=md, ?format=json, and /releases.atom (preserving limit and cursor on /releases) in Link headers and <link rel=\"alternate\"> tags. Serve 404/429/503 errors on /releases.atom and /files/:name as text/plain; charset=utf-8."
    by: agent
    why: "Enforces anti-goal A1 existence privacy across all error codes and settles HTTP negotiation edge cases."
    rejected: [running DB lookup before negotiation or paging validation, serving XML error bodies for Atom 404s]
  - id: D22
    question: How should Atom 1.0 feeds handle zero published releases, commit SHAs, and link IRIs?
    answer: "Use absolute URLs for all <id>, <link>, and <link rel=\"enclosure\"> href values per RFC 4287, fall back to project.updated_at for <feed><updated> when a project has zero published releases, and include the release commit SHA in each entry's <summary>."
    by: agent
    why: "Produces standards-compliant Atom 1.0 XML even for newly public projects with no releases yet without inventing custom XML namespaces."
    rejected: [relative href paths in Atom, custom XML namespace for commit]
  - id: D23
    question: Should public file download presigned GET URLs set Content-Disposition?
    answer: "Yes. Sign response-content-disposition: attachment; filename=\"<file.name>\" into every presigned GET URL minted for public downloads."
    by: agent
    why: "Release objects are stored under UUID keys; without attachment disposition, browsers save files under raw UUIDs and can execute uploaded HTML or SVG files inline on the object-store origin."
    rejected: [presigning without response-content-disposition]
  - id: D24
    question: How is the ETS public download rate limiter bounded in memory and configured at runtime?
    answer: "Use one shared per-IP counter across both /files/:name routes across all accounts and projects. Periodically prune expired windows from the ETS table and cap active entries at 100,000 (evicting expired entries and failing closed with 429 for new IPs while full). Configure via PUBLIC_DOWNLOAD_RATE_LIMIT_MAX (default 60) and PUBLIC_DOWNLOAD_RATE_LIMIT_WINDOW_SECONDS (default 60) in runtime.exs (documented in .env.sample), raising at boot on invalid non-positive integers."
    by: agent
    why: "Prevents unbounded ETS memory growth under spoofed-IP probing and matches existing runtime.exs integer-config conventions."
    rejected: [unbounded ETS table without pruning, silently falling back on malformed env vars]
  - id: D25
    question: How do POST /api/v1/projects, PATCH /api/v1/projects/:project, and Dashboard Project settings handle empty strings, whitespace-only values, null, and empty PATCH bodies?
    answer: "On both POST and PATCH API endpoints, reject empty strings \"\", whitespace-only strings, and visibility: null with 422; POST accepts omitted or null optional metadata fields, and PATCH accepts {} as a 200 no-op. In Dashboard Project settings, blank or whitespace-only optional metadata inputs clear the field to null while non-empty invalid inputs show field errors."
    by: agent
    why: "Keeps API validation strict and symmetrical while matching standard web-form clearing ergonomics in the dashboard."
    rejected: [requiring a separate clear checkbox in the dashboard, letting POST accept empty-string metadata]
  - id: D26
    question: How is the reserved latest release version enforced without risking migration failure on existing databases?
    answer: "Enforce the case-insensitive latest reservation in Releases.create/3 validation rather than a database CHECK constraint, and always resolve /releases/latest to the newest published release by published_at desc, id desc."
    by: agent
    why: "Avoids a destructive migration failure if a legacy database contains a release named latest while guaranteeing new releases cannot collide."
    rejected: [adding a DB CHECK constraint that fails if a legacy latest row exists]
  - id: D27
    question: Should account.name be exposed on /p pages and in Atom <author>, or only account.slug?
    answer: "Expose only account.slug on /p pages, JSON, Markdown, and Atom <author>; never expose account.name publicly."
    by: user
    why: "Accepted recommendation: default personal accounts set account.name from the user's email local-part, so exposing account.name on accounts with zero public projects would leak email local-parts."
    rejected: [showing account.name whenever an account has public projects, always showing account.name]
  - id: D28
    question: What security headers and Content-Security-Policy should stateless /p HTML pages send?
    answer: "Send dedicated secure browser headers on /p HTML pages (X-Frame-Options, X-Content-Type-Options, Referrer-Policy, and a Content-Security-Policy with a per-request script nonce, frame-ancestors 'none', img-src 'self' https: data:, and no private object-store origin)."
    by: user
    why: "Accepted recommendation: protects public pages rendering sanitized Markdown without leaking the private R2/S3 bucket origin while still allowing HTTPS images in release notes."
    rejected: ["strict img-src 'self' data: blocking remote release-note images", "reusing the authenticated browser CSP plug that exposes ObjectStore.download_origin()"]
  - id: D29
    question: Should the Dashboard Project settings page also allow editing default_branch?
    answer: "Yes. Include default_branch on the Project settings page (editable for owners and admins, read-only for plain members) while keeping the Projects index Edit modal working."
    by: user
    why: "Accepted recommendation: makes Project settings a complete place to manage project configuration without breaking the existing index Edit modal."
    rejected: [leaving default_branch editable only in the Projects index Edit modal]
  - id: D30
    question: Where does Project settings send a member if it cannot find the project?
    answer: "Redirect to the current account's Projects list with a project-not-found message, whether the lookup fails on load or save."
    by: agent
    why: "Found while building: A project can disappear while its settings are open. The redirect matches the project overview and keeps projects in other accounts private."
    rejected: ["Leaving members on a stale settings form"]
  - id: D31
    question: How do existing published releases literally named latest keep stable URLs?
    answer: "Use /releases/by-version/latest and its /files/:name child only for the legacy lowercase literal. Bare /releases/latest stays the newest selector."
    by: user
    why: "Approved item 1 to prevent redirect loops and downloads from the wrong release."
    rejected: [renaming existing releases]
  - id: D32
    question: Which representation do negotiation errors use?
    answer: "Negotiate 400 using Accept with plain text as fallback. Always use plain text for 406."
    by: user
    why: "Approved item 2 to document existing error representations."
    rejected: [forcing JSON for all errors]
  - id: D33
    question: Which download responses prohibit storage?
    answer: "Send Cache-Control: no-store on every file response including 404."
    by: user
    why: "Approved item 3 to cover missing files as well as redirects and service errors."
    rejected: [cacheable download errors]
left_to_builder:
  - "Wording of every error a person reads, as long as each names the field or state at fault and what to do next (except uniform 404 responses on /p, which must not reveal why a resource is unavailable)"
  - "How each requirement is tested, as long as breaking the behavior of any Must scenario fails an automated test"
  - "Internal module, controller, view, template, migration, and ETS table names and layout, plus query and indexing details (avoid N+1 queries when loading latest releases for /p/:account and keep published release ordering indexed)"
  - "Markdown-to-HTML rendering and sanitization helper choice on /p release HTML pages (and internal option flags for sanitization), as long as raw HTML is stripped and only http:, https:, and mailto: links and http:/https: images are kept"
  - "HTML layout, copy, and client-side clipboard/theme interaction mechanism on /p pages and the dashboard Project settings page within DESIGN.md's terminal design system (the install command on /p/:account/:project must be copyable and any rendered theme toggle must work without LiveView)"
  - "Exact Markdown prose layout below the YAML front matter, as long as front matter holds the required metadata keys and release bodies render raw notes plus a file table with name, size, sha256, and absolute download URL"
---

## Why

Teams publishing open-source tools or customer-facing binaries on GoodFlows need shareable public project and release pages so people and coding agents can inspect release notes, subscribe to updates via Atom, copy install commands, and download published binaries without needing an account or API key.

## Context

`GoodFlows.Projects.Project` currently stores `slug`, `default_branch`, `change_request_seq`, and `events_deleted_through`. `GoodFlowsWeb.Api.V1.ProjectController` enforces an exact allowlist of `["default_branch"]` on `PATCH /api/v1/projects/:project`, while `POST` uses `Map.take`; `ProjectJSON` returns `id`, `slug`, `default_branch`, `inserted_at`, and `updated_at`. `ProjectLive.Index` provides a table with a `default_branch` edit modal, and `ProjectLive.Show` is a read-only overview with header links to Releases and Review policy.

`GoodFlows.Releases` stores versioned releases (`draft` or `published`) and `release_files` in S3-compatible object storage under UUID keys (`releases/<project_id>/<release_id>/<file_id>`), presigning download URLs via `Releases.download_url/1` (currently without `response-content-disposition`, though `ObjectStore.presign_get/2` already supports `:query` parameters). `runtime.exs` already raises at boot if `CACHE_S3_BUCKET` is set without `CACHE_S3_ACCESS_KEY_ID` and `CACHE_S3_SECRET_ACCESS_KEY`. Release version validation allows `[A-Za-z0-9][A-Za-z0-9._+-]*` up to 128 bytes and does not yet reserve `latest`. `Releases.list/2` currently orders by `inserted_at DESC, id DESC`.

`GoodFlows.Accounts.Account` has `status` (`:active` or `:suspended`); `GoodFlows.AccountContext.get_active_account_by_slug/1` already filters for `:active` accounts with UTF-8 and NUL-byte checks, whereas `Accounts.get_account_by_slug/1` does not filter by status. `Accounts.default_account_attrs/1` sets each new user's default account `name` to the local part of their email address. `GoodFlowsWeb.ScenarioMarkdown.to_html/2` already sanitizes uploaded Markdown, `GoodFlowsWeb.ClientIP.resolve/1` resolves real client IPs from trusted reverse-proxy headers, and `GoodFlows.Oauth.RateLimit` uses Postgres for low-traffic cross-node DCR limits. `CoreComponents.copy_button/1` and `Layouts.theme_toggle/1` both rely on LiveView (`phx-hook` / `phx-click`), `app/assets/js/app.js` currently reads `meta[name='csrf-token']` unconditionally when connecting the LiveSocket, and `GoodFlowsWeb.Plugs.CSPNonce` appends `ObjectStore.download_origin()` to `img-src` and `connect-src`.

## Approaches

Isolate the public surface behind a dedicated read-only public context/query layer and stateless controller pipeline rather than branching inside the authenticated API controllers (`Api.V1.ProjectController`, `Api.V1.ReleaseController`) or dashboard LiveViews. Keeping public queries, public serializers, and public security headers in their own namespace prevents private fields (such as deployments, drafts, account IDs, or the private object-store CSP origin) from leaking through shared view helpers or plugs.
