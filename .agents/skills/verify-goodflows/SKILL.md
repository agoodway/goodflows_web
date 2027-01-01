---
name: verify-goodflows
description: Launches an isolated GoodFlows Web (Phoenix app in app/) instance on a fresh seeded database, drives its dashboard in agent-browser and its JSON API with curl, and captures proof under .verify/goodflows/. Use to prove a change to sign-in, registration, the account dashboard, API keys, the projects page, or the /api/v1 endpoints works end to end in the running app, not just in mix test.
---

# Verify GoodFlows Web

GoodFlows Web is the Phoenix app in `app/`. Users reach it through two surfaces:

- **Browser dashboard** (primary): sign in, registration, account dashboard and switcher, project management, API key management, user settings. LiveView pages driven with `agent-browser`.
- **JSON API** at `/api/v1`: projects, recipes, runs, workflow-run history, and caches, authenticated with a dashboard-created key (`Authorization: Bearer sk_…` or `pk_…`). Driven with `curl`. Swagger UI is at `/api/v1/docs`.

The goodflows CLI drives the same instance with the run's disposable key (see [People and keys](#people-and-keys)). The CLI's run-history upload path also has its own end-to-end script, `scripts/e2e-cli-smoke.sh` (see `.agents/README.md`).

Everything goes through one helper, [`scripts/control-goodflows`](scripts/control-goodflows). Call it by path from the repository root:

```bash
C=.agents/skills/verify-goodflows/scripts/control-goodflows
```

Read the feature map in [`features/README.md`](features/README.md) before driving anything. Each feature file there is the recipe for that feature.

## Launch

Preconditions: the orb setup in `.agents/setup` has run, so `mix` (Elixir 1.19.4) and PostgreSQL on `localhost:5432` exist, and `agent-browser` is installed. Launch runs `.agents/resume` when PostgreSQL is down.

```bash
eval "$($C launch)"                                  # exports RUN_ID, GF_URL, GF_RUN_DIR
eval "$($C launch --scenarios <qa-scenarios.md>)"    # also grade a scenario set
```

A run uploads to a goodflows change request only when it graded a scenario set, such as the diff set `gs-qa-scenarios` writes to `.goodflows/change-requests/<branch>/qa-scenarios.md` or a goodflows change's `goodflows/changes/<id>/qa-scenarios.md`. Pass it with `--scenarios`, or set `VERIFY_SCENARIOS`. Launch from a clean, committed tree: goodflows stores a run built from a dirty tree but never counts it.

When the request names a remote ref, such as `origin/main`, run `git fetch` and check that `git rev-parse HEAD` equals `git rev-parse origin/main` before launching. Doctor only checks that `HEAD` has not moved since launch, so a stale local branch passes it.

Launch does not fetch Mix dependencies. If it fails with `Unchecked dependencies` or `lock mismatch` (setup stopped before its `mix deps.get`), run `(cd app && mix deps.get)` and launch again; rerunning setup is not needed.

Launch does this:

1. It picks the first free port in 4400–4499, or uses `VERIFY_PORT`. A taken `VERIFY_PORT` makes it refuse to start.
2. It creates `.verify/goodflows/$RUN_ID/` and `run.md`, and adds `/.verify/` to `.gitignore` when it is missing. With a scenario set, it copies the set byte for byte to `scenarios.md` in the run folder; never edit that copy.
3. It runs `mix ecto.setup` with `BRANCH_DB=verify_<timestamp>`, which creates, migrates, and seeds a new `good_flows_verify_<timestamp>_dev` database. The default `good_flows_dev` database and the portal service on Amp's port are never touched.
4. It mints two disposable private keys in that database without printing them: `verify-cli`, the teammate's, in `$GF_RUN_DIR/cli.env`, and `verify-member`, the plain member's, in `$GF_RUN_DIR/member.env` (both mode 600).
5. It starts the run's object store, `scripts/object-store`, under `setsid` on the first free port in 4500–4599 (or `VERIFY_STORE_PORT`), logging to `$GF_RUN_DIR/object-store.log`. It keeps objects in `.verify/goodflows/objects/<BRANCH_DB>/`, beside the database they belong to. When the shell already sets `CACHE_S3_BUCKET` (with the other `CACHE_S3_*` settings of a store you started), launch starts no store and the server uses yours. `VERIFY_OBJECT_STORE=none` launches with no store, so artifact pushes answer `503`. `run.md` records which store the run used.
6. It starts `mix phx.server` under `setsid` with `CACHE_S3_BUCKET=verify` and `CACHE_S3_ENDPOINT` set to that store, logging to `$GF_RUN_DIR/server.log`. Pushes that declare artifacts get presigned upload URLs on the store (`202`), and the cache routes are enabled.

With `--at <ref>`, step 3 and the server run from a detached git worktree of that commit at `$GF_RUN_DIR/checkout`, which starts with copies of `app/deps` and `app/_build/dev`, so only what differs recompiles. `run.md` records that commit, and doctor checks the worktree's `HEAD` instead. With `--on-db <run-id>`, step 3 runs only `mix ecto.migrate` on the database that run kept, and step 4 reuses that run's keys; see [Upgrade a database](#upgrade-a-database).

It is ready when `server.log` contains a `Running GoodFlowsWeb.Endpoint` line without `failed`, `GET /users/log-in` returns 200, **and** its server process is still running. A `server.log` saying the port is already in use (Bandit's `Running GoodFlowsWeb.Endpoint ... failed, port N already in use`) fails the launch, because the server answering on that port is another run's. A cold compile can take a few minutes; launch waits up to 180 s. A launch that fails at any step, minting the keys included, stops its server, closes its browser sessions, drops its database, and removes its run folder (and the key files with it), after printing the tail of the failing log.

## Upgrade a database

To prove that a migration carries data an earlier commit stored, such as a scenario that stores data at a change's merge base and reads it at the change's head, launch the earlier commit, stop it while keeping its database, then launch the later commit on that database:

```bash
eval "$($C launch --at "$(git merge-base HEAD origin/main)")"   # old code, fresh database
# ...store data through the old API, with the run's cli.env key...
OLD=$RUN_ID
$C stop                                                          # stops the server, keeps the database
eval "$($C launch --on-db "$OLD" --scenarios <set-file>)"        # migrates it, starts this checkout
```

- `stop` stops the server and the object store and closes the browser sessions, but keeps the database and its objects, and marks the run stopped. Only a stopped run's database can be taken, and only once.
- `launch --on-db` runs `mix ecto.migrate` (no create, no seed) on that database, so the migration meets the earlier commit's rows. A failing migration fails the launch, and `ecto-setup.log` holds its output. The new run reuses the earlier run's keys, so the seeded people and the keys are the same in both runs. No seeds run, so a database that a commit from before `member@example.com` set up has no plain member: launch says so, and the run has no `member.env`. Combine it with `--at` to launch a commit other than this checkout's.
- Once the new server is ready, the database belongs to the new run: its `cleanup` drops it, and the earlier run's `cleanup` leaves it alone (its `run.md` says which run took it). If the `--on-db` launch fails, the database stays with the earlier run, which can still hand it over again.
- Clean up both runs. `cleanup` also removes the run's `--at` worktree.
- Both runs use the same object store folder, because the objects belong to the database. An upload made in the earlier run is still there in the later one, and so is a pending artifact push's upload. The folder is removed when the database is dropped.

## People and keys

Every run database is seeded with three people, all with the password `password1234password1234`:

- `user@example.com`, an owner of `Acme Corp` and a member of `Globex Industries`. `$C login` and `$C browser` act as this person.
- `teammate@example.com`, an admin of `Acme Corp`: a second member of the same account. `$C login --as teammate` and `$C browser --as teammate …` act as them in a browser session of their own, so both people stay signed in at once.
- `member@example.com`, a plain member of `Acme Corp`: neither owner nor admin, so this person can be a project's orchestrator and gets the refusals only plain members get. `--as member` drives their browser session.

Launch also gives the run a disposable private key, `verify-cli`, that belongs to the teammate in Acme Corp and exists only in the run database. `$GF_RUN_DIR/cli.env` exports `GOODFLOWS_URL` (this instance) and `GOODFLOWS_API_KEY` (that key). Source it in a subshell so the shell's own `GOODFLOWS_*` values, which point at production, stay as they were and the token never reaches the transcript:

```bash
(source "$GF_RUN_DIR/cli.env" && cd "$W/checkout" && goodflows cr open --title "feat: hello")
export GF_API_KEY="$(. "$GF_RUN_DIR/cli.env"; echo "$GOODFLOWS_API_KEY")"   # for $C api
```

The plain member has a key of the same kind, `verify-member`, in `$GF_RUN_DIR/member.env`, with the same two variables. Use it wherever a scenario needs a plain member's key:

```bash
export GF_API_KEY="$(. "$GF_RUN_DIR/member.env"; echo "$GOODFLOWS_API_KEY")"
```

The owner has no key. When a scenario needs a key of a third member, such as a builder beside an admin and an orchestrator, create one as `user@example.com` on the API keys page.

To make the plain member an admin, or a plain member again, use `role`. It writes this run's own database, because no page or route of the app changes a role, and it changes nobody else, so the seeded owner and admin keep theirs. The key stays valid, and the next request with it acts in the new role:

```bash
$C role admin      # member@example.com is now an admin of Acme Corp
$C role member     # and a plain member again
$C role removed    # no longer a member; the seeded owner and teammate stay
$C db "select u.id, u.email, au.role from account_users au join users u on u.id = au.user_id join accounts a on a.id = au.account_id where a.name = 'Acme Corp'"   # user ids and roles
```

A scenario may revoke or replace the `verify-cli` key through the teammate's API keys page; cleanup drops it with the database. Never point a scenario at production `GOODFLOWS_URL`/`GOODFLOWS_API_KEY`, and never revoke or rotate the production key: other orbs share it. `$C doctor` reports the key's status as `active` or `revoked` without failing on either.

Which key to use:

- To prove the API keys feature itself (creating, the one-time token, revoking, `pk_` versus `sk_`), create the key in the dashboard; the proof standards below still apply.
- For anything else that needs a key, such as goodflows CLI commands, change requests, verify runs, or a scenario that revokes a key to check what follows, use `cli.env`. `verify-cli` is setup, like the seeded people, not proof that keys work.

Each launch has its own port, database, and browser session (`verify-goodflows-$RUN_ID`), so concurrent runs do not collide. They share `app/_build`, so do not run launches while another agent is recompiling the same checkout.

## Doctor

Run it first, and again whenever anything looks off:

```bash
$C doctor
```

It is read-only and prints `ok` or `FAIL` for each check: the server pid is alive, the port is held by a process in this run's server session, `/users/log-in` returns 200, the run database has the seeded user in both accounts and the teammate as an admin of Acme Corp, `cli.env` is mode 600 and holds the teammate's `verify-cli` key (its status in parentheses), `member.env`, when the run has one, likewise holds the plain member's `verify-member` key (its status and the member's current role in parentheses), and `HEAD` still matches the commit launch recorded. Any `FAIL` means this instance is not worth driving. Clean up and launch again; do not fix it in place.

## Drive

Browser commands pass straight to `agent-browser` in this run's session:

```bash
$C login                                   # password login; prints http://127.0.0.1:<port>/
$C login --as teammate                     # the same, as teammate@example.com in their own session
$C login --as member                       # and as member@example.com in theirs
$C browser open "$GF_URL/dashboard"        # redirects to /dashboard/accounts/<account-slug>
$C browser wait --url '**/dashboard/accounts/*'
$C browser snapshot -i                     # refs and accessible names
$C browser click '#sidebar a[href$="/api-keys"]'
$C browser click '#empty-new-key-btn'
$C browser screenshot "$GF_RUN_DIR/<feature>/<step>.png"
```

`login` sets a 1280×800 viewport at 2x after the first `open`, since the session must exist before `set viewport` works. It fills `#login_form_password` and chooses `Log in only this time`, then waits until it leaves `/users/log-in` and the page has a `/users/log-out` link. It prints the landing URL: the page that sent the user to log in, or `/`.

Use stable handles in this order: the element IDs the templates define (`#create-key-form`, `#token-display-modal`, `#revoke-confirm-modal-confirm`, `#api-keys`, `#login_form_password`), then ARIA role and name, then form field names (`input[name="api_key[name]"]`). Take a handle from a template, a feature file, or `$C browser snapshot -i`; never invent an ID.

The dashboard has two menus that are easy to confuse: the sidebar's account switcher, `#account-switcher`, and the header's `Your account` menu (Settings and `Log out`), which has no template ID. Reach the header menu with `$C browser find role button click --name "Your account"`.

Two things on every dev page get in the way of clicks. Both were seen in proof runs:

- The Tidewave dev toolbar sits over the bottom of the sidebar, so clicks on the account switcher fail with `covered by <div#tidewave-toolbar>`. Use the keyboard instead: `$C browser focus '#account-switcher [role=button]'`, then `$C browser focus '#account-switcher a'` and `$C browser press Enter`.
- A flash (`#flash-info`, `#flash-error`) covers the top-right of the header for a few seconds, including the `Log out` link on `/`. Click the flash to dismiss it before the next click there.

Read flashes by ID (`#flash-info`, `#flash-error`), not `[role=alert]`: the hidden `#client-error` and `#server-error` notices also carry that role.

API calls use the key a feature created through the dashboard, or the run's `verify-cli` key from `cli.env`:

```bash
export GF_API_KEY="$($C browser get value '#token-value')"   # only while the token modal is open
$C api me GET /api/v1/me
$C api create-project POST /api/v1/projects '{"slug":"verify-proj"}'
```

`api <name>` saves `api/<name>.request`, `.status`, and `.json` under the run directory, then prints the HTTP status and body.

MCP requests go to Acme Corp's endpoint as a client that signed in through the server's own OAuth flow. `mcp-login` needs the person logged in first, clicks Allow on the consent page (screenshot in `mcp/consent.png`) and keeps the access token in `$GF_RUN_DIR/mcp-token` (mode 600) without printing it. It asks for `mcp:read` alone unless `--scope` names more:

```bash
$C login
$C mcp-login                                   # or: mcp-login --as teammate --scope "mcp:read mcp:write"
$C mcp tools tools/list
$C mcp projects tools/call '{"name":"list_projects","arguments":{}}'
jq .result.structuredContent "$GF_RUN_DIR/mcp/projects.json"
```

`mcp <name> <method> [params-json]` saves `mcp/<name>.request`, `.status`, and `.json` like `api` does.

Database side effects are checked read-only with `db`. Its connection settings are already set, so plain `psql` is not needed:

```bash
$C db "select name, type, status from api_keys" api-keys/db-row.txt
```

## Evidence

Every run writes to `.verify/goodflows/$RUN_ID/`, where `RUN_ID` is `<UTC yyyymmddThhmmssZ>-<short sha>`. `.verify/` is gitignored, so evidence is never committed. `run.md` holds the full commit SHA, the branch, whether the working tree was clean or dirty (with the changed files), the start time, the URL, and the database. Record each feature or sub-feature you drive, each scenario of the set, any feature map drift you found, then the outcome:

```bash
$C record keys-create "API keys page → Create key (empty state)" pass api-keys/03-token-shown.png api/me-active.json
$C result 1 passed api-keys/03-token-shown.png                 # scenario 1 of the set
$C result 2 failed --step 3 --reason "No token modal" api-keys/04-no-modal.png
$C result 3 not_run --reason "Needs a second account"
$C drift "api-keys.md: #empty-new-key-btn is now #create-first-key"
$C finish pass "one-line summary"      # or fail / partial
```

`record` takes a feature ID (a file name in `features/`) or a sub-feature ID from a file's `Sub-features` list, and refuses any other ID. `result` takes a scenario ID of the set; evidence paths are relative to the run folder and must exist. Recording a scenario again replaces its earlier result. A feature recorded more than once is failed when any of its drives failed.

`finish` writes the `verify-run-notes/1` YAML front matter at the top of `run.md`, which `goodflows cr runs upload` reads: the set's path and SHA-256, the commit, branch, dirty flag and changed files, the start and finish times, one result per scenario of the set (a scenario with no `result` is `not_run`), one entry per driven feature, and the drift. Running `finish` again rewrites the front matter and the outcome. For a run that graded a scenario set, `finish` also runs `goodflows cr validate "$GF_RUN_DIR"` and fails when it reports errors; fix them and finish again, then upload:

```bash
goodflows cr runs upload "$GF_RUN_DIR"
```

A run launched without a scenario set is local evidence only: it has no `scenarios.md`, so `goodflows cr validate` fails with `has no scenarios.md` and it cannot be uploaded. `finish` says so instead of validating. To count a run toward a change request, write the set first and launch with `--scenarios`.

Keep screenshots, ARIA snapshots (`$C browser snapshot -s '<selector>' > file.aria.txt`), API responses, and `db` output in per-feature folders. `server.log` and `ecto-setup.log` are already there.

`.verify/` is gitignored, so a user or another thread cannot open files there. Before you show or send a screenshot, copy it to `.amp/in/artifacts/<feature>/` and use that absolute path. Build paths from `$GF_RUN_DIR` instead of retyping the run ID, which has a literal `T` between date and time.

Proof standards:

- Drive the real user path: dashboard clicks, API calls, and goodflows CLI commands. Do not call context functions with `mix run`, insert rows, or mint keys yourself. The seeded people, the `verify-cli` and `verify-member` keys and `$C role` are setup, not proof; a proof of the API keys feature creates its keys in the UI.
- Capture the action and the resulting state: the form before submit, the modal or flash after, and a second view (a reloaded table, an API call, or a `db` row).
- Check side effects next to what is visible: a key that shows `Revoked` must also return 401 from the API.
- A refusal needs a second view too: after a rejected sign-in, open a protected page and see it redirect to `/users/log-in`. An error flash and no `Log out` link look the same for any signed-out visitor.
- The dev server sends mail to the in-memory Swoosh mailbox at `$GF_URL/dev/mailbox`. That is the production mail boundary, so magic-link and registration mail is read there, never faked. Mailed links say `localhost`; open them with `127.0.0.1` so they use the browser session's cookies.
- Never paste full `sk_` tokens into `run.md` or the reply. The run database is dropped at cleanup, so any captured token, `verify-cli` and `verify-member` included, is dead afterwards. `cli.env` and `member.env` stay in the evidence folder under `.verify/`, which is never committed or uploaded.

## Cleanup

```bash
$C cleanup
```

It closes this run's browser sessions (each person's), sends TERM and then KILL to the server's and the object store's process groups (the ones launch started under `setsid`, never anything matched by name), drops the run database and its object store folder unless a later `launch --on-db` took them, and removes the run's `--at` worktree. It then appends a `Cleaned up` line to `run.md`. It never removes `.verify/`. Run it after failed attempts too. If the shell lost `RUN_ID`, pick it from `ls .verify/goodflows/` and `export RUN_ID=<id>` before cleaning up. `cleanup` refuses a folder with no `instance.env`, such as one left by a launch that was killed mid-way; it started no server, so delete that folder by hand.

## Helpers

- `scripts/control-goodflows` runs as shown above. With no arguments it prints its usage.
- `scripts/object-store <port> <dir> [<origin>...]` is the run's local S3-compatible store, which launch starts with the run's dashboard origins (`http://127.0.0.1:<port>` and `http://localhost:<port>`). It handles path-style `PUT`, `HEAD`, `GET` and `DELETE`, and answers CORS preflights from those origins for `PUT`, `GET` and `HEAD` with the `content-type` and `x-amz-checksum-sha256` headers, as a bucket's CORS rule does, so the change editor's browser uploads work. To make uploads fail, stop it with `kill $GF_STORE_PID` (from `instance.env`); to start it again, run it with the same arguments under `setsid` and append the new `GF_STORE_PID=` to `instance.env`, so cleanup stops it. Like S3, it refuses a body whose SHA-256 differs from the signed `x-amz-checksum-sha256` header (`400`), an expired presigned URL (`403`), and a presigned `PUT` missing a header its `X-Amz-SignedHeaders` names (`403`). Like S3, it answers a `GET` or `HEAD` whose query has `response-content-type` or `response-content-disposition` with those as its `Content-Type` and `Content-Disposition`, so a non-image artifact's download link arrives as an `application/octet-stream` attachment. It checks no signatures otherwise and answers `501` to multipart uploads, so cache entries that need multipart cannot be uploaded to it.
- `scripts/webhook-receiver <port> <log.jsonl>` is a loopback HTTP receiver for webhook deliveries that logs every request and answers from a script. A scripted answer with `"delay_ms"` is sent that many milliseconds late, such as `{"status": 200, "delay_ms": 5000}` for a ping whose success arrives after a re-registration. Run it as an orb service; [Project event webhooks](features/project-webhooks.md) shows how to drive it.
- `scripts/e2e-cli-smoke.sh` at the repository root is the separate CLI upload smoke. It starts its own server on port 4123.
