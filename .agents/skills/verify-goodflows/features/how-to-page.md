---
paths:
  - "app/lib/good_flows_web/live/how_to_live.ex"
  - "app/test/good_flows_web/live/how_to_live_test.exs"
  - "app/lib/good_flows_web/components/layouts.ex"
  - "app/lib/good_flows_web/router.ex"
  - "app/lib/good_flows/mcp/authorization.ex"
  - ".agents/skills/verify-goodflows/features/how-to-page.md"
---

# How to page

A signed-in user opens `How to` from the dashboard sidebar and reads how to connect tools to the current account: the account's MCP URL and the tools each scope allows, a ready-to-copy setup line or file for six MCP clients, four steps to set up a coding agent with the goodflows CLI, and how to call the JSON API with a key. Every command has a copy button, and the page links to the account's API keys and the API reference. Nothing on the page changes data.

## Sub-features

- `howto-open` opens `/dashboard/accounts/<account-slug>/how-to` from the sidebar's `How to` link, which is then marked `aria-current="page"`. The heading reads `How to`, the subtitle names the account, and the breadcrumb reads `Dashboard / How to`.
- `howto-mcp` shows the account's MCP URL (`#how-to-mcp-url`, ending in `/accounts/<account-slug>/mcp`) with a `Copy MCP URL` button, and lists the tools under `Read (mcp:read)` (`#how-to-scope-mcp-read`), `Write (mcp:write)` (`#how-to-scope-mcp-write`), `Decide (mcp:decide)` (`#how-to-scope-mcp-decide`) and `Review policy (mcp:policy)` (`#how-to-scope-mcp-policy`). `#how-to-decide-note` says which tools need `mcp:decide` and how to give it to a client. It also says that signing in again with the box unticked does not end access the client already has. `#how-to-policy-note` says the same for `set_review_policy` and `mcp:policy`, and that the tool works only for an owner or admin.
- `howto-clients` shows a card for `Amp`, `Claude Code`, `Codex`, `Grok CLI`, `Cursor`, and `ChatGPT`, each with a `Copy <client> setup` button whose payload holds this account's MCP URL. `Codex`, `Grok CLI`, and `Cursor` carry a `Setup guide` badge; the other three do not.
- `howto-agent` lists the four steps `Create a private key` (with `Go to API keys`), `Point the CLI at GoodFlows` (`GOODFLOWS_URL` and `GOODFLOWS_API_KEY`), `Install the agent skills` (`goodflows skills install`), and `Let the agent run CI` (`claude mcp add goodflows-ci -- goodflows mcp`).
- `howto-api` explains the `pk_`, `sk_`, and `ck_` keys, shows a `curl` call to `/api/v1/me`, and links `API reference` (`/api/v1/docs`), `Manage API keys` (the account's API keys page), and `OpenAPI document` (`/api/v1/openapi`).
- `howto-account-scoped` shows the URLs of the account in the URL: opening Globex Industries' page, where the user is a member, shows `/accounts/globex-industries/mcp`, and an unknown slug (`/dashboard/accounts/no-such-account/how-to`) sends them to `/dashboard` with `Unable to access this account.`

## How to get to it (user POV)

- Choose `How to` under `// Developers` in the dashboard sidebar.
- Open `/dashboard/accounts/<account-slug>/how-to`.

## Driving it with control-goodflows

Preconditions:

- Baseline state, and `$C login` succeeded.
- `MCP=${GF_URL/127.0.0.1/localhost}` is set: the page names the server by `localhost`, not `127.0.0.1`.

- **Open.** Run `$C browser open "$GF_URL/dashboard/accounts/acme-corp"`, `$C browser click '#sidebar a[href$="/how-to"]'`, and `$C browser wait '#how-to'`. The URL ends in `/dashboard/accounts/acme-corp/how-to`, `$C browser get text 'nav[aria-label=Breadcrumb]'` reads `Dashboard / How to`, `$C browser get attr '#sidebar a[href$="/how-to"]' aria-current` prints `page`, and the subtitle reads `Connect agents, the goodflows CLI and scripts to Acme Corp.`
- **MCP URL and scopes.** Run `$C browser get attr '#how-to-mcp-url-copy' data-copy-value`. It prints `$MCP/accounts/acme-corp/mcp`. `$C browser get text '#how-to-scope-mcp-read'` lists `list_projects` and no `answer_review_item`; `$C browser get text '#how-to-scope-mcp-write'` lists `answer_review_item`; `$C browser get text '#how-to-scope-mcp-decide'` lists `answer_question`, `approve_merge` and `move_change`. Keep `$C browser snapshot -s '#how-to-mcp' > "$GF_RUN_DIR/how-to/mcp.aria.txt"`.
- **Clients.** For each of `amp`, `claude-code`, `codex`, `grok-cli`, `cursor`, and `chatgpt`, run `$C browser get attr '#how-to-client-<id>-copy' data-copy-value`. Amp prints `amp mcp remote --personal add goodflows $MCP/accounts/acme-corp/mcp --auth oauth`, Claude Code `claude mcp add --transport http goodflows $MCP/accounts/acme-corp/mcp`, Codex `codex mcp add goodflows --url $MCP/accounts/acme-corp/mcp`, and ChatGPT the bare URL. `$C browser get count '#how-to-clients [id$="-guide"]'` prints `3`, one each for `#how-to-client-codex-guide`, `#how-to-client-grok-cli-guide`, and `#how-to-client-cursor-guide`.
- **Agent steps.** `$C browser snapshot -s '#how-to-agents'` lists the four step titles. `$C browser get attr '#how-to-skills-copy' data-copy-value` prints `goodflows skills install`, `$C browser get text '#how-to-env'` reads `export GOODFLOWS_URL=$MCP` and `export GOODFLOWS_API_KEY=sk_…`, and `$C browser get attr '#how-to-local-mcp-copy' data-copy-value` prints `claude mcp add goodflows-ci -- goodflows mcp`.
- **API panel.** `$C browser get attr '#how-to-api-me-copy' data-copy-value` prints `curl -H "Authorization: Bearer $GOODFLOWS_API_KEY" $MCP/api/v1/me`, `$C browser get attr '#how-to-api-spec' href` prints `/api/v1/openapi`, and `$C browser get count '#how-to-api a[href="/api/v1/docs"]'` prints `1`. Run `$C browser click '#how-to-api-keys'`: the URL ends in `/dashboard/accounts/acme-corp/api-keys`.
- **Nothing to submit.** Back on the page, `$C browser get count '#how-to form, #how-to input, #how-to [phx-click]'` prints `0`.
- **Another account.** Run `$C browser open "$GF_URL/dashboard/accounts/globex-industries/how-to"`. `#how-to-mcp-url-copy` now holds `$MCP/accounts/globex-industries/mcp`, and `#how-to-api-keys` links to `/dashboard/accounts/globex-industries/api-keys`. Then open `$GF_URL/dashboard/accounts/no-such-account/how-to`: it lands on `/dashboard` and `$C browser get text '#flash-error'` reads `Unable to access this account.`
- **Proof.** Keep a full-page screenshot of the Acme Corp page with the header and sidebar visible, ARIA snapshots of `#how-to-mcp`, `#how-to-clients`, `#how-to-agents`, and `#how-to-api`, the printed copy values, and a screenshot of the Globex Industries page.

## Gotchas

- The page shows URLs with `localhost`, while the browser runs on `127.0.0.1`. Compare against `$MCP`, not `$GF_URL`.
- Read a copy button's payload from its `data-copy-value` attribute. Clicking it in headless Chromium may announce `Copy failed` instead of `Copied` when clipboard access is denied; that is the browser, not the page.
- The copy buttons have no visible text. Their accessible names are the labels (`Copy MCP URL`, `Copy Amp setup`, `Copy environment`, `Copy command`), and `Copy command` appears three times, so use the `#…-copy` IDs.
- `Go to API keys` (step 1) and `Manage API keys` both lead to the same page as the sidebar's `API keys`. Scope clicks to `#how-to-api-keys` or `#sidebar`.
- A member sees the same page as an owner. There is no role check to drive here.
- The Cursor card shows a `.cursor/mcp.json` file, not a command line.
