---
paths:
  - "app/lib/good_flows_web/live/change_request_live/**"
  - "app/lib/good_flows_web/components/change_request_components.ex"
  - "app/test/good_flows_web/live/change_request_live_test.exs"
  - ".agents/skills/verify-goodflows/features/change-request-page.md"
  - ".agents/skills/verify-goodflows/features/README.md"
  - "goodflows/changes/withdraw-review-answers/**"
  - "goodflows/changes/archive/*-withdraw-review-answers/**"
  - "goodflows/changes/summarize-pending-and-blocked-reasons/**"
  - "goodflows/changes/archive/*-summarize-pending-and-blocked-reasons/**"
  - "goodflows/specs/change-request-dashboard/**"
  - "goodflows/specs/change-request-review/**"
---

# Change request page

A signed-in member opens a project's change requests from the Projects page and reads one change request: its verdict and why, the review items at the current head, the evidence, and the history. On a draft or open change request the member answers review items here: Approve approves in one click at the head the page showed, its "…" menu offers Approve with note, an approved item offers Unapprove, and Request change opens a dialog that needs a note.

## Sub-features

- `crp-detail` shows the change request's number, title, state and verdict in the header (`#header-verdict`), the verdict reasons, and the review items panel (`#review-panel`) with its cleared count (`#review-cleared`).
- `crp-verdict-summary` shows the verdict reasons as one line per outcome (`#verdict-line-blocked`, `#verdict-line-pending`, `#verdict-line-needs_review`) in plain words, each phrase linking to where a person acts, and a list closed by default (`#reason-details`) with one sentence per reason that stays open across live refreshes. A merged change request shows the same lines under `Verdict at merge`.
- `crp-approve` approves an item from the main part of its Approve split button (`#<item>-approve`) with no dialog; the item shows `Approved` and the cleared count rises.
- `crp-approve-note` opens the Approve menu (`#<item>-approve-menu-trigger`), chooses `Approve with note…` (`#<item>-approve-note`), and confirms the answer dialog (`#answer-dialog`) with a note.
- `crp-unapprove` withdraws an approval with `Unapprove` (`#<item>-unapprove`) with no dialog; the item shows `No answer` and the verdict is recomputed.
- `crp-request-change` opens `Request change` (`#<item>-request_change`), which refuses an empty note.

## How to get to it (user POV)

- From the dashboard sidebar choose `Projects`, then a project's change requests, then a change request number.
- Or open `/dashboard/accounts/<account-id>/projects/<slug>/change-requests/<number>`.

## Driving it with control-goodflows

Preconditions:

- Baseline state, `$C login` succeeded, and a private key created in the dashboard as in [API keys](./api-keys.md), exported as `GF_API_KEY`.
- A project with a change request whose claims call it a one-way door, so it has one review item. With `H=$(printf '%040x' 1)` and `Z=$(printf '%040x' 0)`: `$C api project POST /api/v1/projects '{"slug":"verify-cr","default_branch":"main"}'`, `$C api cr POST /api/v1/projects/verify-cr/change-requests '{"title":"Add login","source_branch":"feat/login"}'`, a `git-facts/1` document for `$H` posted to `.../change-requests/1/git-facts`, and a `change-claims/2` file with `"door":"one_way"` for `$H` posted as `text/markdown` to `.../change-requests/1/claims`.

- **Open the page.** Run `$C browser open "$GF_URL/dashboard/accounts/<account-id>/projects/verify-cr/change-requests/1"` and `$C browser wait '#review-panel'`. The one-way door item shows `No answer`, an `Approve` split button with a `…` part, and `Request change`; `#review-cleared` reads `0 of 1 cleared`.
- **Approve in one click.** Run `$C browser click 'button[phx-click="approve"]'` and `$C browser wait '[id$="-unapprove"]'`. No dialog opens, the item shows `Approved`, and `#header-verdict` reads `Mergeable`.
- **Unapprove.** Run `$C browser click '[id$="-unapprove"]'` and `$C browser wait 'button[phx-click="approve"]'`. The item shows `No answer`, `#header-verdict` reads `Needs review`, and `$C db "select type, data->>'answer' from project_events where type like 'answer_%' order by id"` lists `answer_recorded` then `answer_withdrawn`.
- **Approve with note.** Run `$C browser click '[id$="-approve-menu-trigger"]'`, `$C browser click '[id$="-approve-note"]'`, `$C browser wait '#answer-dialog'`, fill `#answer_note` with `ok for v1`, then `$C browser click '#answer-confirm'`. The item shows `Approved` with the note.
- **Verdict summary.** With a review policy requiring the `ci` workflow and no `ci` run on the head, `#verdict-line-pending` reads `The ci workflow has not finished` with a link to `#workflow-run-ci`, and no rule name shows. `$C browser click '#reason-details summary'` opens one sentence per reason naming the short head commit. Post a workflow run for any commit to the project's `/workflow-runs`; after the refresh `$C browser eval 'document.getElementById("reason-details").open'` still prints `true`.
- **Proof.** Keep a screenshot of each state and an ARIA snapshot of `#review-panel` (`$C browser snapshot -s '#review-panel'`).

## Gotchas

- A click the pointer still hovers leaves the next button in its hover fill in screenshots; move the mouse away (`$C browser mouse move 10 10`) before capturing.
- The page reloads 500 ms after a project event, so wait for the element the action produces rather than sleeping.
