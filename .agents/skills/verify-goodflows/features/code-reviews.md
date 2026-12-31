---
paths:
  - "app/lib/good_flows/code_reviews.ex"
  - "app/lib/good_flows/code_reviews/**"
  - "app/lib/good_flows_web/controllers/api/v1/code_review_*.ex"
  - "app/lib/good_flows_web/live/change_request_live/code_review.ex"
  - "app/lib/good_flows_web/scenario_markdown.ex"
  - "app/lib/good_flows_web/schemas/code_review*.ex"
  - "app/priv/repo/migrations/20261230104810_create_code_reviews.exs"
  - "app/test/good_flows/code_reviews_concurrency_test.exs"
  - "app/test/good_flows_web/code_review_*_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/code_review*_test.exs"
  - "app/test/good_flows_web/live/change_request_code_reviews_live_test.exs"
  - "app/test/good_flows_web/scenario_markdown_test.exs"
  - "app/test/support/fixtures/code_review_fixtures.ex"
  - ".agents/skills/verify-goodflows/features/code-reviews.md"
  - "goodflows/changes/add-code-review-records/**"
  - "goodflows/changes/archive/*-add-code-review-records*"
  - "goodflows/specs/code-reviews/**"
---

# Code reviews

An agent or a person posts a code review to a change request as a `code-review/1` document: the commit it read, whether the tree was dirty, who reviewed, an outcome, findings and a report. The change request page lists every review, newest first, and opens one to its findings and report. A review is a record only: it never changes the verdict, and nobody can edit or delete it.

## Sub-features

- `code-review-post` stores a review with an `sk_` key: `201`, `200` when the same document is sent again, `409` `review_id_conflict` when the `review_id` has another document, `409` `change_request_not_active` on a merged or closed change request, and `409` `code_review_limit` past 100 reviews. A faulty field is `422`, a body over 2 MiB `413`, and a `pk_` key `403`.
- `code-review-read` lists a change request's reviews without findings and reports, and reads one with both. A `pk_` key gets `reviewer`, `posted_by`, `findings` and `report` as null.
- `code-review-coverage` answers `covers_head`: true for a clean review of the head, or of a commit that differs from the head only in files the policy ignores. A review with `dirty` true never covers the head.
- `code-review-panel` shows the Code reviews panel (`#code-reviews-panel`) on the change request page: outcome, reviewed commit with `Covers the current head`, `Covers another commit only` or `Read uncommitted code`, finding counts, the reviewer marked `Self-reported`, and the stored time. New reviews appear without a reload.
- `code-review-open` opens a review below its row to its findings and report. Markdown is formatted with unsafe HTML removed, and links and images show as text with their address.
- `code-review-event` records one `code_review_posted` event for each new review, without its findings or report.

## How to get to it (user POV)

- Open a change request page (see [Change request page](./change-request-page.md)) and read the `Code reviews` panel.
- `POST` or `GET /api/v1/projects/<slug>/change-requests/<number>/code-reviews`, and `GET …/code-reviews/<review_id>`.
- From an MCP client, call `list_code_reviews` and `get_code_review` (see [Account MCP server](./mcp-server.md)).

## Driving it with control-goodflows

Preconditions:

- Baseline state, `$C login`, and a private key exported as `GF_API_KEY`.
- A project `verify-cr` with change request 1 that has Git facts at its head `H=$(printf '%040x' 1)`, as in [Change request page](./change-request-page.md). Set `CR=/api/v1/projects/verify-cr/change-requests/1`.
- A review: `RID=$(python3 -c 'import uuid;print(uuid.uuid4())')`, then `jq -n --arg id "$RID" --arg c "$H" '{format:"code-review/1",review_id:$id,commit:$c,dirty:false,reviewer:{name:"gs-review",model:"m"},outcome:"fix_first",findings:[{severity:"blocker",confidence:"confirmed",title:"Missing check",description:"What goes wrong.",path:"lib/a.ex",line:2,suggested_fix:"Add it."}],report:"# Review\n\n| a | b |\n|---|---|\n| 1 | 2 |\n"}' > "$GF_RUN_DIR/review.json"`.

- **Post.** Run `$C api review POST "$CR/code-reviews" @"$GF_RUN_DIR/review.json"`. The result is 201 with `covers_head` true. The same command again is 200. With `outcome` changed it is 409 `review_id_conflict`.
- **Read.** `$C api reviews GET "$CR/code-reviews"` lists the review with `finding_counts` and no `findings` key. `$C api review-one GET "$CR/code-reviews/$RID"` returns the findings and report as sent. With a `pk_` key both are 200 with the reviewer, poster, findings and report null.
- **Panel.** Run `$C browser open "$GF_URL/dashboard/accounts/acme-corp/projects/verify-cr/change-requests/1"` and `$C browser wait "#code-review-$RID"`. The row shows `Fix first`, `Covers the current head`, `1 blocker`, `gs-review` and `Self-reported`. Post a second review with a new id: its row appears first within two seconds, without a reload.
- **Open.** Run `$C browser click "#code-review-$RID-toggle"` and `$C browser wait "#code-review-$RID-findings"`. The finding shows its severity, confidence, path and line, and suggested fix, and `#code-review-$RID-report` shows a formatted heading and table. Post another review: the open one stays open.
- **Verdict.** Compare `$C api verdict GET "$CR/verdict"` before and after posting a `dont_ship` review. Nothing changed.
- **Event.** `$C db "select count(*) from project_events where type = 'code_review_posted'"` counts one row per stored review. A retry adds none.
- **Proof.** Keep the `api/` files, a screenshot of the panel with a review open, and `$C browser snapshot -s '#code-reviews-panel'`.

## Gotchas

- `review_id` must be a lowercase canonical UUID.
- A review cannot be removed, and a change request takes at most 100. Use a second change request for limits.
- Outcome colors show only on a review that covers the head; every other outcome badge is gray.
- A report over 20,000 bytes sits in its own scroll box, so scroll `#code-review-<id>-report`, not the page.
- When formatting passes its time limit, the text shows as it was sent and `#code-review-<id>-plain` says so.
