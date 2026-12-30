---
format: qa-scenarios/2
source: intent
change: "add-orchestrator-mcp-tools"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "The orchestrator finds and approves a change"
    priority: must
    covers:
      - {capability: "stored-changes", requirement: "Changes are listed and read over MCP", implied: true}
      - {capability: "stored-changes", requirement: "A change is moved over MCP", implied: true}
  - id: 2
    name: "The orchestrator answers a question and approves a merge"
    priority: must
    covers:
      - {capability: "orchestrator-decisions", requirement: "Questions are read and answered over MCP", implied: true}
      - {capability: "orchestrator-decisions", requirement: "The orchestrator approves a merge over MCP", implied: true}
  - id: 3
    name: "The deciding tools need their own scope"
    priority: must
    covers:
      - {capability: "orchestrator-decisions", requirement: "Deciding over MCP needs the mcp:decide scope", implied: true}
      - {capability: "orchestrator-decisions", requirement: "Clients are not told to ask for mcp:decide at sign-in", implied: true}
  - id: 4
    name: "The member gives and takes back the deciding scope"
    priority: must
    covers:
      - {capability: "orchestrator-decisions", requirement: "The member chooses mcp:decide on the consent screen", implied: true}
  - id: 5
    name: "Results too large for one message say what to do"
    priority: should
    covers:
      - {capability: "stored-changes", requirement: "Changes are listed and read over MCP", implied: true}
---

# QA: add-orchestrator-mcp-tools

Run against the isolated server the verify skill launches. `member@example.com`, a plain member of Acme Corp, is the orchestrator: name it in the project's review policy with a key of the owner, `user@example.com`, and leave every limit at its default. Get each MCP token through the server's OAuth flow, with PKCE and the consent screen in the run's browser, signed in as the member the step names. Call the tools with `curl` at Acme Corp's MCP endpoint.

## Scenarios

### 1. The orchestrator finds and approves a change (Must)

1. With the owner's key, push two valid changes, one with door `two_way` and one with door `one_way`, and move both to `ready_for_human`. As the orchestrator, with `mcp:read` and `mcp:decide`, call `list_changes` with state `ready_for_human`.
   - Expect: Both changes are listed, and the result equals the list route's answer to a private key with the same filter.
2. Call `get_change` for the two-way change, then again with `file` `qa-scenarios.md`, then with `file` `missing.md`. Call `list_changes` with `status` `ready_for_human`.
   - Expect: The first result equals the change route's answer to a private key. The second has that one file and the same other fields. The third and the `status` call are tool errors.
3. Call `move_change` for the two-way change with `to` `ready_for_agent` and a `version` one above the latest, then with the latest version and an extra argument `dry_run`, then with the latest version alone.
   - Expect: The first is a tool error with `version_conflict` and the second a tool error about `dry_run`; after both, the change is still in `ready_for_human`. The third returns state `ready_for_agent` with that `approved_version`.
4. Read the change's moves and the project's events through the API.
   - Expect: The approving move names the orchestrator with no key, and its event has `channel` `mcp`.
5. Open a change request for the approved change and upload the change's `qa-scenarios.md` with the change's approval.
   - Expect: The scenario set is approved from the change's approval.
6. Call `move_change` to approve the one-way change.
   - Expect: A tool error with `orchestrator_forbidden` that names `orchestrator.approve_changes`. The change stays in `ready_for_human`, and no move or event is added.
7. Call `move_change` to send the one-way change to `backlog`, then to `abandoned`.
   - Expect: Both succeed, and both moves name the orchestrator with no key.
8. With the owner's key, push a third change that breaks a change rule and leave it in `backlog`. As the orchestrator, call `move_change` to send it to `ready_for_human`.
   - Expect: A tool error with `change_invalid` and the validation errors. The change stays in `backlog`.

### 2. The orchestrator answers a question and approves a merge (Must)

1. With the owner's key, open a change request linked to an approved two-way change and post one `ordinary` and one `risky` question on it. As the orchestrator, call `list_questions` with `state` `open`.
   - Expect: Both questions are returned.
2. Call `answer_question` for the ordinary question, then send the same call again, then send a different answer.
   - Expect: The first returns the question answered, with `by_orchestrator` true and `answered_by.key_id` null. The second returns the same answer. The third is a tool error with `already_answered`.
3. Call `answer_question` for the risky question, first with a normal answer, then with U+0000 in `note`.
   - Expect: The first is a tool error with `orchestrator_forbidden`, the second a tool error about `note`. `list_questions` with `state` `open` returns only the risky question.
4. As the owner, with `mcp:decide`, call `approve_merge`.
   - Expect: A tool error with `not_orchestrator`, and the merge approval route returns `data` null.
5. As the orchestrator, call `approve_merge` twice.
   - Expect: Both calls return the same approval, by the orchestrator with no key. The project's events hold one `question_answered` and one `merge_approved`, each with `channel` `mcp`.

### 3. The deciding tools need their own scope (Must)

1. Read the authorization server's and the MCP endpoint's OAuth metadata, then call the MCP endpoint with no token.
   - Expect: `scopes_supported` in both holds `mcp:read`, `mcp:write` and `mcp:decide`. The challenge names `mcp:read` and `mcp:write` only.
2. Register a client, authorize it with no `scope` as the orchestrator, allow it without touching the checkbox, and exchange the code.
   - Expect: The token's scope is `mcp:read mcp:write`.
3. With that token, call each of `move_change`, `answer_question` and `approve_merge` with valid arguments.
   - Expect: Each is refused with `403` `insufficient_scope`, its challenge names `mcp:read`, `mcp:write` and `mcp:decide`, and nothing is stored.
4. Authorize the same client again with the scopes that challenge names, and allow it.
   - Expect: The checkbox for `mcp:decide` starts ticked, and `move_change` and `list_changes` both work with the new token.
5. Authorize the server's seeded local client for `mcp:read mcp:decide`, then call `answer_review_item` with that token.
   - Expect: The call is refused, and its challenge names `mcp:read`, `mcp:write` and `mcp:decide`.
6. Open the dashboard's how-to page.
   - Expect: The page says that `move_change`, `answer_question` and `approve_merge` need `mcp:decide`.

### 4. The member gives and takes back the deciding scope (Must)

1. As the orchestrator, register a client, authorize it with no `scope`, and allow it without touching the checkbox.
   - Expect: The consent screen offers `mcp:decide` unticked, and the token's scope is `mcp:read mcp:write`.
2. Authorize the same client again with no `scope`, tick the checkbox and allow it.
   - Expect: The consent screen appears again with the box unticked. The token response's `scope` holds `mcp:read`, `mcp:write` and `mcp:decide`, and `move_change` works with the new token.
3. Refresh that token with `scope` `mcp:read mcp:write`, then call `move_change` with the refreshed one.
   - Expect: The response's `scope` still holds all three, and the call works.
4. Authorize the same client a third time with no `scope`, untick the checkbox and allow it.
   - Expect: The box starts ticked. The new token's scope is `mcp:read mcp:write`, and `move_change` is refused with it. Refreshing it with `scope` `mcp:read mcp:write mcp:decide` succeeds and returns `mcp:read mcp:write`.
5. Authorize the seeded local client for `mcp:read mcp:decide` and allow it, then authorize it again for `mcp:read`.
   - Expect: The box starts ticked the first time and unticked the second.
6. Authorize the registered client for `mcp:decide` alone and untick the checkbox.
   - Expect: The request cannot be allowed and the client receives no code. After the box is ticked and the request allowed, the token's scope is `mcp:decide`.

### 5. Results too large for one message say what to do (Should)

1. Push a change whose files hold about 1.5 MB of text, with no file over 200 KB, and call `get_change` for it.
   - Expect: A tool error that says to ask for one file and lists the version's file paths.
2. Call `get_change` with `file` `change.md`.
   - Expect: The file's whole text is returned.
3. Push a version with one file of about 900 KB, and call `get_change` with that `file`.
   - Expect: A tool error that says the API can return the file. No part of it is returned.
