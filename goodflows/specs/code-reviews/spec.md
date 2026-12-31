# code-reviews Specification

## Requirements

### Requirement: A change request accepts code reviews
`POST /api/v1/projects/:project/change-requests/:number/code-reviews` SHALL store one `code-review/1` JSON document on the change request and respond `201` with the stored review, as a read of it returns it. It MUST require an `sk_` key of the project's account; `pk_` and `ck_` keys MUST get `403`. The reviewed `commit` need not be the head or a commit the change request has reported. The outcome MUST NOT be checked against the findings.

### Requirement: Code review fields are validated
A review SHALL have exactly `format` `code-review/1`, `review_id` (a lowercase canonical UUID), `commit` (40 or 64 lowercase hex characters), `dirty` (a boolean, true when the reviewed code included uncommitted changes), `reviewer`, `outcome` (`ship`, `fix_first` or `dont_ship`), `findings` (a list, which may be empty) and `report` (Markdown that is not blank). `reviewer` SHALL have `name` and MAY have `model`, each 1 to 128 bytes, not blank and without control characters. Each finding SHALL have `severity` (`blocker`, `should_fix` or `note`), `confidence` (`confirmed` or `plausible`), `title` (1 to 300 bytes, not blank) and `description` (not blank), and MAY have `path` (a relative path of 1 to 4,096 bytes without control characters), `line` (a positive integer, only with `path`) and `suggested_fix` (not blank). An optional key is left out, never null. Any other document MUST return `422` with an error on the key at fault and store nothing. An unknown key is an error on the object that holds it (`body` at the top level) that does not repeat the key, and an error the shared JSON body rules find, such as U+0000, is on `body`.

### Requirement: Code reviews are limited in size and number
A review with a `report` over 1,048,576 UTF-8 bytes or more than 200 findings MUST return `422`. A new review on a change request that already has 100 MUST return `409` with `errors.error` `code_review_limit`. Each MUST store nothing, and concurrent posts MUST NOT take a change request past 100.

### Requirement: Code reviews are permanent and safe to send again
No route SHALL change or delete a stored review, and it SHALL be kept as long as its change request. Posting a `review_id` the change request already has with the same JSON value MUST return `200` with the stored review and store nothing. The same `review_id` with a different value MUST return `409` with `errors.error` `review_id_conflict` and change nothing. Concurrent identical posts MUST store one review.

### Requirement: Merged and closed change requests take no new code reviews
A new review on a `merged` or `closed` change request MUST return `409` with `errors.error` `change_request_not_active` and store nothing. An invalid document gets its `413` or `422` first, then a `review_id` the change request already has gets its `200` or `409`, then this refusal applies, and then the limit of 100.

### Requirement: Code reviews are listed and read one by one
`GET .../code-reviews` SHALL return every review of the change request, newest stored first, each with `review_id`, `commit`, `dirty`, `covers_head`, `outcome`, `reviewer`, `finding_counts` (the number of `blocker`, `should_fix` and `note` findings), `posted_by` (the `user_id` and `key_id` that posted it, each null once deleted) and `inserted_at`. `GET .../code-reviews/:review_id` SHALL return the same fields with `findings` and `report` as sent. An unknown `review_id` MUST return `404`. Both SHALL accept `sk_` and `pk_` keys; a `ck_` key MUST get `403`.

### Requirement: A code review says whether it covers the head
`covers_head` SHALL be true exactly when `dirty` is false and the review's `commit` is the change request's current head, or is in that head's Git facts for the current target branch with every later commit changing only files that the evidence ignore rules for verify runs ignore, under the policy version the stored verdict used, or the current one when no verdict is stored.

### Requirement: Public keys see a code review's outline only
For a `pk_` key, both reads SHALL return `review_id`, `commit`, `dirty`, `covers_head`, `outcome`, `finding_counts` and `inserted_at` as an `sk_` key sees them, and `reviewer`, `posted_by`, `findings` and `report`, where the read has them, as null.

### Requirement: Review content stays out of logs and errors
The server SHALL store a review without scanning it for secrets. A finding's title, description, path and suggested fix, and a report, MUST NOT appear in any server log line at any log level, crash reports included, in what the server sends to error tracking, or in any error response. A reviewer's name and model MUST NOT appear in an error response.

### Requirement: MCP clients read code reviews
The MCP tools `list_code_reviews` (`project` and `number`) and `get_code_review` (`project`, `number` and `review_id`) SHALL need `mcp:read`, be marked read-only, and return what the matching API read returns to an `sk_` key of the account. No MCP tool SHALL post a review.

### Requirement: Code review routes are in the OpenAPI document
The OpenAPI document SHALL describe the three code review routes, the `code-review/1` document and every response status they return.

### Requirement: Code reviews change the verdict only through the policy
Under a policy whose `code_review.required` is false and `code_review.failed_outcome` is `ignore`, storing a review SHALL NOT change the verdict's state, its reasons or the review packet. A verdict reason, its message and a review item MUST NOT hold a finding's text or the report.
