---
format: goodflows-change/2
id: add-review-policy-mcp-tools
size: small
door: one_way
capabilities: [orchestrator-decisions, review-policy]
depends_on: []
goals:
  - {id: G1, text: "A member reads the project's review policy from an MCP client"}
  - {id: G2, text: "An owner or admin edits the review policy from an MCP client"}
non_goals:
  - {id: N1, text: "Changing the review policy API, its rules or the policy format"}
  - {id: N2, text: "An MCP tool that lists policy versions"}
anti_goals:
  - {id: A1, text: "A client that is already connected gaining the power to change policy without its member agreeing"}
links:
  threads: ["https://ampcode.com/threads/T-8e29ac23-1dcd-4cd5-9c70-171d73179f78"]
decisions:
  - id: D1
    question: Who may write the policy over MCP?
    answer: Owners and admins of the account.
    by: user
    why: "tbrewer asked for it: \"owners and admins should be able to edit the policy over MCP\"."
    rejected: []
  - id: D2
    question: Which OAuth scope does the write tool need?
    answer: A new scope, mcp:policy.
    by: user
    why: "Accepted recommendation: members agreed to mcp:write as changing change requests and reviews, so policy writes need their own consent."
    rejected: [reuse mcp:write]
  - id: D3
    question: What does a client that asks for no scope get?
    answer: mcp:read and mcp:write, as today, and any other scope only when the member ticks its box. The sign-in challenge names those two as well.
    by: agent
    why: MCP clients ask for what the challenge names, or for every supported scope when it names none, so without this most would ask for policy writes at first sign-in (A1). mcp:decide already works this way.
    rejected: [every scope, leave mcp:policy out of the supported scopes]
  - id: D4
    question: What are the tools called, and what do they take?
    answer: get_review_policy takes project and an optional version. set_review_policy takes project, previous_version, policy and note.
    by: agent
    why: The names follow the other tools, and the fields are the API's.
    rejected: []
  - id: D5
    question: Is the note required over MCP?
    answer: Yes, although the API leaves it optional.
    by: agent
    why: An agent usually makes this write, and the note is the only record of why.
    rejected: [optional, as in the API]
  - id: D6
    question: Who does the history say made an MCP write?
    answer: The signed-in member, with no API key, and the project event has channel mcp.
    by: agent
    why: The other MCP write tools already record it this way.
    rejected: []
  - id: D7
    question: What happens to a policy write that is over the MCP server's own limits?
    answer: The server refuses it before the tool runs, as it refuses any call that large or that deep, and the refusal need not name an argument.
    by: user
    why: "tbrewer answered \"1 yes\" when asked. Found while building: the endpoint stops reading a request at 1,000,000 bytes and answers 413, and the MCP library refuses arguments nested deeper than 64 levels. Library limits on memory and checking time also refuse some calls without naming the argument: on an idle server only calls of more than 380,000 bytes, and on a busy server also large calls within the API's limits."
    rejected: [raise the server's limits for this tool]
  - id: D8
    question: Which scopes does the refusal of a call that lacks its tool's scope name?
    answer: The missing scopes and every MCP scope the token already has, mcp:policy included. Its description names only the missing ones.
    by: user
    why: "Accepted recommendation (\"1 yes\"): add-orchestrator-mcp-tools set this rule for every MCP tool, because some clients replace their scopes with the ones a refusal names."
    rejected: [name only the missing scope, leave out a held mcp:policy the request does not need]
  - id: D9
    question: How does a member give a client mcp:policy?
    answer: With a checkbox on the consent screen, offered to every client as mcp:decide is. It starts ticked only when the client asks for the scope or the member granted it to that client last time.
    by: user
    why: "Accepted recommendation (\"3 yes\"): most MCP clients never ask for a scope the server does not name, and the two scopes that give a client power then work the same way."
    rejected: [only a client that asks for it gets it]
  - id: D10
    question: What if a client asks for mcp:decide alone, and the member unticks it but ticks mcp:policy?
    answer: The client gets mcp:policy alone. Only a request that would grant no scope cannot be allowed.
    by: agent
    why: With one box, unticked meant nothing was left to grant. With two, the member can still have ticked the other on purpose.
    rejected: [refuse until the scope the client asked for is ticked]
left_to_builder:
  - The tools' descriptions and the consent screen's text for mcp:policy, as long as a member can tell it lets the client change the rules that decide whether change requests can merge.
  - The wording of refusals, with the bar that each names the input, role or version at fault and what to do next, and that a refused policy write never talks about answering review items.
  - How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test.
---

## Why

tbrewer wants owners and admins to manage the review policy from an MCP client, where they already answer reviews. Today that takes the CLI or the API.

## Context

The API has routes to read, write and list policy versions. The MCP server has 22 tools and none for the policy. Its scopes are `mcp:read`, `mcp:write` and `mcp:decide`, and none implies another. A member gives `mcp:decide` with a checkbox on the consent screen, which appears at every sign-in. A call without its tool's scope is refused with a challenge that names the scope, so a client can ask its member for it.

Policy writes need an API key today and are recorded as made through the CLI. A stored version can already have no key, so no stored data changes. The API checks the body's size, nesting, integer range, duplicate keys and U+0000 while it reads the HTTP body, before the policy rules run, so an MCP write would skip all of them. An MCP call's arguments arrive already parsed, so the tool cannot see a duplicate key.

## Approaches

- A tool that replaces the whole policy, picked. It keeps the API's rules and its check against overwriting a newer version.
- A tool that changes single settings. Calls are smaller, but it needs merge rules the API does not have.
