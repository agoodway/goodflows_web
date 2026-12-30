---
format: qa-scenarios/2
source: intent
change: "add-code-review-records"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "A posted review reads back whole"
    priority: must
    covers:
      - {capability: "code-reviews", requirement: "A change request accepts code reviews", implied: true}
      - {capability: "code-reviews", requirement: "Code reviews are listed and read one by one", implied: true}
  - id: 2
    name: "A malformed review is refused"
    priority: must
    covers:
      - {capability: "code-reviews", requirement: "Code review fields are validated", implied: true}
  - id: 3
    name: "Reviews over a limit are refused"
    priority: must
    covers:
      - {capability: "code-reviews", requirement: "Code reviews are limited in size and number", implied: true}
      - {capability: "change-requests", requirement: "JSON upload bodies are strict", implied: true}
  - id: 4
    name: "Sending a review again never changes it"
    priority: must
    covers:
      - {capability: "code-reviews", requirement: "Code reviews are permanent and safe to send again", implied: true}
  - id: 5
    name: "A finished change request takes no new review"
    priority: must
    covers:
      - {capability: "code-reviews", requirement: "Merged and closed change requests take no new code reviews", implied: true}
      - {capability: "code-reviews", requirement: "Code reviews are permanent and safe to send again", implied: true}
  - id: 6
    name: "Only a review of the current code covers the head"
    priority: must
    covers:
      - {capability: "code-reviews", requirement: "A code review says whether it covers the head", implied: true}
  - id: 7
    name: "A public key sees only the outline"
    priority: must
    covers:
      - {capability: "code-reviews", requirement: "Public keys see a code review's outline only", implied: true}
  - id: 8
    name: "A bad review leaves the verdict alone"
    priority: must
    covers:
      - {capability: "code-reviews", requirement: "Code reviews never change the verdict", implied: true}
  - id: 9
    name: "Review content never reaches the log or an error"
    priority: must
    covers:
      - {capability: "code-reviews", requirement: "Review content stays out of logs and errors", implied: true}
  - id: 10
    name: "An MCP client reads findings"
    priority: must
    covers:
      - {capability: "code-reviews", requirement: "MCP clients read code reviews", implied: true}
  - id: 11
    name: "A new review is announced once"
    priority: must
    covers:
      - {capability: "project-events", requirement: "Posted code reviews are recorded in the project feed", implied: true}
      - {capability: "project-events", requirement: "Events have a fixed shape", implied: true}
  - id: 12
    name: "The page lists reviews live and after merge"
    priority: must
    covers:
      - {capability: "change-request-dashboard", requirement: "The detail page lists code reviews", implied: true}
  - id: 13
    name: "An opened review is complete and safe"
    priority: must
    covers:
      - {capability: "change-request-dashboard", requirement: "A listed code review opens to its findings and report", implied: true}
  - id: 14
    name: "A full history does not slow the page"
    priority: must
    covers:
      - {capability: "change-request-dashboard", requirement: "Code reviews do not slow the detail page", implied: true}
  - id: 15
    name: "The OpenAPI document describes the routes"
    priority: must
    covers:
      - {capability: "code-reviews", requirement: "Code review routes are in the OpenAPI document", implied: true}
---

# QA: add-code-review-records

Run these against the isolated server the verify skill launches, with its disposable `verify-cli` key, unless a step names another key. Start each scenario with an open change request that has Git facts and claims at its head.

## Scenarios

### 1. A posted review reads back whole (Must)

1. Post a review of the head with outcome `ship`, a reviewer name and model, a report, and three findings: a `blocker` with a path, line and suggested fix, a `should_fix` and a `note`.
   - Expect: `201`, although the outcome is `ship` and a finding is a `blocker`.
2. Post a second review with no findings, naming a commit the change request never reported.
   - Expect: `201`.
3. List the change request's reviews.
   - Expect: Both reviews, the second one first. The first has counts of 1 for each severity, its reviewer and model, and the member and key that posted it. Neither has findings or a report.
4. Read the first review by its id.
   - Expect: Its three findings and its report equal what was sent.
5. Read a review id that was never posted.
   - Expect: `404`.

### 2. A malformed review is refused (Must)

1. Post the review of scenario 1 repeatedly, each time with a new review id and one fault: a 7 character commit, no `dirty`, outcome `approved`, severity `critical`, a `line` without a `path`, a `model` of null, a blank report, and an extra key.
   - Expect: `422` each time, with an error on the key at fault, or on `body` for the extra key, without repeating that key.
2. List the reviews.
   - Expect: None of them is stored.

### 3. Reviews over a limit are refused (Must)

1. Post a review whose report is 1,048,576 bytes, then one whose report is one byte longer.
   - Expect: `201`, then `422`.
2. Post a review with 200 findings, then one with 201.
   - Expect: `201`, then `422`.
3. Post a body of 2,097,153 bytes.
   - Expect: `413`.
4. Post reviews until the change request has 99, then post 5 different ones at the same time.
   - Expect: One answers `201` and four answer `409` with `code_review_limit`. The list has 100.

### 4. Sending a review again never changes it (Must)

1. Post one new review 5 times at the same time.
   - Expect: One answers `201` and four answer `200`. The list has the review once.
2. Post it again with its keys in another order.
   - Expect: `200` with the stored review.
3. Post the same review id with another outcome.
   - Expect: `409` with `review_id_conflict`. Reading the review shows the first outcome.
4. Send `PUT`, `PATCH` and `DELETE` to the review's URL.
   - Expect: `404` or `405` each time. Reading the review shows it unchanged.

### 5. A finished change request takes no new review (Must)

1. Post a review, close the change request, and post a review with a new id.
   - Expect: `409` with `change_request_not_active`, and the list still has one review.
2. Post the first review again, unchanged.
   - Expect: `200` with the stored review.
3. Repeat steps 1 and 2 on a change request reported as merged.
   - Expect: The same results.

### 6. Only a review of the current code covers the head (Must)

1. Post a review of head A with `dirty` false and another of A with `dirty` true.
   - Expect: `covers_head` is true for the first and false for the second.
2. Report a new head B, A's child, that changes only a file the policy ignores.
   - Expect: `covers_head` is still true for the first review.
3. Report a new head C, B's child, that changes a source file.
   - Expect: `covers_head` is false for both reviews.
4. On another change request, post a review of head A, report a head that changes only a file the policy ignores, and report the change request as merged. Then write a policy that no longer ignores that file.
   - Expect: `covers_head` is still true for the review.

### 7. A public key sees only the outline (Must)

1. With a `pk_` key, list the reviews of scenario 1 and read the first one.
   - Expect: `200`, with the outcome, commit, `dirty`, `covers_head`, time and counts as the private key sees them. The reviewer, poster, findings and report are null.
2. With the `pk_` key, post a review.
   - Expect: `403`, and nothing is stored.

### 8. A bad review leaves the verdict alone (Must)

1. Read the change request's verdict and review packet, post a review of its head with outcome `dont_ship` and a confirmed `blocker`, and read both again.
   - Expect: The verdict, its reasons and the packet's items are unchanged.

### 9. Review content never reaches the log or an error (Must)

1. Post a valid review that has a different unique marker in its report, a finding's title, description, path and suggested fix. Then list it, read it and open it on the change request page.
   - Expect: The markers are in the private key's responses and on the page.
2. Post it again with another outcome, and post it with a new review id and an invalid severity that holds another marker.
   - Expect: `409` and `422`, and neither response holds a marker.
3. With the review still open, push an event the page does not handle from the browser console, so that the page's process crashes.
   - Expect: The server's log has a crash report, and the page recovers.
4. Search the server's log for every marker.
   - Expect: No match.

### 10. An MCP client reads findings (Must)

1. Connect an MCP client to the account with only `mcp:read`, through the server's own sign-in as the seeded member, and list its tools.
   - Expect: `list_code_reviews` and `get_code_review` are there, marked read-only. No tool posts a review.
2. Call both for a change request with a review.
   - Expect: The summaries, and the review with its findings and report, equal what the private key reads over the API.

### 11. A new review is announced once (Must)

1. Register a webhook for `code_review_posted`, post a review with a marker in its report and finding, post it again unchanged, and post it with another outcome.
   - Expect: `201`, `200` and `409`.
2. Read the project's feed and the webhook receiver's log.
   - Expect: Each has one `code_review_posted` event with the change request's number, the posting key, the review id, commit, `dirty`, outcome and counts. Neither holds a marker.

### 12. The page lists reviews live and after merge (Must)

1. Open the change request page as the seeded member, then post three reviews over the API: one of the head, one of an older commit, and one of uncommitted code.
   - Expect: Each appears within 2 seconds without a reload, newest first, with its outcome, reviewer marked as self-reported, commit, time and counts. The page says which one covers the current head, which covers another commit, and which read uncommitted code.
2. Report the change request as merged and reload the page.
   - Expect: The three reviews are still listed the same way.

### 13. An opened review is complete and safe (Must)

1. Post a review whose report has a heading, a table, a `<details>` element holding the line `12 passed, 1 FAILED`, the phrase `Vec<String>`, a `<script>` element, an `<img>` with an `onerror` handler and a `javascript:` link, and whose finding has the same three attacks in its description and suggested fix.
   - Expect: `201`.
2. Open the review on the page.
   - Expect: The heading and table are formatted, and `12 passed, 1 FAILED` and `Vec<String>` are readable. The finding shows its severity, confidence, title, description, path, line and suggested fix. The page has no `script` element, event handler or `javascript:` link from the review, and no script ran.
3. Post another review while the first is open.
   - Expect: The new one appears and the first stays open.

### 14. A full history does not slow the page (Must)

1. Load the page of a change request with no reviews 5 times and take the median time. Post 100 reviews, each with a report of 1,048,576 bytes and 200 findings, to another change request like it, and measure its page the same way.
   - Expect: The second median is at most 200 ms above the first.
2. Post a review whose report is a dense Markdown table of 1,048,576 bytes to another change request, open it on the page, and post one more review right after.
   - Expect: The first and last rows of the report are readable within 2 seconds of opening it, and the new review appears within 2 seconds of being stored.

### 15. The OpenAPI document describes the routes (Must)

1. Read the server's OpenAPI document.
   - Expect: It has the post, list and read routes for code reviews with their response statuses, the `code-review/1` document's fields, and the `code_review_posted` event with its payload fields.
