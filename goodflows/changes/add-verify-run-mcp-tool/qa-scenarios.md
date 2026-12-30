---
format: qa-scenarios/2
source: intent
change: "add-verify-run-mcp-tool"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Open a passed scenario's evidence over MCP"
    priority: must
    covers:
      - capability: "verify-runs"
        requirement: "MCP clients read a verify run"
        implied: true
  - id: 2
    name: "Narrow a run the same way over the API and MCP"
    priority: must
    covers:
      - capability: "verify-runs"
        requirement: "A shown run can be narrowed by scenario and result"
        implied: true
      - capability: "verify-runs"
        requirement: "MCP clients read a verify run"
        implied: true
  - id: 3
    name: "Refuse wrong values, other accounts and missing scope"
    priority: must
    covers:
      - capability: "verify-runs"
        requirement: "A shown run can be narrowed by scenario and result"
        implied: true
      - capability: "verify-runs"
        requirement: "MCP clients read a verify run"
        implied: true
  - id: 4
    name: "Refuse a run that is too large, then read one scenario of it"
    priority: must
    covers:
      - capability: "verify-runs"
        requirement: "A verify run too large for one MCP message is refused"
        implied: true
  - id: 5
    name: "Keep a public key's view hidden when it filters"
    priority: must
    covers:
      - capability: "verify-runs"
        requirement: "A shown run can be narrowed by scenario and result"
        implied: true
  - id: 6
    name: "Refuse MCP requests that are not JSON or lack the tool's scope"
    priority: must
    covers:
      - capability: "verify-runs"
        requirement: "MCP requests are JSON"
        implied: true
---

# QA: add-verify-run-mcp-tool

Run against the isolated server and object store the verify skill launches, with a project `web` of Acme Corp, a private key and a public key of that account, and an MCP token for the same account with the scope `mcp:read`. Store a scenario set with scenarios `1`, `2` and `3`, then upload and commit run R, whose artifacts are `shared.png`, `one.png`, `two.json` and `loose.txt`:

- Scenario `1` passed, with evidence `one.png` and `shared.png`.
- Scenario `2` failed, with a failed step, a reason, and evidence `two.json` and `shared.png`.
- Scenario `3` passed, with no evidence.
- No result names `loose.txt`.

## Scenarios

### 1. Open a passed scenario's evidence over MCP (Must)

1. Open the consent screen for an MCP client that asks for `mcp:read`, allow it, and list the MCP tools.
   - Expect: the consent text for `mcp:read` names verify runs and their evidence files. `get_verify_run` is listed and marked read-only.
2. Call `get_verify_run` with project `web` and R's run id.
   - Expect: `data` equals the `data` of the API's show route for R with the private key, apart from the links and their expiry times. All four artifacts have a `download_url` and a `download_url_expires_at` in the future.
3. Fetch the `download_url` of `one.png` without any credentials.
   - Expect: `200`, and the SHA-256 of the bytes equals the one R declares for `one.png`.
4. Search the server's log for the query string of that link.
   - Expect: no match.

### 2. Narrow a run the same way over the API and MCP (Must)

Make each request through the API with the private key and through `get_verify_run`. Both give the results below.

1. Ask for scenario `1`. Over MCP, send the id once as a string and once as an integer.
   - Expect: `document.results` holds only scenario `1`. `document.artifacts` and `artifacts` each hold exactly `shared.png` and `one.png`, with links in `artifacts`. `document.features` and `document.source` are as in the whole run.
2. Ask for result `passed`.
   - Expect: the results are `1` and `3`, and the artifacts are `shared.png` and `one.png`.
3. Ask for result `failed`.
   - Expect: the only result is `2`, and the artifacts are `shared.png` and `two.json`.
4. Ask for scenario `1` with result `failed`, and then for result `not_run`.
   - Expect: both answers succeed with no results and no artifacts.
5. Ask for the run without filters.
   - Expect: three results and four artifacts, including `loose.txt`.

### 3. Refuse wrong values, other accounts and missing scope (Must)

1. Ask the API for scenario `99` of R, then for result `broken`, then for an empty result, then for result `broken` of a run id that is not stored.
   - Expect: `404`, then `422` on `result` three times.
2. Call `get_verify_run` for scenario `99`, for result `broken`, for a run id that is not stored, and for a project that does not exist.
   - Expect: each is a tool error that names the argument at fault, and none holds a link.
3. Upload a run to a project of another account, and call `get_verify_run` for that run id with project `web`.
   - Expect: a tool error, and nothing from that run.
4. Call `get_verify_run` for R with a token that has only `mcp:write`.
   - Expect: `403` `insufficient_scope` that names `mcp:read`.

### 4. Refuse a run that is too large, then read one scenario of it (Must)

1. Store a set of 200 scenarios and upload a run of it in which every scenario failed with a reason of 4,000 characters.
   - Expect: the run is stored as `final`.
2. Call `get_verify_run` for that run without filters.
   - Expect: a tool error that names `scenario`, `result` and the API's show route, and no part of the run.
3. Call it again for scenario `7`.
   - Expect: one result, scenario `7`, with its whole reason.
4. Read the whole run through the API with the private key.
   - Expect: `200` with 200 results.

### 5. Keep a public key's view hidden when it filters (Must)

1. Ask the API for scenario `2` of R with the public key.
   - Expect: `200` with the result `failed`, its `reason` and `failed_step` null, and the artifacts `shared.png` and `two.json` without links.

### 6. Refuse MCP requests that are not JSON or lack the tool's scope (Must)

Open a draft change request in project `web`, and get a second MCP token for the same account with only the scope `mcp:write`.

1. With the `mcp:write` token, send a `close_change_request` call for it as a JSON body three times: with the content type `text/plain`, with `application/x-www-form-urlencoded`, and with no content type.
   - Expect: `415` with `error` `unsupported_media_type` each time. The change request is still a draft.
2. With the `mcp:read` token, send the same call as `application/json` in three forms: on its own, as the only value of a `_json` key, and with an empty `_json` list added beside its other keys.
   - Expect: `403` `insufficient_scope` that names `mcp:write` each time. The change request is still a draft.
3. With the `mcp:write` token, send the call on its own as `application/json; charset=utf-8`.
   - Expect: `200`, and the change request is closed.
