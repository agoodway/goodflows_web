---
paths:
  - "app/.env.sample"
  - "app/config/runtime.exs"
  - "app/lib/good_flows/public_projects.ex"
  - "app/lib/good_flows_web/components/layouts/root.html.heex"
  - "app/lib/good_flows_web/components/public_release_components.ex"
  - "app/lib/good_flows_web/controllers/public_*.ex"
  - "app/lib/good_flows_web/public_download_limiter.ex"
  - "app/priv/repo/migrations/*_index_published_releases.exs"
  - "app/test/good_flows/runtime_config_test.exs"
  - "app/test/good_flows_web/controllers/public_*_test.exs"
  - "app/test/good_flows_web/public_download_limiter_test.exs"
  - "app/test/js/copy_button.test.mjs"
  - "goodflows/specs/public-pages/**"
  - "goodflows/changes/archive/*-add-public-project-and-release-pages/**"
  - ".agents/skills/verify-goodflows/features/public-pages.md"
  - ".agents/skills/verify-goodflows/features/README.md"
---

# Public project and release pages

Visitors can browse public projects, read release notes and download files without signing in. Agents can request Markdown or JSON, and feed readers can subscribe to Atom.

## Sub-features

- `public-account` lists public projects by slug for active accounts.
- `public-project` shows project metadata, the install command and recent published versions.
- `public-releases` lists published versions, links to details and exposes the newest release.
- `public-downloads` redirects to temporary file downloads and limits requests per IP.

## How to get to it (user POV)

- Follow View public page on the project overview or open `/p/<account>/<project>` directly. Use Releases, Markdown, JSON and Atom links to switch views.

## Driving it with control-goodflows

Preconditions:

- Launch with the default local object store and use the disposable admin key for setup. Create `pub-cli` with `$C api public-create POST /api/v1/projects '{"slug":"pub-cli","visibility":"public","name":"Pub CLI","install_command":"echo install"}'` and a private sibling. Follow [Releases and deployments](./releases-and-deployments.md) to publish 1.0.0 and then 1.1.0 with distinct files. Include a script tag in the first release's notes. Leave another version in draft.
- Set `P="$GF_URL/p/acme-corp/pub-cli"`. Use curl without credentials for the public requests.

- **Privacy.** Run `curl -fsS "$GF_URL/p/acme-corp?format=json"`. Only the public sibling appears. The private project and an unknown slug give identical 404s. The seeded Globex account returns 200 with an empty projects list.
- **Formats.** Run `curl -si "$P"` and check for Pub CLI, the command, 1.1.0, alternate links and `Vary: Accept`. Try `curl -fsS -H 'Accept: application/json' "$P?format=md"`. Markdown starts with YAML front matter. No representation mentions drafts or deployments.
- **Versions.** Run `curl -fsS "$P/releases?format=json&limit=1"`. Follow `next_cursor` with the same limit to see 1.0.0 after 1.1.0. Run `curl -si "$P/releases/latest"` for a 302 to 1.1.0. With `?format=json`, expect 200 with the version URL in Content-Location.
- **Feed.** Parse `curl -fsS "$P/releases.atom"` as XML. Check newest-first entries, sanitized HTML content and enclosures under the project URL.
- **Download.** Set `name` to the file published with 1.1.0. Run `curl -fsSL "$P/releases/latest/files/$name" | sha256sum` and compare with the uploaded bytes. Repeat for the versioned URL. Send 61 requests within one default window from a fresh IP using `curl -s -o /dev/null -w '%{http_code}' -H 'X-Forwarded-For: 203.0.113.10' "$P/releases/latest/files/missing.bin"`. Expect 60 missing responses followed by 429.

## Gotchas

- Never save a download Location in evidence. Check for `Cache-Control: no-store` and Retry-After on throttled requests without printing signed redirects.
- A pre-existing release literally named `latest` has its own `/releases/by-version/latest` path. New releases cannot use that version.
