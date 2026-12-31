---
format: goodflows-change/2
id: require-code-reviews
size: project
door: one_way
capabilities: [review-policy, change-requests, change-request-review, stored-changes, code-reviews, change-request-dashboard]
depends_on: []
links:
  threads: ["https://ampcode.com/threads/T-28cfbc02-0f9e-4804-bf3c-18893cb910be"]
goals:
  - {id: G1, text: "A project can require that a code review ran before a change request merges"}
  - {id: G2, text: "A project can let the review's judgment gate the merge"}
  - {id: G3, text: "Agents stop repeating reviews and fixes after a set number of failures, and a person decides"}
non_goals:
  - {id: N1, text: "Proving that a review was honest or independent. Any sk_ key of the account can post one, and the reviewer's name is self-reported"}
  - {id: N2, text: "Posting reviews from the CLI or from gf-change-build, which goodflows changes add-code-review-cli and add-self-contained-review cover"}
  - {id: N3, text: "Gating on single findings or their severity"}
  - {id: N4, text: "Settings that differ by change type"}
  - {id: N5, text: "Requiring a new review of a merge conflict resolution, which merge_conflict_resolved already sends to a person"}
anti_goals:
  - {id: A1, text: "An agent spending tokens on endless reviews and fixes"}
decisions:
  - id: D1
    question: Which settings does the policy get?
    answer: "A code_review section with required (default false), failed_outcome (ignore, needs_review or blocked, default ignore), max_failed (default 3) and cover_head (default false)."
    by: user
    why: "Accepted recommendation: a project can require that a review ran without also gating on its judgment, and nothing changes until it opts in."
    rejected: [one setting with levels, gate on findings]
  - id: D2
    question: Which verdict rules does it add?
    answer: "code_review_missing (pending, an agent's), code_review_failed (blocked, an agent's) and code_review_needs_person (needs_review, a person's)."
    by: user
    why: "Accepted recommendation: each rule belongs to an agent or to a person, so the handover to a person needs its own rule."
    rejected: [one rule whose owner changes]
  - id: D3
    question: Which outcomes count as failed?
    answer: Both fix_first and dont_ship.
    by: user
    why: "Accepted recommendation: both say the code should not merge as it is."
    rejected: [only dont_ship]
  - id: D4
    question: Which review decides?
    answer: The newest review of committed code, on any commit. Reviews of uncommitted code never count. A push does not clear a failed review.
    by: user
    why: "tbrewer: \"any commit's review counts for default\". Accepted recommendation for the rest: the newest review is the latest judgment, and a push alone proves nothing."
    rejected: [the worst review decides, a push clears a failed review]
  - id: D5
    question: What does cover_head require?
    answer: The deciding review must cover the current head, by the existing covers_head rule, so a commit that changes only ignored files needs no new review. A failed review still counts as failed when it does not cover the head.
    by: user
    why: "Accepted recommendation: a strict project can ask for a review of the code that merges. The last sentence follows from D4."
    rejected: [cover the head by default]
  - id: D6
    question: When does a person take over?
    answer: After max_failed failed reviews of committed code since the last passing one, from 1 to 10. Pushes do not restart the count.
    by: user
    why: "tbrewer: \"Yes, hand it to a person after 3, adjustable in the policy\"."
    rejected: [stay blocked forever, count every review]
  - id: D7
    question: Who may approve past a failed review?
    answer: Any member with an sk_ key, except that the project's orchestrator needs answer_reviews any.
    by: user
    why: "Accepted recommendation: otherwise a bot could clear the review the project wanted as a gate."
    rejected: [treat it as an ordinary item]
  - id: D8
    question: Does a failed review gate the merge when no review is required?
    answer: Yes. The two settings work independently.
    by: user
    why: "Accepted recommendation: a project can act on the reviews it gets without demanding one."
    rejected: [failed_outcome applies only with required]
  - id: D9
    question: How long does an approval past a failed review last?
    answer: It covers that review only and carries to later heads as review.carry allows. With cover_head on, it does not carry once the code changes. A newer failed review asks again.
    by: user
    why: "Accepted recommendation: the person judged one review, and a strict project wants the merged code judged."
    rejected: [an approval clears later failed reviews too]
  - id: D10
    question: What happens after the limit when the person requests a change?
    answer: The agent gets one more try, and another failed review goes back to the person. A push alone does not ask for another review, also with cover_head on.
    by: user
    why: "Accepted recommendation: each push could otherwise restart the loop."
    rejected: [restart the count at a requested change]
  - id: D11
    question: What happens to change requests already open when the policy changes?
    answer: The new settings apply to them at once, as every policy setting does.
    by: user
    why: "Accepted recommendation: one rule for every setting. Change requests without a review go from mergeable to pending."
    rejected: [apply only to change requests opened later]
  - id: D12
    question: Are chores and docs-only changes exempt?
    answer: No.
    by: user
    why: "Accepted recommendation: calling a change a chore would otherwise skip the review."
    rejected: [exempt chores, exempt docs-only changes]
  - id: D13
    question: When does a posted review reach the verdict?
    answer: In the transaction that stores it.
    by: agent
    why: Every other verdict input works that way, so a client can read the verdict right after the 201.
    rejected: [recompute in a background job]
  - id: D14
    question: What if a change request reaches the review limit of 100 without meeting the policy?
    answer: A person decides on it.
    by: agent
    why: It takes no further review, so waiting for one would hold it forever.
    rejected: [stay pending, raise the limit]
  - id: D15
    question: What does the person answer?
    answer: A review item of kind code_review, with approve and request_change.
    by: user
    why: "Accepted recommendation: every other item that is not a question or a scenario set takes the same two answers."
    rejected: [a reject answer]
  - id: D16
    question: What do verdict reasons and items show of a review?
    answer: Its outline, never a finding's text or the report.
    by: agent
    why: The findings and report can describe security holes, and members can already read them from the review itself.
    rejected: [quote the blocker titles]
  - id: D17
    question: Do the code review rules run before the server has Git facts for the head?
    answer: No. They run once the facts arrive, on the reviews stored by then.
    by: agent
    why: The verdict is pending then anyway, and an answer given without a head never carries to the first real one.
    rejected: [run them without Git facts]
  - id: D18
    question: How does a reader see which review satisfied the requirement?
    answer: The verdict's inputs name the deciding review in code_review, null when none counts. Verdicts stored before the release lack the key, because null would claim that no review counted.
    by: agent
    why: A passing review adds no reason, so nothing else in the verdict would show which one counted.
    rejected: [leave it out]
  - id: D19
    question: With cover_head on, does an approval past a failed review survive a clean rebase or merge of the target?
    answer: Yes, when the diff is identical, as for every other review item. It also survives commits that touch only ignored files.
    by: agent
    why: The change the person judged is the same. A passing review is stricter here, because covers_head needs its commit in the branch.
    rejected: [ask again after every rebase]
  - id: D20
    question: What may the message of code_review_needs_person depend on?
    answer: Only on the change request's reviews, never on the head, on whether a review covers it, or on a policy value.
    by: agent
    why: "Found while building: an approval carries to a new head only while the item's message is the same, and no requirement protected that."
    rejected: [leave it to the builder]
left_to_builder:
  - "Wording of verdict messages and of errors, as long as each names the review or setting at fault and what to do next, and code_review_needs_person says how many reviews failed or that the review limit was reached. The message of code_review_needs_person never depends on the head, the review's coverage or a policy value, because a changed message stops an approval from carrying."
  - "How the dashboard shows the new settings, reasons and item, as long as it follows how it shows the others."
  - "How each requirement is tested, as long as breaking the behavior of any Must scenario fails an automated test."
---

## Why

tbrewer wants to make sure a code review ran, "for reliability of changes", and wants the review's judgment to "be able to be a gate if configured in the policy". Agents run most reviews, so the gate must not keep them "burning tokens on endless reviews and fixes".

## Context

A change request stores `code-review/1` records today, and they never affect its verdict. The policy already gates on required workflows in a similar way: a missing run gives `pending` and a failed one gives `blocked`. A `blocked` reason gives no review item, so a person cannot approve past it. Only a `needs_review` reason gives an item, apart from a `pending` scenario set approval that names a digest.

The released goodflows CLI cannot post a code review yet. A project that turns `required` on before its agents can post one leaves its change requests `pending`. The CLI's `review-policy/1` template also needs the new keys, in a follow-up there.

## Approaches

One setting with levels, such as `off`, `ran` and `passed`, is shorter, but it cannot gate on reviews without requiring them. Gating on findings by severity would let a review that says `ship` hold a merge. We chose separate settings.
