## ADDED Requirements

### Requirement: get_review_policy reads the policy over MCP
Refs: D4, G1
The MCP tool `get_review_policy` SHALL take `project` and an optional `version`, need the scope `mcp:read`, and return to any member of the account what the API returns to an `sk_` key for that version, or for the current version when none is given, `strict_authorization` included. An unknown project or version SHALL be a tool error.

### Requirement: set_review_policy writes the policy over MCP
Refs: D1, D4, D5, D6, G2
The MCP tool `set_review_policy` SHALL take `project`, `previous_version`, `policy` and `note`, all required, SHALL refuse any other argument, and SHALL write the whole policy under the API's validation, retry and version conflict rules, with the same effect on verdicts, returning the version as `get_review_policy` does. It SHALL be allowed only to an owner or admin of the account, checked when the call runs. The version's `policy_version_created` event SHALL have `channel` `mcp`. A refused write SHALL be a tool error that stores nothing and records no event; a version conflict's error SHALL name the current version, and a validation error SHALL name the same paths the API's `422` names, without echoing submitted values.

### Requirement: MCP policy writes keep the API's input limits
Refs: D4, D7
`set_review_policy` SHALL refuse arguments that, as compact JSON, are larger than the API's policy body limit (262,144 bytes by default) or nested deeper than the API allows, any integer the API refuses for its size, and any string or key in `policy` or `note` that holds U+0000. Each of these refusals SHALL name the argument at fault. The exception is a call that meets one of the MCP server's own limits: 1,000,000 bytes for the request as sent, 64 levels of nesting for the arguments, and the memory and time the server has for decoding, holding and checking requests, which calls made at the same time share. The server SHALL refuse such a call before the tool runs, and MAY answer with an HTTP error in place of a tool error and leave the argument out. Duplicate keys SHALL NOT be detected over MCP. Every policy these limits accept SHALL be returned in full by both tools.

### Requirement: Policy writes over MCP need the mcp:policy scope
Refs: D2, D8, G2, A1
`set_review_policy` SHALL need the OAuth scope `mcp:policy`, which SHALL imply no other scope and be implied by none. The server SHALL list it among the scopes it supports, and the consent screen and the dashboard's how-to page SHALL show it as its own entry. A call whose token has another MCP scope but not this one SHALL be refused as other calls without their tool's scope are, naming `mcp:policy`. Access and refresh tokens issued before this change SHALL NOT gain it. A JSON-RPC batch SHALL count as one request that needs the scopes of all its calls, and a `tools/call` that does not name its tool as text SHALL need every MCP scope. When the token has at least one MCP scope, the challenge of a request refused for a tool's scope SHALL name, in `scope`, every scope the request is missing and every MCP scope the token already has, and its description SHALL name only the missing scopes.

### Requirement: Clients are not told to ask for mcp:policy at sign-in
Refs: D3, A1
An OAuth authorization request that names no scope SHALL be treated as asking for `mcp:read` and `mcp:write`. The MCP endpoint's challenge to a request with no valid token, or with a token that has no MCP scope, SHALL name `mcp:read` and `mcp:write` and SHALL NOT name `mcp:policy`.

### Requirement: The member chooses mcp:policy on the consent screen
Refs: D9, A1
The consent screen SHALL offer `mcp:policy` as a checkbox of its own for every client, under the same rules as the `mcp:decide` checkbox: when it starts ticked, when an earlier choice counts, and what the issued and refreshed tokens carry. The two boxes SHALL be independent: choosing or remembering one SHALL NOT change the other.

## MODIFIED Requirements

### Requirement: Writing creates a new immutable version
Refs: D6
A valid write SHALL store a new version numbered one above the current one, starting at `1`, and respond `201`. Each version MUST store the document, the membership, the key (none for a write made over MCP), the time, the `previous_version` and the optional `note` (1 to 1,024 UTF-8 bytes). Versions MUST NOT be updated or deleted through the API, and their numbers are never reused.

#### Scenario: First version
- **WHEN** an admin writes the first policy of a project with `note` `Require ci`
- **THEN** the API responds `201` with `version` `1`, `previous_version` `0`, `note` `Require ci`, and `written_by.user_id` equal to the admin's user id

#### Scenario: Show an old version
- **WHEN** a project has versions `1` and `2` and a client shows version `1`
- **THEN** the API responds `200` with the document as written in version `1`

#### Scenario: Unknown version
- **WHEN** a client shows version `9` of a project whose current version is `2`
- **THEN** the API responds `404`
