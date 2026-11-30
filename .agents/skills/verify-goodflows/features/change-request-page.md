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
  - "goodflows/specs/change-request-dashboard/**"
  - "goodflows/specs/change-request-review/**"
---

# Change request page

A signed-in member opens a project's change requests from the Projects page and reads one change request: its verdict and why, the review items at the current head, the evidence, and the history. On a draft or open change request the member answers review items here: Approve approves in one click at the head the page showed, its "…" menu offers Approve with note, an approved item offers Unapprove, and Request change opens a dialog that needs a note.

## Sub-features

- `crp-detail` shows the change request's number, title, state and verdict in the header (`#header-verdict`), the verdict reasons, and the review items panel (`#review-panel`) with its cleared count (`#review-cleared`).
- `crp-approve` approves an item from the main part of its Approve split button (`#<item>-approve`) with no dialog; the item shows `Approved` and the cleared count rises.
- `crp-approve-note` opens the Approve menu (`#<item>-approve-menu-trigger`), chooses `Approve with note…` (`#<item>-approve-note`), and confirms the answer dialog (`#answer-dialog`) with a note.
- `crp-unapprove` withdraws an approval with `Unapprove` (`#<item>-unapprove`) with no dialog; the item shows `No answer` and the verdict is recomputed.
- `crp-request-change` opens `Request change` (`#<item>-request_change`), which refuses an empty note.
- `crp-evidence` expands a scenario row in the QA scenarios panel (`#qa-panel`, `Show details for <id>`) and links each evidence file of a counted verify run to `/dashboard/accounts/<account-slug>/projects/<slug>/verify-runs/<run_id>/artifacts/<artifact_id>`, which redirects a member to a presigned download of the file.

## How to get to it (user POV)

- From the dashboard sidebar choose `Projects`, then a project's change requests, then a change request number.
- Or open `/dashboard/accounts/<account-slug>/projects/<slug>/change-requests/<number>`.

## Driving it with control-goodflows

Preconditions:

- Baseline state, `$C login` succeeded, and a private key created in the dashboard as in [API keys](./api-keys.md), exported as `GF_API_KEY`.
- A project with a change request whose claims call it a one-way door, so it has one review item. With `H=$(printf '%040x' 1)` and `Z=$(printf '%040x' 0)`: `$C api project POST /api/v1/projects '{"slug":"verify-cr","default_branch":"main"}'`, `$C api cr POST /api/v1/projects/verify-cr/change-requests '{"title":"Add login","source_branch":"feat/login"}'`, a `git-facts/1` document for `$H` posted to `.../change-requests/1/git-facts`, and a `change-claims/2` file with `"door":"one_way"` for `$H` posted as `text/markdown` to `.../change-requests/1/claims`.

- **Open the page.** Run `$C browser open "$GF_URL/dashboard/accounts/<account-slug>/projects/verify-cr/change-requests/1"` and `$C browser wait '#review-panel'`. The one-way door item shows `No answer`, an `Approve` split button with a `…` part, and `Request change`; `#review-cleared` reads `0 of 1 cleared`.
- **Approve in one click.** Run `$C browser click 'button[phx-click="approve"]'` and `$C browser wait '[id$="-unapprove"]'`. No dialog opens, the item shows `Approved`, and `#header-verdict` reads `Mergeable`.
- **Unapprove.** Run `$C browser click '[id$="-unapprove"]'` and `$C browser wait 'button[phx-click="approve"]'`. The item shows `No answer`, `#header-verdict` reads `Needs review`, and `$C db "select type, data->>'answer' from project_events where type like 'answer_%' order by id"` lists `answer_recorded` then `answer_withdrawn`.
- **Approve with note.** Run `$C browser click '[id$="-approve-menu-trigger"]'`, `$C browser click '[id$="-approve-note"]'`, `$C browser wait '#answer-dialog'`, fill `#answer_note` with `ok for v1`, then `$C browser click '#answer-confirm'`. The item shows `Approved` with the note.
- **Evidence download.** Needs an object store (the versitygw recipe in [Stored changes API](./stored-changes-api.md)) and a verify run with one evidence file uploaded for the change request's head, as in [Verify runs API](./verify-runs-api.md). Run `$C browser find role button click --name "Show details for 1"`: the expanded row links the evidence file at `…/verify-runs/<run_id>/artifacts/<file>`. `curl -s -D - -o /dev/null -H "cookie: $($C browser cookies get | grep '^_good_flows_key=')"` on that path answers 302 to the object store, and following the `location` returns bytes whose `sha256sum` matches `$C db "select sha256 from verify_run_artifacts"`. The same path with the account's UUID in place of its slug answers 302 to `/dashboard` with `Unable to access this account.`
- **Proof.** Keep a screenshot of each state and an ARIA snapshot of `#review-panel` (`$C browser snapshot -s '#review-panel'`).

## Gotchas

- A click the pointer still hovers leaves the next button in its hover fill in screenshots; move the mouse away (`$C browser mouse move 10 10`) before capturing.
- The page reloads 500 ms after a project event, so wait for the element the action produces rather than sleeping.
- The artifact `location` is a presigned URL, a bearer credential. Keep its query string out of `run.md` and the reply.
