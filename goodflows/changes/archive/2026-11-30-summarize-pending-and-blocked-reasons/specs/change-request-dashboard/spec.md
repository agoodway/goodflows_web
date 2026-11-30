## RENAMED Requirements

- FROM: `### Requirement: The verdict at merge lists its reasons grouped by rule`
- TO: `### Requirement: The verdict at merge is summarized the same way`

## MODIFIED Requirements

### Requirement: The verdict panel summarizes an active verdict
Refs: D1, D2, D4, D5, D6, D7, D8, D9, G1, G2, G3, A1, A2
For a change request in state `draft` or `open` with a stored verdict, the verdict panel SHALL show one summary line for `blocked` reasons and one for `pending` reasons, blocked first, each naming every kind of reason it holds in plain words without rule names or internal terms, with the number of reasons where several of one kind share a phrase, and linking a phrase to the place on the page or the parent change request where a person acts on it when there is one. A `pending` `scenario_set_approval` reason that is a review item SHALL link to its item. Below the lines, a list closed until the reader opens it SHALL hold one plain sentence per `blocked` and `pending` reason, naming what the reason is about, and a reader's open list SHALL stay open across live refreshes. The `needs_review` reasons SHALL be summarized as one count of review items per item kind, each count linking to that kind's group in the review items, together with the change request's review count (items cleared of the total); a `needs_review` reason no item holds SHALL appear on that line and in the closed list. The panel MUST NOT list a `needs_review` reason row by row, and its wording MUST NOT change the reason messages the API returns. A reason the page has no wording for SHALL show its stored message. With no reasons it SHALL say that nothing blocks merging at the head.

### Requirement: The verdict at merge is summarized the same way
Refs: D3, D4, D5, D10, A1
For a merged change request, the verdict panel SHALL show the reasons stored with the merge report as the same summary lines per outcome, with the `needs_review` line counting the reasons' items by kind as plain text, and a list closed until the reader opens it with one plain sentence, in the past tense, for every reason at merge. When the verdict state at merge is `mergeable`, every `needs_review` reason was cleared by review, so the panel MUST NOT show them as a needs-review line or list them in the closed list; it SHALL instead show one line saying review was cleared before merge, counting their items by kind in the same plain words, with the review count (items cleared of the total). With no reasons at merge it SHALL say that nothing blocked the merge.
