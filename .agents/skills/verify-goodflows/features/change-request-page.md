---
paths:
  - "app/lib/good_flows_web/live/change_request_live/**"
  - "app/lib/good_flows_web/components/change_request_components.ex"
  - "app/test/good_flows_web/live/change_request_live_test.exs"
  - "app/test/good_flows_web/live/change_request_live/**"
  - "app/lib/good_flows_web/controllers/verify_run_artifact_controller.ex"
  - "app/test/good_flows_web/controllers/verify_run_artifact_controller_test.exs"
  - ".agents/skills/verify-goodflows/features/change-request-page.md"
  - ".agents/skills/verify-goodflows/features/README.md"
  - "goodflows/changes/withdraw-review-answers/**"
  - "goodflows/changes/archive/*-withdraw-review-answers/**"
  - "goodflows/changes/summarize-pending-and-blocked-reasons/**"
  - "goodflows/changes/archive/*-summarize-pending-and-blocked-reasons/**"
  - "goodflows/changes/block-verdict-on-requested-changes/**"
  - "goodflows/changes/archive/*-block-verdict-on-requested-changes/**"
  - "goodflows/changes/reword-scenario-and-claim-review-items/**"
  - "goodflows/changes/archive/*-reword-scenario-and-claim-review-items/**"
  - "goodflows/changes/carry-review-answers-on-identical-diff/**"
  - "goodflows/changes/archive/*-carry-review-answers-on-identical-diff/**"
  - "goodflows/specs/change-request-dashboard/**"
  - "goodflows/specs/change-request-review/**"
  - "app/lib/good_flows/accounts.ex"
  - "goodflows/changes/add-review-answer-reapply/**"
  - "goodflows/changes/archive/*-add-review-answer-reapply/**"
  - "goodflows/changes/preview-evidence-files/**"
  - "goodflows/changes/archive/*-preview-evidence-files/**"
---

# Change request page

A signed-in member opens a project's change requests from the Projects page and reads one change request: its verdict and why, the review items at the current head, the evidence, and the history. On a draft or open change request the member answers review items here: Approve approves in one click at the head the page showed, its "…" menu offers Approve with note, an approved item offers Unapprove, Request change opens a dialog that needs a note, and an item answered at an earlier head offers to re-apply that answer at this head. An unanswered item of any kind shows `Needs an answer`. Two kinds name these answers for what the reviewer decides: the item grouped under `Confirm scenarios written with the change` offers `Confirm these scenarios`, `Confirm with note…`, `Withdraw confirmation` and `Ask for more scenarios`, and the item grouped under `Check a claim yourself` offers `Confirm the claim` (or `Confirm the claims`), `Confirm with note…`, `Withdraw confirmation` and `Ask for stronger proof`.

## Sub-features

- `crp-detail` shows the change request's number, title, state and verdict in the header (`#header-verdict`), the verdict reasons, and the review items panel (`#review-panel`) with its cleared count (`#review-cleared`). While a reviewer's `Request change` or reject answer is current at the head, the verdict panel shows `#requested-changes`: `Blocked`, `A reviewer asked for changes on <n> item(s)`, and a link to each such item (`#item-<rule>-<digest>`); a change request blocked only by a rule shows no such block. An answer carried from an earlier head shows the time the person gave the original answer and `carried from <short head>`.
- `crp-verdict-summary` shows the verdict reasons as one line per outcome (`#verdict-line-blocked`, `#verdict-line-pending`, `#verdict-line-needs_review`) in plain words, each phrase linking to where a person acts, and a list closed by default (`#reason-details`) with one sentence per reason that stays open across live refreshes. A merged change request shows the same lines under `Verdict at merge`.
- `crp-approve` approves an item from the main part of its Approve split button (`#<item>-approve`) with no dialog; the item shows `Approved` and the cleared count rises. On the two reworded kinds the button reads `Confirm these scenarios` or `Confirm the claim(s)` and the item shows `Scenarios confirmed` or `Claim(s) confirmed`.
- `crp-approve-note` opens the Approve menu (`#<item>-approve-menu-trigger`), chooses `Approve with note…` (`Confirm with note…` on the two reworded kinds) (`#<item>-approve-note`), and confirms the answer dialog (`#answer-dialog`) with a note.
- `crp-unapprove` withdraws an approval with `Unapprove` (`Withdraw confirmation` on the two reworded kinds) (`#<item>-unapprove`) with no dialog; the item shows `Needs an answer` and the verdict is recomputed.
- `crp-request-change` opens `Request change` (`Ask for more scenarios` or `Ask for stronger proof` on the two reworded kinds) (`#<item>-request_change`), which refuses an empty note.
- `crp-reapply` shows an item's answer from an earlier head below it (`#<item>-earlier`: `Earlier answer: Approved by <email> at <short head> · <time>`, its note, and `#<item>-changed-since`, such as `Its files are unchanged in 1 commit since.`) without counting it as cleared. A re-applicable item offers `Re-apply approval…` (`Re-apply choice…` for a chosen option, `Confirm the claim(s) again…` on a claim item) (`#<item>-reapply`), and `#bulk-reapply` (`Re-apply <n> unchanged…`) appears when some items' files and content are unchanged since their earlier answer. Either opens `#reapply-dialog` (`Re-apply <n> earlier answer(s)`), which lists each item with its earlier answer and the head it answers; `#reapply-confirm` stores them as the signed-in member, all or nothing, flashes `<n> earlier answer(s) re-applied.`, and each item then reads `re-applied from <email>'s answer at <short head>`. A new head reported while the dialog is open makes the confirm store nothing and flash `A new head was reported. Review the items at the new head.`
- `crp-evidence` expands a scenario row in the QA scenarios panel (`#qa-panel`, `Show details for <id>`) and shows each evidence file of a counted verify run: images as thumbnails (`#scenario-<source>-<id>-gallery`), the rest as a list of paths (`#scenario-<source>-<id>-evidence`). A thumbnail (`#scenario-<source>-<id>-thumb-<artifact_id>`) or a text or video file's name (`#scenario-<source>-<id>-view-<artifact_id>`) opens `#evidence-lightbox`, which steps through the images and then the files with `#evidence-lightbox-prev`, `#evidence-lightbox-next` and the arrow keys; on a video the arrow keys seek instead. Text shows in `#evidence-lightbox-text`, JSON indented, HTML as its source, cut at 256 KB with `#evidence-lightbox-truncated`. A file with no preview, such as a `.zip`, has only its download icon (`#scenario-<source>-<id>-evidence-<artifact_id>-download`), which saves the file.

## How to get to it (user POV)

- From the dashboard sidebar choose `Projects`, then a project, then its `Change requests` card (`#change-requests-link`, or a row of `#active-change-requests`), then a change request number.
- Or open `/dashboard/accounts/<account-slug>/projects/<slug>/change-requests/<number>`.

## Driving it with control-goodflows

Preconditions:

- Baseline state, `$C login` succeeded, and a private key the user created in the dashboard while it showed Acme Corp, as in [API keys](./api-keys.md), exported as `GF_API_KEY`. Answers given through the API belong to the key's member, so the emails this recipe quotes read `user@example.com` only with the user's key; with the run's `verify-cli` key they read `teammate@example.com`. To see another member's answer on the page, such as unapproving someone else's approval, answer as the teammate (`$C login --as teammate`, or the API with `verify-cli`) and read the page as the user.
- A project with a change request whose claims call it a one-way door, so it has one review item. With `H=$(printf '%040x' 1)` and `Z=$(printf '%040x' 0)`: `$C api project POST /api/v1/projects '{"slug":"verify-cr","default_branch":"main"}'`, `$C api cr POST /api/v1/projects/verify-cr/change-requests '{"title":"Add login","source_branch":"feat/login"}'`, a `git-facts/1` document for `$H` posted to `.../change-requests/1/git-facts`, and a `change-claims/2` file with `"door":"one_way"` for `$H` posted as `text/markdown` to `.../change-requests/1/claims`.

- **Open the page.** Run `$C browser open "$GF_URL/dashboard/accounts/<account-slug>/projects/verify-cr/change-requests/1"` and `$C browser wait '#review-panel'`. The one-way door item shows `Needs an answer`, an `Approve` split button with a `…` part, and `Request change`; `#review-cleared` reads `0 of 1 cleared`.
- **Approve in one click.** Run `$C browser click 'button[phx-click="approve"]'` and `$C browser wait '[id$="-unapprove"]'`. No dialog opens, the item shows `Approved`, and `#header-verdict` reads `Mergeable once ready`, since the change request is still a draft (`Mergeable` once it is `open`).
- **Unapprove.** Run `$C browser click '[id$="-unapprove"]'` and `$C browser wait 'button[phx-click="approve"]'`. The item shows `Needs an answer`, `#header-verdict` reads `Needs review`, and `$C db "select type, data->>'answer' from project_events where type like 'answer_%' order by id"` lists `answer_recorded` then `answer_withdrawn`.
- **Approve with note.** Run `$C browser click '[id$="-approve-menu-trigger"]'`, `$C browser click '[id$="-approve-note"]'`, `$C browser wait '#answer-dialog'`, fill `#answer_note` with `ok for v1`, then `$C browser click '#answer-confirm'`. The item shows `Approved` with the note.
- **Re-apply earlier answers.** Open a second change request with `$C api cr2 POST /api/v1/projects/verify-cr/change-requests '{"title":"Re-apply","source_branch":"feat/reapply"}'` and use `.../change-requests/2`. Report Git facts for `H1=$(printf 'a1%.0s' {1..20})` whose one commit changes `app/a.py` and `app/b.py`, and upload claims for `$H1` with two `left_open` entries at `app/a.py:10` and `app/b.py:20` (each entry needs `risk`, `location` and `affected`). Approve both items at `$H1` with `POST .../review/items/<id>/answers`. Report `H2=$(printf 'a2%.0s' {1..20})` whose commits are `$H1` then one commit changing `app/c.py`, with a different `diff.patch_id` so nothing carries, and upload the same claims for `$H2`. Open the page: `#review-cleared` reads `0 of 2 cleared`, each item shows `Earlier answer: Approved by user@example.com at a1a1a1a` and `Its files are unchanged in 1 commit since.`, and `#bulk-reapply` reads `Re-apply 2 unchanged…`. `$C browser click '[id$="-reapply"]:not(#bulk-reapply)'` opens `#reapply-dialog` titled `Re-apply 1 earlier answer` with `Answers head a2a2a2a`; `$C browser press Escape` closes it with nothing stored. `$C browser click '#bulk-reapply'`, then `$C browser click '#reapply-confirm'` (`Re-apply 2`) and `$C browser wait '#flash-info'`: it reads `2 earlier answers re-applied.`, `#review-cleared` reads `2 of 2 cleared`, both items show `Approved` and `re-applied from user@example.com's answer at a1a1a1a`, and no re-apply button remains. `$C db "select left(head,7), answer, channel, left(reapplied_from->>'head',7) from review_answers order by inserted_at"` ends with two `a2a2a2a|approve|dashboard|a1a1a1a` rows.
- **Verdict summary.** With a review policy requiring the `ci` workflow and no `ci` run on the head, `#verdict-line-pending` reads `The ci workflow has not finished` with a link to `#workflow-run-ci`, and no rule name shows. `$C browser click '#reason-details summary'` opens one sentence per reason naming the short head commit. Post a workflow run for any commit to the project's `/workflow-runs`; after the refresh `$C browser eval 'document.getElementById("reason-details").open'` still prints `true`.
- **Evidence download.** Needs an object store, which launch starts for the run (`scripts/object-store`; see [Stored changes API](./stored-changes-api.md)), and a verify run with one evidence file uploaded for the change request's head, as in [Verify runs API](./verify-runs-api.md). Run `$C browser find role button click --name "Show details for 1"`: the expanded row links the evidence file at `…/verify-runs/<run_id>/artifacts/<artifact_id>?download=1`. `curl -s -D - -o /dev/null -H "cookie: $($C browser cookies get | grep '^_good_flows_key=')"` on that path answers 302 to the object store, and following the `location` returns bytes whose `sha256sum` matches `$C db "select sha256 from verify_run_artifacts"`. The same path with the account's UUID in place of its slug answers 302 to `/dashboard` with `Unable to access this account.` With `?download=1` the store's answer has a `Content-Disposition: attachment` with the file's own name; the plain path, which `Open original` and the images and videos use, has none.
- **Evidence preview.** With a text, a JSON, an image, a video and a zip file in one result, open the JSON file by its name and step forward through every file: the dialog title (`#evidence-lightbox-title`) names each in turn, the zip never shows, and the page's address does not change. Text arrives after the dialog opens, so wait for `#evidence-lightbox-text`. Escape closes the dialog and leaves the row open. The run's object store ignores byte ranges, so a video there plays but cannot seek. To see the failure message, `kill` the run's `GF_STORE_PID` last, then open a text file.
- **Proof.** Keep a screenshot of each state and an ARIA snapshot of `#review-panel` (`$C browser snapshot -s '#review-panel'`).

## Gotchas

- A click the pointer still hovers leaves the next button in its hover fill in screenshots; move the mouse away (`$C browser mouse move 10 10`) before capturing.
- The page reloads 500 ms after a project event, so wait for the element the action produces rather than sleeping.
- A same `diff.patch_id` on the second head, or a second commit that touches only ignored paths (`**/*.md`, `docs/**`, goodflows specs and changes, such as `README.md`), carries the approvals instead (`carried from a1a1a1a`), and the item offers no re-apply. Give each head its own `patch_id` and change a file that is not ignored, such as `app/c.py`, to drive re-apply.
- Labels, badges and `#header-verdict` are uppercased by CSS, so `get text` returns `MERGEABLE ONCE READY`, `0 OF 1 CLEARED` and `NEEDS AN ANSWER`. Compare without case.
- `#bulk-reapply` leaves out an item whose files changed, whose content changed, or whose paths are unknown (any item other than an open item with a file `location` or a sensitive-path item); those keep only their own `Re-apply approval…`.
- The artifact `location` is a presigned URL, a bearer credential. Keep its query string out of `run.md` and the reply.
