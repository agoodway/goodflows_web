## ADDED Requirements

### Requirement: Changes are listed and read over MCP
Refs: D1, D2, D6, D7, G1
The MCP tool `list_changes` SHALL take `project` and the filters, sorts, `limit` and `cursor` of the change list route, and the MCP tool `get_change` SHALL take `project`, `change_id` and an optional `file`, the path of one of the latest version's files. Both SHALL need the scope `mcp:read` and return to any member of the account what the matching route returns to an `sk_` key. With `file`, `files` SHALL hold only that file and everything else SHALL stay the same; a path the version does not have, and an argument the tool does not define, SHALL be a tool error. A result too large for one MCP message SHALL be a tool error that says how to ask for less: a lower `limit`, or one `file`, with the paths of the version's files. When one `file` is itself too large, the error SHALL say that MCP cannot return it and that the API can.

### Requirement: A change is moved over MCP
Refs: D1, D2, D5, D7, G1
The MCP tool `move_change` SHALL take `project`, `change_id`, `to`, and an optional `version` and `note`, need the scope `mcp:decide`, and make the move as the signed-in member under every rule of the state route. It SHALL return what the route returns. The recorded move SHALL name the member with no key, and its project event SHALL have `channel` `mcp`. An approving move made over MCP SHALL count everywhere as one made over the API does, including for crediting the approval to the change request's scenario set. A refused move, including a call with an argument the tool does not define, SHALL be a tool error that moves nothing and carries the API's error code where the API has one; for a version that fails validation it SHALL also carry the validation errors.
