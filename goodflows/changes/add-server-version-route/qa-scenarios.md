---
format: qa-scenarios/2
source: intent
change: "add-server-version-route"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Anyone can read the server version"
    priority: must
    covers:
      - capability: "server-version"
        requirement: "The version route names the server and the CLIs it supports"
        implied: true
      - capability: "server-version"
        requirement: "The version route needs no key and is never cached"
        implied: true
      - capability: "server-version"
        requirement: "The server version follows the API"
        implied: true
  - id: 2
    name: "The route reports the build it was given"
    priority: must
    covers:
      - capability: "server-version"
        requirement: "The version route reports the build it runs"
        implied: true
  - id: 3
    name: "A malformed build value becomes null"
    priority: must
    covers:
      - capability: "server-version"
        requirement: "The version route reports the build it runs"
        implied: true
  - id: 4
    name: "Changing the minimum CLI needs a person"
    priority: must
    covers:
      - capability: "server-version"
        requirement: "The minimum CLI version is the oldest supported release"
        implied: true
  - id: 5
    name: "A CLI older than the minimum still uploads runs"
    priority: must
    covers:
      - capability: "server-version"
        requirement: "The server accepts a CLI older than the minimum"
        implied: true
  - id: 6
    name: "CI passes for a working minimum and fails for a broken one"
    priority: must
    covers:
      - capability: "server-version"
        requirement: "CI runs the minimum CLI against the server"
        implied: true
      - capability: "server-version"
        requirement: "The minimum CLI version is the oldest supported release"
        implied: true
  - id: 7
    name: "The minimum CLI check never reaches the caller's server"
    priority: must
    covers:
      - capability: "server-version"
        requirement: "CI runs the minimum CLI against the server"
        implied: true
  - id: 8
    name: "CI catches an API change that keeps the version"
    priority: must
    covers:
      - capability: "server-version"
        requirement: "CI refuses an API change without a higher version"
        implied: true
      - capability: "server-version"
        requirement: "The server version follows the API"
        implied: true
  - id: 9
    name: "A built image reports its commit and build time"
    priority: should
    covers:
      - capability: "server-version"
        requirement: "The version route reports the build it runs"
        implied: true
---

# QA: add-server-version-route

Run scenarios 1 to 5 against isolated servers the verify-goodflows skill launches, with each run's own `verify-cli` key. Run scenarios 6 to 8 in a scratch clone of the commit under test whose `origin` is a local bare copy of the repository, so they can move its default branch. Drive those three with shell commands, and save each command's output and exit code in the verify run's folder. Unset `GOODFLOWS_URL` and `GOODFLOWS_API_KEY` for scenarios 6 and 8, so `goodflows run` uploads nothing. Never use the production URL or key.

## Scenarios

### 1. Anyone can read the server version (Must)

Launch the server with `GIT_SHA` and `BUILT_AT` unset.

1. Send `GET /api/v1/version` with no `Authorization` header.
   - Expect: Status `200` and a `Cache-Control` header of `no-store`.
   - Expect: `data` has exactly four keys: `version` is `1.1.0`, `minimum_cli_version` is `0.17.0`, and `commit` and `built_at` are `null`.
2. Send the same request with the run's `verify-cli` key, then with `Authorization: Bearer sk_wrong`.
   - Expect: Both answer `200` with the same body as step 1.
3. Mint a cache key with `POST /api/v1/projects/<project>/cache-keys`, send the request with it, revoke the key, and send the request again.
   - Expect: Both answer `200` with the same body as step 1.
4. Fetch `/api/v1/openapi`.
   - Expect: `info.version` is `1.1.0`, and `paths` has `/api/v1/version` with a `get` operation whose response describes the four fields and which has no security requirement.
   - Expect: The operation's description says that the version covers the HTTP API and not the MCP tools.

### 2. The route reports the build it was given (Must)

1. Launch the server with `GIT_SHA=71e3f4c2f13028bd22299e524d8179dd7a16ed6c` and `BUILT_AT=2026-12-27T10:00:00-05:00` in its environment, and send `GET /api/v1/version`.
   - Expect: `commit` is that SHA, and `built_at` is the UTC time `2026-12-27T15:00:00Z`.

### 3. A malformed build value becomes null (Must)

1. Launch the server with `GIT_SHA=main` and `BUILT_AT=2026-12-27T15:00:00Z`, and send `GET /api/v1/version`.
   - Expect: Status `200`, `commit` is `null`, and `built_at` is `2026-12-27T15:00:00Z`.
2. Launch the server with `GIT_SHA=71e3f4c2f13028bd22299e524d8179dd7a16ed6c` and `BUILT_AT=yesterday`, and send the request again.
   - Expect: Status `200`, `commit` is that SHA, and `built_at` is `null`.

### 4. Changing the minimum CLI needs a person (Must)

1. On the launched server, create a project and store this commit's `goodflows/review-policy.toml` as its review policy, with the run's own key.
   - Expect: The server stores the policy as version 1.
2. In a scratch clone that reports to that project, commit a change that only raises the minimum CLI version, open a change request for it, and read its verdict.
   - Expect: The verdict's reasons include a path rule with outcome `needs_review` that names the file holding the minimum.
3. On another branch, commit a change that only raises the server version, open a change request for it, and read its verdict.
   - Expect: No path rule reason names the file holding the minimum.

### 5. A CLI older than the minimum still uploads runs (Must)

1. Download the goodflows 0.7.0 release and check it against its published SHA-256.
   - Expect: The checksum matches, and `goodflows --version` prints `0.7.0`.
2. In a scratch checkout with `history = true`, run a one-job workflow with that CLI against the launched server.
   - Expect: The CLI exits `0`, and `GET /api/v1/projects/<project>/workflow-runs` lists the run.

### 6. CI passes for a working minimum and fails for a broken one (Must)

1. Run the `ci` workflow's minimum CLI check on the unchanged commit.
   - Expect: It exits `0`.
2. Set the minimum to `0.16.0`, which cannot create or push a change on this server, and run the check again.
   - Expect: It exits non-zero and names the change step that failed, either creating the change or pushing it.
3. Set the minimum to `0.99.0`, which was never released, and run the check again.
   - Expect: It exits non-zero and names the release it could not get.

### 7. The minimum CLI check never reaches the caller's server (Must)

1. Start a loopback listener that logs each request's method and path. Run the minimum CLI check's own command, outside `goodflows run`, with `GOODFLOWS_URL` naming that listener, `GOODFLOWS_API_KEY=sk_decoy`, and a `HOME` whose `.env` sets the same two values. Set `MIX_HOME` and `HEX_HOME` to the real home's `.mix` and `.hex`, so only the GoodFlows settings are decoys.
   - Expect: The check exits `0`, and the listener logged no request.

### 8. CI catches an API change that keeps the version (Must)

1. Run the `ci` workflow's version check on the unchanged commit.
   - Expect: It exits `0`.
2. Set the bare `origin`'s default branch to that commit and fetch it. On a new branch from it, add an optional field to one response schema, commit, and run the check.
   - Expect: It exits non-zero and says the API changed while the version stayed at `1.1.0`.
3. Raise the server version to `1.2.0` and commit. Add a second optional field, commit, and run the check.
   - Expect: It exits `0`.
4. On a new branch from the same start, change only the description of one route, commit, and run the check.
   - Expect: It exits `0`.
5. On a new branch from the same start, change only the minimum CLI version, commit, and run the check.
   - Expect: It exits non-zero and names the minimum CLI version.
6. Fast-forward the default branch to step 3's branch, push it to the bare `origin`, and run the check on it.
   - Expect: It exits `0`.
7. On a new branch from the same start, add an optional field to another schema and raise the server version to `1.2.0`. Merge it into the default branch with a merge commit, push, and run the check there.
   - Expect: It exits non-zero and says the API changed while the version stayed at `1.2.0`.

### 9. A built image reports its commit and build time (Should)

This is a Should because the verify skill does not build Docker images.

1. Build the image with `GIT_SHA` and `BUILT_AT` build arguments, following the repository's image build instructions, run it, and send `GET /api/v1/version`.
   - Expect: `commit` and `built_at` are the values passed to the build.

## Regression checks

- `GET /api/v1/openapi` and `/api/v1/docs` still answer `200` without a key.
- `GET /api/v1/projects` still answers `401` without a key.
