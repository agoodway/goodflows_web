## ADDED Requirements

### Requirement: The version route names the server and the CLIs it supports
Refs: D1, D2, D3, D13, D21, G1
`GET /api/v1/version` SHALL answer `200` with a JSON `data` object holding exactly `version` (the server version, `MAJOR.MINOR.PATCH`), `commit`, `built_at` and `minimum_cli_version` (a goodflows CLI release, `MAJOR.MINOR.PATCH`). The OpenAPI document SHALL describe the route and its fields, and SHALL tell clients to ignore fields they do not recognize. The route's description SHALL say that `version` covers the HTTP API under `/api/v1` and not the MCP tools. The document SHALL show that this route needs no API key, and SHALL NOT say that every endpoint requires one.

### Requirement: The version route needs no key and is never cached
Refs: D2, D12
The version route SHALL give the same answer to a request with no API key, a valid key of any type, or an invalid, expired or revoked key. Every response SHALL carry `Cache-Control: no-store`.

### Requirement: The version route reports the build it runs
Refs: D3, D11, D17
`commit` SHALL be the server's `GIT_SHA` environment variable when that is 40 lowercase hex characters, and `built_at` SHALL be its `BUILT_AT` environment variable, given as an RFC 3339 time with an offset and reported in UTC with a `Z` suffix. A value that is missing, empty or malformed SHALL be reported as `null` without affecting the other fields or the server's start. An image built with the `GIT_SHA` and `BUILT_AT` build arguments SHALL run with both variables set to those values.

### Requirement: The server version follows the API
Refs: D4, D5, D20, D21
The server version SHALL start at `1.1.0`, and the OpenAPI document's `info.version` SHALL always equal it. The API is what that document describes under `/api/v1`. An addition to the API, or a lower minimum CLI version, SHALL raise the minor number and reset the patch number. A breaking change to the API, or a higher minimum CLI version, SHALL raise the major number and reset the other two. Any other change SHALL leave the version as it is.

### Requirement: The minimum CLI version is the oldest supported release
Refs: D6, D7, D16, D20, G2
`minimum_cli_version` SHALL start at `0.17.0` and SHALL mean that this release and every newer one are supported: the server neither refuses, nor answers in a way that release misreads, any server command the release has. It SHALL rise only in a change that stops supporting the current minimum, and SHALL go down only to a release shown to be supported. The project's review policy file SHALL require a person's review of a change request that changes it.

### Requirement: The server accepts a CLI older than the minimum
Refs: D8
The server SHALL NOT refuse a request, or change its answer, because of the goodflows CLI version the request names.

### Requirement: CI runs the minimum CLI against the server
Refs: D9, D14, D15, D23, G2
`goodflows run ci` SHALL run the released goodflows CLI named by `minimum_cli_version` against a server of the commit under test, and SHALL fail unless each of these succeeds and the server holds its result: uploading a run, opening and pushing a change request, reading its verdict and review, uploading a scenario set, and creating, pushing, pulling and approving a change. It SHALL fail when it cannot get that release or the archive does not match its published SHA-256. It MAY reuse an archive it already verified against that SHA-256, and SHALL fail when the release's program reports another version. The check SHALL send CLI requests only to a loopback server with data and a key made for the check, and SHALL NOT use the caller's GoodFlows URL, key or `~/.env`.

### Requirement: CI refuses an API change without a higher version
Refs: D5, D10, D18, D19, D22, D24, G2
`goodflows run ci` SHALL fail when the OpenAPI document's routes or fields, or `minimum_cli_version`, differ from those at the comparison commit and the server version is not higher than it was there. The comparison commit is the merge base with origin's default branch. On that branch itself, it is the first parent of a merge commit, and any other commit SHALL pass with nothing to compare. With uncommitted changes, the check SHALL compare the working tree with the merge base of HEAD and that branch. When the comparison commit cannot be found, read or built, the check SHALL fail. Descriptions, summaries, examples, tags, titles, operation ids, schema names, the server address and the order of entries whose order has no meaning SHALL NOT count as differences.
