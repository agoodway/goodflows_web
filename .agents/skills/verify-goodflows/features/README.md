# GoodFlows Web verification map

This directory is the maintained source for verifying the user-facing behavior of GoodFlows Web. Read this index before driving the app, then use the matching feature file as the recipe.

## Baseline preconditions

- Launch with `eval "$(.agents/skills/verify-goodflows/scripts/control-goodflows launch)"` from the repository root. This exports `RUN_ID`, `GF_URL` (`http://127.0.0.1:44xx`), and `GF_RUN_DIR`.
- `C=.agents/skills/verify-goodflows/scripts/control-goodflows` is set in the shell.
- `$C doctor` prints only `ok` lines.
- The run database is freshly seeded: `user@example.com` / `password1234password1234` is the owner of `Acme Corp` (slug `acme-corp`) and of its own sign-up account (`user`, slug `user`), and a member of `Globex Industries` (slug `globex-industries`). Dashboard URLs name the account by slug: `/dashboard/accounts/<account-slug>/…`. `teammate@example.com` (same password) is an admin of `Acme Corp`, a second member of the same account; act as them with `$C login --as teammate` and `$C browser --as teammate …`. `member@example.com` (same password) is a plain member of `Acme Corp`; act as them with `--as member`, and change their role in this run with `$C role <member|admin>`. The database has two API keys, both private, disposable and in Acme Corp: the teammate's `verify-cli`, which `$GF_RUN_DIR/cli.env` exports with this instance's URL as `GOODFLOWS_API_KEY` and `GOODFLOWS_URL`, and the plain member's `verify-member`, which `$GF_RUN_DIR/member.env` exports the same way (see [People and keys](../SKILL.md#people-and-keys)). The user has no API keys. Acme Corp has no projects; Globex Industries has one, `globex-api` (default branch `main`), so the member views have a row.
- Never drive an instance this run did not launch, including the `web` portal service.

## Driving conventions

- Start each recipe from the baseline unless it says otherwise. Browser recipes start with `$C login`.
- Prefer template element IDs, then ARIA role and name, then form field names. Avoid DOM position.
- Treat every command as literal.
- Run browser actions through `$C browser`, API calls through `$C api`, and database checks through `$C db`.
- API keys: a recipe that proves the API keys feature creates its keys in the dashboard and exports one as `GF_API_KEY` while the token modal is open. Every other recipe may use the run's `verify-cli` key instead: `export GF_API_KEY="$(. "$GF_RUN_DIR/cli.env"; echo "$GOODFLOWS_API_KEY")"` for `$C api`, and `(source "$GF_RUN_DIR/cli.env" && goodflows …)` for the CLI. Never use the shell's production `GOODFLOWS_API_KEY`.

## Proof and skip reporting

- Capture the user action and the resulting state, not only the final screen.
- UI proof includes an ARIA snapshot of the changed region and a screenshot with the GoodFlows header visible.
- API proof includes the saved request, status, and body from `$C api`.
- Mutation proof includes a second view: a reload, an API read, or `$C db`.
- Record each driven sub-feature with `$C record <id> "<entry point>" <pass|fail> <artifacts...>`, each scenario of the run's set with `$C result`, then run `$C finish`. A sub-feature counts toward the feature file that lists it.
- Report an unreachable path with the attempted command and the unmet precondition. Do not report a skipped entry point as verified through another path.

## Feature entry contract

Each feature file starts with YAML front matter holding `paths`, the globs of the code and tests behind the feature, from the repository root. `goodflows features sync` uploads them as the project's feature index, and the server maps each changed file of a change request to the features whose globs match it. A change to a file that matches no feature is an unmapped area, and a matched feature with no passed run is undriven. When a feature gains or moves code, update its `paths`, then run `goodflows features validate` and `goodflows features sync`. The file name is the feature ID.

After the front matter comes an H1 title and one paragraph describing the user-visible behavior. It then has exactly four H2 sections in this order: `Sub-features`, `How to get to it (user POV)`, `Driving it with control-goodflows`, and `Gotchas`.

Keep implementation details out of the map. Name only user paths, stable handles, required state, commands, and observable proof.

## Features

- [Sign in and sign out](./sign-in.md) covers password login, the magic-link email, wrong passwords, and sign-out.
- [Account dashboard](./account-dashboard.md) covers the `/dashboard` redirect, the slug in every account URL (`/dashboard/accounts/<account-slug>`), the sidebar, switching between Acme Corp and Globex Industries, and the one refusal for any segment that names no usable account.
- [API keys](./api-keys.md) covers creating public and private keys, the one-time token, revoking, and the API's response to each key.
- [Projects API](./projects-api.md) covers creating, listing, reading, updating, and deleting projects with a dashboard-created key, including the owner-or-admin rule for writes.
- [Public project and release pages](./public-pages.md) covers the anonymous account and project pages, published versions, Atom feed, content negotiation and file downloads.
- [Projects page](./projects-page.md) covers listing, creating, editing, and deleting projects in the dashboard, and the read-only view for members.
- [Change requests API](./change-requests-api.md) covers opening a change request with the goodflows CLI, Git facts, a diff scenario set, claims, the review packet and answers, re-applying earlier answers at a new head, the merge lease, and the merge report.
- [Merge queue](./merge-queue.md) covers joining, reading, leaving and listing a project's merge lines, the five-minute turn and its expiry, the `slot_taken` and `stale_queue_entry` refusals on the lease route, the `merge_queue_ready` and `merge_queue_removed` events, and the Merge queue panel on the change request list.
- [Change request page](./change-request-page.md) covers reading a change request's verdict, review items and evidence in the dashboard, and answering items: one-click Approve, Approve with note, Unapprove, Request change, and re-applying answers from an earlier head.
- [Code reviews](./code-reviews.md) covers posting a code review to a change request, retries, conflicts and limits, whether it covers the head, what it does to the verdict under the policy's `code_review` settings, what a public key sees, its feed event, and the Code reviews panel on the change request page.
- [Orchestrator decisions](./orchestrator-decisions.md) covers naming a plain member as the project's orchestrator in the review policy, its limits on approving changes, answering review items and scenario sets, answering builders' questions and approving merges, the `questions`, `questions/<id>/answer` and `merge-approval` routes, their feed events, and the questions, merge approval and refused review items on the change request page.
- [Verify runs API](./verify-runs-api.md) covers uploading a run folder, how it counts in the verdict, repeat uploads, an unknown scenario set, and the 503 for evidence without object storage.
- [Stored changes API](./stored-changes-api.md) covers creating a change in `backlog` with an id and a title, pushing its files as versions against a `base_version`, identical, stale and refused pushes, moving it among `backlog`, `ready_for_human`, `ready_for_agent` (approving a version, under the project's `scenarios.approver`) and `abandoned`, the push that sends an approved change back to `ready_for_human`, locked and archive pushes, its moves at `/transitions`, listing changes with their linked change requests, reading a change and its versions, what a public key may see, and deleting a change, plus artifacts: pushing with artifacts, the pending push and its commit, downloads, cleanup of unused objects, the storage cap, and the 503 without an object store (launch starts the run's local store, `scripts/object-store`).
- [Stored changes dashboard](./stored-changes-dashboard.md) covers a project's Changes board with its moves, approve dialog, board order, edit dialog and New change, the project's tags page, the Changes list at `?view=list` and its state filters, a change's detail page with its title, state and standing approval at its latest version or `?version=N`, the History panel, line diffs against the version before, live updates, the overview Changes card, the change id link on a change request page, and the editor that writes and saves a change's files and artifacts.
- [Change validation](./change-validation.md) covers uploading and reading a project's specs snapshot and its limits, the validation result every push stores, the error a change that reads specs gets with no snapshot, the gates that re-check the latest version on the move to `ready_for_human`, the approving move and an archive push (`409` `change_invalid`), validating files without storing them at `POST /changes/validate`, the `specs_uploaded` event, and the validity shown in the Changes list and on a change's detail page.
- [Change work fields](./change-work-fields.md) covers renaming a stored change and setting its assignee, priority, tags and board place with `PATCH /changes/<id>`, the project's tags at `/tags`, filtering and sorting the change list by them, their feed events, what a public key may do, and the fields and filters in the dashboard's Changes pages.
- [Releases and deployments](./releases-and-deployments.md) covers creating a draft release with declared files, presigned uploads to the object store, publishing with its size and SHA-256 check, retries and conflicts, listing, filtering and downloading, draft expiry and the sweep, deleting, recording deployments and finishing them once, repeating a start safely with an `external_id`, each environment's current release, what each key may do, and the Releases pages and Environments card in the dashboard, driven against the run's local object store.
- [Run history dashboard](./run-history-dashboard.md) covers a project's workflow run list, one run with its jobs and test reports, one test report, and the not-found redirects.
- [Review policy](./review-policy.md) covers writing a project's review policy as versions through the API, retries, stale and invalid writes, reading versions and history with private and public keys, and the read-only Review policy page.
- [Project event webhooks](./project-webhooks.md) covers the event feed's change request filter, registering, listing and deleting webhooks, the URL that never comes back, deliveries and their headers and body, Standard Webhooks signing and secret rotation, the bearer `auth_token`, retries and `Retry-After`, refused hosts, disabling on 404 or 410, a revoked or expired key, or a 401/403 to a webhook with a token, the cleanup sweep, and project delete, driven against the `scripts/webhook-receiver` receiver.
- [Registration](./registration.md) covers creating an account and confirming it from the dev mailbox.
- [User settings](./user-settings.md) covers the recent-login rule, changing the email through the mailed confirm link, and changing the password.
- [How to page](./how-to-page.md) covers the account's How to page: the MCP URL and its tools per scope, the per-client setup lines, the coding-agent steps, and the API section.
- [Account MCP server](./mcp-server.md) covers OAuth discovery, client registration, the authorize and consent pages, PKCE token exchange and refresh, the bearer checks on `/accounts/<account-slug>/mcp`, the read, write, deciding and policy tools and their scopes, the consent checkboxes for `mcp:decide` and `mcp:policy`, and revocation.
- [Caches API](./caches-api.md) covers cache keys (`ck_`), looking up, reserving and committing cache entries, listing and purging them, scope rules, size limits and quota, and the 503s without an object store.
- [Recipes and runs API](./recipes-runs-api.md) covers creating, reading, updating and deleting recipes, starting and reading runs, and the account's Sprites credential, with what is reachable without a real Sprites token.
- [Workflow runs API](./workflow-runs-api.md) covers uploading, retrying, listing, filtering and reading workflow runs, uploading test reports and their admission limit, listing the tests in a run's reports with filters, pages and read limits, reading a workflow's CI health (slow tests, flaky tests and job durations against the window before) with its filters and limits, the report summaries it reads, its fallback to the reports and the `backfill_report_summaries` command, and the CLI upload.
- [Defects and calibration API](./defects-calibration-api.md) covers recording defects by change request or commit, listing them, and the calibration report and how a defect changes it.
