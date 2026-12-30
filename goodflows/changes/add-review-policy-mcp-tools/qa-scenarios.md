---
format: qa-scenarios/2
source: intent
change: "add-review-policy-mcp-tools"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "An owner reads and replaces the policy"
    priority: must
    covers:
      - {capability: "review-policy", requirement: "get_review_policy reads the policy over MCP", implied: true}
      - {capability: "review-policy", requirement: "set_review_policy writes the policy over MCP", implied: true}
      - {capability: "review-policy", requirement: "Writing creates a new immutable version", implied: true}
  - id: 2
    name: "Refused writes store nothing"
    priority: must
    covers:
      - {capability: "review-policy", requirement: "set_review_policy writes the policy over MCP", implied: true}
      - {capability: "review-policy", requirement: "MCP policy writes keep the API's input limits", implied: true}
  - id: 3
    name: "The policy scope is asked for and shown"
    priority: must
    covers:
      - {capability: "review-policy", requirement: "Policy writes over MCP need the mcp:policy scope", implied: true}
      - {capability: "review-policy", requirement: "A client gets mcp:policy only by asking for it", implied: true}
---

# QA: add-review-policy-mcp-tools

Run against the isolated server the verify skill launches. Get each token through the server's OAuth flow, with PKCE and the consent screen in the run's browser. Use the seeded local client, except in scenario 3, which registers its own client at `/oauth/register` because the server remembers a registered client's consent. `user@example.com` owns Acme Corp and is a plain member of Globex Industries. Call the tools with `curl` at each account's MCP endpoint, on a project of that account.

## Scenarios

### 1. An owner reads and replaces the policy (Must)

1. As the owner of Acme Corp, with all three scopes, call `get_review_policy` on a project with no written policy.
   - Expect: `version` is `0`, and the result equals the API's answer to a private key.
2. Open a draft change request, then call `set_review_policy` with `previous_version` `0`, a policy that sets `size.max_changed_files` to `10`, and a note.
   - Expect: `version` is `1`, with that note, `effective.size.max_changed_files` `10`, and `written_by` the owner. The change request's verdict has `policy_version` `1`.
3. Read the project's events and the stored version.
   - Expect: One `policy_version_created` event with `channel` `mcp`, the owner's `user_id` and `key_id` null. The stored version has no key.
4. Send the step 2 call again, then call `get_review_policy` with `version` `0`.
   - Expect: The repeated call returns version `1` and the history holds one version. The read returns version `0`.
5. Write a valid policy whose arguments are just under 262,144 bytes, then read it.
   - Expect: Both calls return the whole policy.

### 2. Refused writes store nothing (Must)

1. As the plain member of Globex Industries, with all three scopes, call `get_review_policy`, then `set_review_policy` with a valid policy.
   - Expect: The read succeeds. The write is a tool error about the member's role, and it does not mention review items.
2. As the owner of Acme Corp, call `set_review_policy` with a stale `previous_version` and a new policy.
   - Expect: A tool error that names the current version.
3. Call it with no `note`, with an extra argument `dry_run`, with an unknown policy section, with `size.max_changed_files` `100000000000000000000`, with U+0000 in the note, and with arguments over 262,144 bytes.
   - Expect: Each is refused, and the unknown section's error is on `policy`, as in the API.
4. Read both projects' policy history and events through the API or the database.
   - Expect: No version or `policy_version_created` event was added by any call in this scenario.

### 3. The policy scope is asked for and shown (Must)

1. Read the server's OAuth metadata, then call the MCP endpoint with no token.
   - Expect: `scopes_supported` holds `mcp:read`, `mcp:write` and `mcp:policy`. The challenge names `mcp:read` and `mcp:write` only.
2. Authorize a client with no `scope`, allow it, and exchange the code.
   - Expect: The consent screen shows two entries, and the token's scope is `mcp:read mcp:write`.
3. With that token, as the owner, call `set_review_policy` with a valid policy.
   - Expect: The call is refused with a challenge naming `mcp:policy`, and the policy version is unchanged.
4. Authorize again for `mcp:read mcp:write`.
   - Expect: No consent screen appears.
5. Authorize again, asking for `mcp:read mcp:policy`.
   - Expect: The consent screen appears with an entry for changing the review policy, and `set_review_policy` works with the new token.
