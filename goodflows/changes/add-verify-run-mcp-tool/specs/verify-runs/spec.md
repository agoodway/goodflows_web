## ADDED Requirements

### Requirement: A shown run can be narrowed by scenario and result
Refs: D2, D3, D6, D7, D8, D10, G2
`GET /api/v1/projects/:project/verify-runs/:run_id` SHALL accept the optional query parameters `scenario`, a scenario id compared in string form, and `result`, one of `passed`, `failed` or `not_run`. A result matches when it meets every parameter given. With either parameter, `document.results` SHALL hold only the matching results, and `document.artifacts` and `artifacts` SHALL hold only the artifacts that a matching result names in `evidence`, each once. Every other field SHALL be as without parameters, and so SHALL the order of each list. A `scenario` that is not in the run SHALL be `404`. Parameters that match no result of a run that has the scenario SHALL return the three lists empty with `200`. A `result` that is empty or any other value SHALL be `422` on `result`, whether or not the run or the scenario exists. Without parameters the response SHALL NOT change. A `pk_` key SHALL be able to use both parameters, with the same fields hidden and links withheld as without them. The OpenAPI document SHALL describe both parameters and the `422` on `result`.

### Requirement: MCP clients read a verify run
Refs: D1, D2, D3, D4, D9, D11, D12, D14, G1, G2
The MCP tool `get_verify_run` SHALL take `project` and `run_id`, and optionally `scenario` and `result`. `scenario` SHALL be accepted as a string or a positive integer, and `1` and `"1"` SHALL name the same scenario. The tool SHALL need the scope `mcp:read`, be marked read-only, and return what the show route returns to an `sk_` key of the account for the same values, including `download_url` and `download_url_expires_at`. The tool's description SHALL tell clients to read runs one at a time, to send each call on its own and not in a JSON-RPC batch, and to repeat a call that the server could not answer. Whatever the route refuses with `404` or `422` SHALL be a tool error. The consent screen's text for `mcp:read` SHALL name verify runs and their evidence files. Links SHALL NOT appear in logs, tool errors or error reports.

### Requirement: A verify run too large for one MCP message is refused
Refs: D5, A1
When the answer of `get_verify_run` does not fit in one MCP message, the tool SHALL return a tool error that suggests `scenario` and `result` and names the API's show route as another way to read the run, and SHALL NOT return part of the answer.

### Requirement: MCP requests are JSON
Refs: D13
A `POST` to `/accounts/:account_slug/mcp` with a usable token of a member SHALL be `415` with `error` `unsupported_media_type`, running no tool, when its `Content-Type` is missing or is neither `application/json` nor `application/*+json`. The scope that is checked SHALL be the scope of the request that runs, whatever form the JSON body has.
