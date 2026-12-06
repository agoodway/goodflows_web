---
paths:
  - "app/lib/good_flows_web/live/api_key_live/**"
  - "app/lib/good_flows/accounts/api_key.ex"
  - "app/lib/good_flows_web/plugs/api_auth.ex"
  - "app/lib/good_flows_web/controllers/api/v1/me_controller.ex"
  - "app/lib/good_flows_web/schemas/me_response.ex"
  - "app/test/good_flows_web/live/api_key_live_test.exs"
  - "app/test/good_flows_web/plugs/api_auth_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/me_controller_test.exs"
  - "app/test/good_flows/api_keys_test.exs"
  - "app/lib/good_flows_web/router.ex"
  - "app/lib/good_flows_web/controllers/fallback_controller.ex"
  - "app/test/good_flows_web/controllers/api/v1/openapi_test.exs"
  - ".agents/skills/verify-goodflows/features/api-keys.md"
  - "app/lib/good_flows/accounts.ex"
  - "app/lib/good_flows_web/components/layouts.ex"
  - "app/lib/good_flows_web/components/core_components.ex"
  - "app/lib/good_flows_web/controllers/error_json.ex"
---

# API keys

A signed-in user creates an API key for the current account on the API keys page. They see its raw token exactly once, can use it against `/api/v1`, and can revoke it, after which the API refuses it.

## Sub-features

- `keys-empty` shows the `No API keys yet` empty state for an account with no keys.
- `keys-create` creates a named key from the empty state or the header button, and shows the token once.
- `keys-type` distinguishes `Read and write` (`sk_`) keys, which can write, from `Read only` (`pk_`) keys, which get 403 on writes. The `Access` select defaults to `Read only (public key)`.
- `keys-validate` keeps the modal open with an inline error for a blank name or a past expiry.
- `keys-revoke` revokes a key after confirmation. The row shows `Revoked` and the API returns 401.
- `keys-cancel` closes the create or revoke modal with `Cancel`, `Escape`, or a backdrop click, without changing anything.

## How to get to it (user POV)

- Choose `API keys` under `// Developers` in the dashboard sidebar.
- Open `/dashboard/accounts/<account-slug>/api-keys` directly.
- In the empty state, choose `Create key` in the dashed card. Once keys exist, choose `Create key` in the page header.

## Driving it with control-goodflows

Preconditions:

- Baseline state, and `$C login` succeeded.
- The user has no API keys in Acme Corp (true for a fresh launch). The teammate's `verify-cli` key is not theirs, so it does not show on their API keys page.

- **Open the page.** Run `$C browser open "$GF_URL/dashboard"`, `$C browser wait --url '**/dashboard/accounts/*'`, `$C browser click '#sidebar a[href$="/api-keys"]'`, `$C browser wait '#api-keys-empty'`, and `$C browser wait --fn "document.querySelector('[data-phx-main]')?.classList.contains('phx-connected')"` (see Gotchas). The heading reads `API keys` and the card reads `No API keys yet`.
- **Open the create modal.** Run `$C browser click '#empty-new-key-btn'` and `$C browser wait '#create-key-form'`. A dialog titled `Create API key` shows `Name` (`#api_key_name`), `Access` (`#api_key_type`, options `Read only (public key)` and `Read and write (private key)`), and `Expires at (UTC, optional)` (`#api_key_expires_at`). `$C browser press Escape` closes it with nothing stored.
- **Validation.** Reopen the dialog and submit it with an empty name: `can't be blank` appears and the dialog stays open. Fill a name, set a past expiry (see Gotchas), and submit: `must be in the future` appears and no row is stored.
- **Fill and submit.** Run `$C browser fill '#api_key_name' "verify-private"`, `$C browser select '#api_key_type' private`, then `$C browser click '#create-key-form button[type=submit]'` and `$C browser wait '#token-display-modal'`. The `Your new API key` dialog shows a token starting with `sk_`, with the warning `Copy the key now. It is not shown again.`
- **Use the key.** Run `export GF_API_KEY="$($C browser get value '#token-value')"` and `$C api me-active GET /api/v1/me`. The result is HTTP 200, with `data.api_key.name` set to `verify-private`, `type` set to `private`, and `account.name` set to `Acme Corp`.
- **Dismiss and see the row.** Run `$C browser click '#dismiss-token-btn'`, then `$C browser snapshot -s '#api-keys' > "$GF_RUN_DIR/api-keys/table.aria.txt"`. One row (`api_keys-<uuid>`) shows `verify-private`, `Read and write`, the token prefix followed by `…`, `Active`, and a `Revoke` button. The full token appears nowhere on the page.
- **Public key cannot write.** Create a second key named `verify-public` through `#new-key-btn`, leaving `Access` at `Read only (public key)`, export its `pk_` token, and run `$C api public-write POST /api/v1/projects '{"slug":"verify-public"}'`. The result is HTTP 403, and `$C api public-read GET /api/v1/projects` returns 200.
- **Revoke.** Run `$C browser find role button click --name "Revoke verify-private"`, then `$C browser wait '#revoke-confirm-modal'`. `$C browser press Escape` closes it with the key still `Active`. Open it again, run `$C browser click '#revoke-confirm-modal-confirm'` (`Revoke key`) and `$C browser wait --text "API key revoked."`. The `verify-private` row's status reads `Revoked` and it no longer has a `Revoke` button. `verify-public` stays `Active`.
- **Revoked key is refused.** With `GF_API_KEY` set to the `verify-private` token, run `$C api me-revoked GET /api/v1/me`. The result is HTTP 401 with `Unauthorized - valid API key required`.
- **Proof.** Run `$C db "select k.name, k.type, k.status from api_keys k join account_users au on au.id = k.account_user_id join users u on u.id = au.user_id where u.email = 'user@example.com' order by k.inserted_at" api-keys/db-rows.txt` (the teammate's `verify-cli` key is not on this page). Rows match the table, and the revoked key reads `revoked`. Keep screenshots of the empty state, the filled form, the token dialog, the table, the revoke confirmation, and the revoked table.

## Gotchas

- The sidebar's `API keys` link is a plain `href`, so it loads the page from scratch. `#api-keys-empty` is in the static render, before LiveView connects, and a click on `#empty-new-key-btn` in that window is dropped: in a proof run the first click was lost 4 times of 4, and the dialog never opened. Wait for `phx-connected` on `[data-phx-main]` as the first step does; with that wait it opened 3 times of 3. The same holds for any `phx-click` right after a full page load.
- `find role button --name "Create key"` matches both the page button and the modal's submit, and the open modal covers the page button. Submit with `#create-key-form button[type=submit]`.
- The empty state's button is `#empty-new-key-btn`, and once a key exists the header's button is `#new-key-btn`. The combined selector `'#empty-new-key-btn, #new-key-btn'` opens the modal in either state once the page is connected (6 times of 6 in a proof run). An earlier run where it failed had clicked before LiveView connected, the race described above.
- The token is only readable while `#token-display-modal` is open. Export it before choosing `Done`; it cannot be recovered afterwards.
- Revoking a row updates the stream in place: the `Last used` cell shows a time when the key was used before it was revoked. Assert the `Status` cell, not the column positions.
- `Revoke` buttons are `revoke-<uuid>` with the accessible name `Revoke <key name>`. New keys go to the top of the table, so the first `revoke-` button is the newest key. Pick the button by name. `button[id^="revoke-"]` also matches `#revoke-confirm-modal` while it is open.
- The `Copy API key` button writes to the browser clipboard, which headless Chromium may deny. The button text changing to `Copy failed` there is not a product failure. Read `#token-value` instead.
- `Expires at` is UTC. A past time fails validation with `must be in the future`.
- `$C browser fill` cannot set the `datetime-local` expiry field: the value stays empty and the key is created without an expiry. Set it with `$C browser eval "(() => { const el = document.querySelector('#api_key_expires_at'); el.value = '2020-01-01T00:00'; el.dispatchEvent(new Event('input', {bubbles: true})); return el.value })()"`, and check it with `$C browser get value '#api_key_expires_at'` before submitting.
- Keys are per membership. The page lists and revokes only the signed-in person's own keys in that account: `$C login --as teammate` shows `verify-cli`, which a scenario may revoke there.
- A key made while the dashboard shows Globex Industries is a member's key, which cannot write projects (see [Projects API](./projects-api.md)).
