---
format: goodflows-change/2
id: add-orchestrator-mcp-tools
size: small
door: one_way
capabilities: [orchestrator-decisions, stored-changes]
depends_on: []
goals:
  - {id: G1, text: "An orchestrator such as Grok Bot, connected only over MCP, finds changes and builders' questions, approves changes, answers questions and approves merges"}
non_goals:
  - {id: N1, text: "Starting a builder"}
  - {id: N2, text: "The project events feed over MCP; the orchestrator polls the lists"}
  - {id: N3, text: "New limits on what the orchestrator may do"}
  - {id: N4, text: "Creating, pushing or editing changes, or asking questions, over MCP"}
  - {id: N5, text: "Revoking tokens already issued; a choice on the consent screen applies to the sign-in it is made in"}
anti_goals:
  - {id: A1, text: "A client that is already connected gaining the power to approve changes or merges without its member agreeing"}
links:
  threads: ["https://ampcode.com/threads/T-59291b58-480b-4cc5-84ea-bf0e70135bb9"]
decisions:
  - id: D1
    question: Which tools are added, and what are they called?
    answer: list_changes, get_change, move_change, list_questions, answer_question and approve_merge.
    by: user
    why: "Accepted recommendation: they cover what the orchestrator cannot do over MCP today, and the names match the existing tools."
    rejected: []
  - id: D2
    question: Which permission do the deciding tools need?
    answer: move_change, answer_question and approve_merge need a new scope, mcp:decide. The other three need mcp:read.
    by: user
    why: "Accepted recommendation: members agreed to mcp:write as changing change requests and reviews, so approving changes and merges needs its own consent."
    rejected: [reuse mcp:write]
  - id: D3
    question: What does a client that asks for no scope get?
    answer: mcp:read and mcp:write, as today. The sign-in challenge names those two as well. Both OAuth metadata documents list mcp:decide.
    by: agent
    why: Otherwise most clients would ask for mcp:decide at first sign-in (A1). A client that reads the metadata instead of the challenge may still ask for it then, and its member sees it on the consent screen.
    rejected: [every scope the server has, leave mcp:decide out of the metadata]
  - id: D4
    question: Which scopes does the refusal of a call without its tool's scope name?
    answer: The missing scope and the MCP scopes the token already has, for every MCP tool.
    by: agent
    why: Some clients ask for exactly the scopes a refusal names, although the newest MCP specification tells them to keep the ones they have. Naming only the missing one, as today, would cost such a client its access, such as reading or deciding.
    rejected: [only the missing scope, as today]
  - id: D5
    question: Which moves can move_change make?
    answer: Every move the API lets the member make, abandoning included.
    by: agent
    why: The user was told that the orchestrator could also abandon a change or send it back, and wants few rules now.
    rejected: [only the approving move]
  - id: D6
    question: What do the tools take beyond the API's fields?
    answer: get_change takes an optional file, which narrows the files returned to that one. list_questions takes an optional state, open or answered.
    by: agent
    why: A change can hold 2 MiB of text and an MCP message holds 1 MiB, and the orchestrator mostly wants open questions.
    rejected: [return paths only and make every file its own call]
  - id: D7
    question: What do the six tools do with an argument they do not define?
    answer: Refuse the call.
    by: agent
    why: A misspelled filter would return every change as if it had worked, and a misspelled note would be lost on a decision that is hard to take back.
    rejected: [ignore it, as the existing MCP tools do]
  - id: D8
    question: How does a member give a client mcp:decide?
    answer: With a checkbox on the consent screen, shown for every client whatever it asked for, and unticked unless the client asked for mcp:decide or the member's last choice for that client ticks it (D9).
    by: user
    why: "Accepted recommendation: Grok Bot may never ask for the scope itself, and a member should be able to refuse it without refusing the client."
    rejected: [show it only when the client asks, name mcp:decide in the first sign-in challenge]
  - id: D9
    question: When is the consent screen shown?
    answer: At every sign-in, also for a client the member allowed before. The checkbox starts ticked when the client asks for mcp:decide, or when the member granted it the last time they allowed that client for that account. An earlier choice never ticks it for the shared local client, which any program on a computer can use.
    by: agent
    why: Today a client allowed once skips the screen, so a member could neither give a connected client mcp:decide nor take it back. A refreshed token needs no sign-in, so the screen stays rare.
    rejected: [skip the screen for a client allowed before, skip it only for clients that hold mcp:decide]
  - id: D10
    question: What if the client asked only for mcp:decide and the member unticks it?
    answer: The member cannot allow the request until the box is ticked, and can still deny it.
    by: agent
    why: Nothing is left to grant, and an empty list of scopes means the default ones today.
    rejected: [grant the default scopes]
  - id: D11
    question: Which scopes does a refreshed token get when the refresh names scopes?
    answer: The scopes the member granted, whatever the refresh names.
    by: agent
    why: The granted scopes can now differ from the ones the client asked for. Today a client that repeats its original request on refresh would lose mcp:decide the member ticked, or be refused because the member unticked it.
    rejected: [narrow or refuse by the scopes the refresh names, as today]
left_to_builder:
  - The tools' descriptions and the consent screen's text for mcp:decide, as long as a member can tell that it lets the client approve changes and merges and answer builders' questions as them, and that unticking it applies to this sign-in and does not end access the client already has.
  - The consent screen's text for mcp:read, as long as a member can tell that it also lets the client read stored changes and builders' questions.
  - The how-to page's layout for mcp:decide.
  - How a release brings in the new scope, with the bar that allowing it works once the new release serves requests, also in a rolling deploy with several nodes, with no manual step.
  - The wording of refusals, with the bar that each names the input, state or policy setting at fault and what to do next.
  - How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test.
---

## Why

tbrewer wants Grok Bot to orchestrate changes while Amp orbs and other cloud agents build them. Grok Bot reaches GoodFlows over MCP. The server already lets a project name an orchestrator and limits what it decides, but only the API and the dashboard offer those decisions.

## Context

The MCP server has 13 tools for projects, change requests, reviews and workflow runs. Through them an orchestrator can answer review items, scenario set approvals included. None reads or moves a stored change, reads or answers a builder's question, or approves a merge.

An MCP tool acts as the member who signed in, with no API key, so the orchestrator must sign in with its own plain-member account for its limits to apply. The code behind the API already checks those limits for any member, whichever way the call came in.

An authorization request that names no scope gets every scope the server has today. The consent screen lists the scopes the client asked for, and the member allows or denies all of them. A client that registered itself skips the screen when the member already allowed it the scopes it asks for; the shared local client never does.

OAuth lets a server grant other scopes than the client asked for when the token response names them, which it does today. Granting a scope the client did not ask for has not been tried with Grok Bot.

`add-review-policy-mcp-tools`, `add-verify-run-mcp-tool`, `add-ci-health` and `add-code-review-records` also add MCP tools, and the first adds a scope under the same default rule. This change needs none of them, and none needs it; the ones that land later fit their tool and scope lists to what is there. Two steps in scenario 3 of `add-review-policy-mcp-tools` have to change if this change lands first: step 2 expects a consent screen with two entries, and D8 adds the checkbox; step 4 expects no consent screen at a second sign-in, which D9 ends. `add-project-archiving` makes every MCP write tool refuse an archived project. Whichever of it and this change lands second makes the three deciding tools refuse one too.

## Approaches

- **One tool per action, over the existing rules (picked).** Reads and decisions can be allowed separately, and each tool's inputs are described to the model.
- **One generic tool that calls any API route.** Less to add, but a member could not allow reading without allowing decisions.
