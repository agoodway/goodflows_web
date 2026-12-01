---
paths:
  - "app/lib/good_flows_web/live/change_request_live/**"
  - "app/lib/good_flows_web/components/change_request_components.ex"
  - "app/test/good_flows_web/live/change_request_live_test.exs"
  - "app/lib/good_flows_web/controllers/verify_run_artifact_controller.ex"
  - "app/test/good_flows_web/controllers/verify_run_artifact_controller_test.exs"
  - ".agents/skills/verify-goodflows/features/change-request-page.md"
  - ".agents/skills/verify-goodflows/features/README.md"
  - "goodflows/changes/withdraw-review-answers/**"
  - "goodflows/changes/archive/*-withdraw-review-answers/**"
  - "goodflows/changes/block-verdict-on-requested-changes/**"
  - "goodflows/changes/archive/*-block-verdict-on-requested-changes/**"
  - "goodflows/changes/reword-scenario-and-claim-review-items/**"
  - "goodflows/changes/archive/*-reword-scenario-and-claim-review-items/**"
  - "goodflows/changes/show-change-request-links/**"
  - "goodflows/changes/archive/*-show-change-request-links/**"
  - "goodflows/specs/change-request-dashboard/**"
  - "goodflows/specs/change-request-review/**"
---

# Change request page

A signed-in member opens a project's change requests from the Projects page and reads one change request: its verdict and why, the review items at the current head, the evidence, and the history. On a draft or open change request the member answers review items here: Approve approves in one click at the head the page showed, its "…" menu offers Approve with note, an approved item offers Unapprove, and Request change opens a dialog that needs a note. An unanswered item of any kind shows `Needs an answer`. Two kinds name these answers for what the reviewer decides: the item grouped under `Confirm scenarios written with the change` offers `Confirm these scenarios`, `Confirm with note…`, `Withdraw confirmation` and `Ask for more scenarios`, and the item grouped under `Check a claim yourself` offers `Confirm the claim` (or `Confirm the claims`), `Confirm with note…`, `Withdraw confirmation` and `Ask for stronger proof`.

## Sub-features

- `crp-detail` shows the change request's number, title, state and verdict in the header (`#header-verdict`), the verdict reasons, and the review items panel (`#review-panel`) with its cleared count (`#review-cleared`). While a reviewer's `Request change` or reject answer is current at the head, the verdict panel shows `#requested-changes`: `Blocked`, `A reviewer asked for changes on <n> item(s)`, and a link to each such item (`#item-<rule>-<digest>`); a change request blocked only by a rule shows no such block. Under the state, verdict and branch badges, a links line (`#header-links`) shows the change request's tickets (`#header-tickets`, one copy button `#header-ticket-<n>` each) and then its threads (`#header-threads`, links that open in a new tab with `rel="noopener noreferrer"`), in stored order, in every state. A change request with no tickets leaves out `#header-tickets`, one with no threads leaves out `#header-threads`, and one with neither has no `#header-links`; the `Tickets:` and `Threads:` labels are `sr-only`. Clicking a ticket copies its exact value and shows a check and `Copied`; when the browser gives no clipboard access, `#header-ticket-<n>-failed` shows a visible `Copy failed` message beside the tag with the value to copy by hand and a `Dismiss copy failure` control. The Details panel (`#details-panel`) lists no tickets or threads.
- `crp-approve` approves an item from the main part of its Approve split button (`#<item>-approve`) with no dialog; the item shows `Approved` and the cleared count rises. On the two reworded kinds the button reads `Confirm these scenarios` or `Confirm the claim(s)` and the item shows `Scenarios confirmed` or `Claim(s) confirmed`.
- `crp-approve-note` opens the Approve menu (`#<item>-approve-menu-trigger`), chooses `Approve with note…` (`Confirm with note…` on the two reworded kinds) (`#<item>-approve-note`), and confirms the answer dialog (`#answer-dialog`) with a note.
- `crp-unapprove` withdraws an approval with `Unapprove` (`Withdraw confirmation` on the two reworded kinds) (`#<item>-unapprove`) with no dialog; the item shows `Needs an answer` and the verdict is recomputed.
- `crp-request-change` opens `Request change` (`Ask for more scenarios` or `Ask for stronger proof` on the two reworded kinds) (`#<item>-request_change`), which refuses an empty note.
- `crp-evidence` expands a scenario row in the QA scenarios panel (`#qa-panel`, `Show details for <id>`) and links each evidence file of a counted verify run to `/dashboard/accounts/<account-slug>/projects/<slug>/verify-runs/<run_id>/artifacts/<artifact_id>`, which redirects a member to a presigned download of the file.

## How to get to it (user POV)

- From the dashboard sidebar choose `Projects`, then a project's change requests, then a change request number.
- Or open `/dashboard/accounts/<account-slug>/projects/<slug>/change-requests/<number>`.

## Driving it with control-goodflows

Preconditions:

- Baseline state, `$C login` succeeded, and a private key created in the dashboard as in [API keys](./api-keys.md), exported as `GF_API_KEY`.
- A project with a change request whose claims call it a one-way door, so it has one review item. With `H=$(printf '%040x' 1)` and `Z=$(printf '%040x' 0)`: `$C api project POST /api/v1/projects '{"slug":"verify-cr","default_branch":"main"}'`, `$C api cr POST /api/v1/projects/verify-cr/change-requests '{"title":"Add login","source_branch":"feat/login"}'`, a `git-facts/1` document for `$H` posted to `.../change-requests/1/git-facts`, and a `change-claims/2` file with `"door":"one_way"` for `$H` posted as `text/markdown` to `.../change-requests/1/claims`.

- **Open the page.** Run `$C browser open "$GF_URL/dashboard/accounts/<account-slug>/projects/verify-cr/change-requests/1"` and `$C browser wait '#review-panel'`. The one-way door item shows `Needs an answer`, an `Approve` split button with a `…` part, and `Request change`; `#review-cleared` reads `0 of 1 cleared`.
- **Approve in one click.** Run `$C browser click 'button[phx-click="approve"]'` and `$C browser wait '[id$="-unapprove"]'`. No dialog opens, the item shows `Approved`, and `#header-verdict` reads `Mergeable`.
- **Unapprove.** Run `$C browser click '[id$="-unapprove"]'` and `$C browser wait 'button[phx-click="approve"]'`. The item shows `Needs an answer`, `#header-verdict` reads `Needs review`, and `$C db "select type, data->>'answer' from project_events where type like 'answer_%' order by id"` lists `answer_recorded` then `answer_withdrawn`.
- **Approve with note.** Run `$C browser click '[id$="-approve-menu-trigger"]'`, `$C browser click '[id$="-approve-note"]'`, `$C browser wait '#answer-dialog'`, fill `#answer_note` with `ok for v1`, then `$C browser click '#answer-confirm'`. The item shows `Approved` with the note.
- **Evidence download.** Needs an object store (the versitygw recipe in [Stored changes API](./stored-changes-api.md)) and a verify run with one evidence file uploaded for the change request's head, as in [Verify runs API](./verify-runs-api.md). Run `$C browser find role button click --name "Show details for 1"`: the expanded row links the evidence file at `…/verify-runs/<run_id>/artifacts/<file>`. `curl -s -D - -o /dev/null -H "cookie: $($C browser cookies get | grep '^_good_flows_key=')"` on that path answers 302 to the object store, and following the `location` returns bytes whose `sha256sum` matches `$C db "select sha256 from verify_run_artifacts"`. The same path with the account's UUID in place of its slug answers 302 to `/dashboard` with `Unable to access this account.`
- **Tickets and threads.** Open a change request with `links`, such as `$C api cr-links POST /api/v1/projects/verify-cr/change-requests '{"title":"Links","source_branch":"feat/links","links":{"tickets":["Lin-42"],"threads":["https://example.com/thread/1"]}}'`, and open its page. `#header-links` sits below the badges with `Lin-42` then the thread. Clicking `#header-ticket-0` sets `data-copy-result="copied"`; a paste into a scratch textarea returns `Lin-42`. Clicking the thread opens a second tab (`$C browser tab list`) whose `document.referrer` is `""` and `window.opener` is `null`. Closing (`.../close`) or merging (`.../merged`) the change request leaves the same line.
- **Proof.** Keep a screenshot of each state and an ARIA snapshot of `#review-panel` (`$C browser snapshot -s '#review-panel'`).

## Gotchas

- A click the pointer still hovers leaves the next button in its hover fill in screenshots; move the mouse away (`$C browser mouse move 10 10`) before capturing.
- The page reloads 500 ms after a project event, so wait for the element the action produces rather than sleeping.
- Chromium on `127.0.0.1` keeps `clipboard-write` granted even after CDP `Browser.setPermission` denies it, so a click still copies. To see the copy failure, open the page on an origin that is not a secure context, such as the host's Docker bridge address (`http://172.17.0.1:<port>`), where `navigator.clipboard` is undefined. `$C login` always uses `$GF_URL`, so sign in there by hand: open `/users/log-in` on that origin, fill `#login_form_password`'s email and password, and choose `Log in only this time`.
- The artifact `location` is a presigned URL, a bearer credential. Keep its query string out of `run.md` and the reply.
