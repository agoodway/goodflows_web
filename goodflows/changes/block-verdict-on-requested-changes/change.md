---
format: goodflows-change/1
id: block-verdict-on-requested-changes
status: approved
size: small
door: two_way
capabilities: [change-request-review, change-request-dashboard]
depends_on: []
goals:
  - {id: G1, text: "An agent waiting on a change request sees a reviewer's request for changes as a change of verdict state, so goodflows cr wait --until mergeable,blocked returns on every answer a person can give"}
  - {id: G2, text: "A reader of a blocked verdict can tell when the block comes from a reviewer's request rather than from a rule"}
non_goals:
  - {id: N1, text: "Changing the goodflows CLI or the gs-change-request-ship and gf-change-build skills; they live in other repositories"}
  - {id: N2, text: "Changing which reasons the verdict rules produce, or their outcomes"}
  - {id: N3, text: "Blocking on open tasks themselves; the block follows the current answers at the head, not the task list"}
  - {id: N4, text: "Moving the verdict state when the intent scenario set is rejected; it stays pending, so cr wait --until mergeable,blocked does not see that answer. Intent sets are approved before code exists, so the ship loop does not wait on it"}
anti_goals:
  - {id: A1, text: "An API client or the CLI breaking because a verdict field it reads changed or disappeared"}
  - {id: A2, text: "A change request staying blocked by a request a reviewer made at an earlier head"}
decisions:
  - id: D1
    question: Which answers block the verdict?
    answer: "A current request_change or reject answer at the head on any packet item except scenario_set_approval"
    by: user
    why: "Accepted recommendation: these are the two answers that ask the author for work. A scenario_set_approval reject keeps the verdict pending under its own rule, and changing that rule's outcome is out of scope (N2, N4)"
    rejected: [only request_change, include scenario_set_approval rejects]
  - id: D2
    question: How does a reader see why a verdict is blocked when no rule blocks it?
    answer: "The verdict's review object gains requested_changes, the number of packet items whose current answer at the head is request_change or reject; items and cleared keep their meaning"
    by: user
    why: "Accepted recommendation: approach A leaves the reasons unchanged, so without a count a blocked verdict would list only needs_review reasons and give no cause"
    rejected: [keep the verdict format and add a synthetic reason, no new field]
  - id: D3
    question: What lifts the block?
    answer: "The block follows the current answers at the head: it lasts while a packet item has a current request_change or reject answer, and lifts when none does, through a new head, an approve or choose answer replacing it, a new diff set version superseding it, or the item leaving the packet. Reporting an earlier head again brings back that head's block. Marking a task done does not change the verdict. A verdict the rules make pending stays pending, and one they make blocked stays blocked"
    by: user
    why: "Accepted recommendation: answers already bind to the head and to the diff digest, so the block needs no state of its own (N3); a task marked done before a new push has changed nothing a reviewer saw"
    rejected: [completing every task lifts the block]
  - id: D4
    question: What happens to change requests that already hold a request_change or reject answer when this ships?
    answer: "Every draft or open change request is recomputed once after deploy, so one with such an answer at its head shows blocked without waiting for another event. Because review gains a key, this records one verdict_changed event per active change request, as a policy write does. A second run with no input change in between records none"
    by: agent
    why: "Without it, a change request that a reviewer already asked to change keeps reading needs_review until something else recomputes it, which is the gap this change closes"
    rejected: [wait for the next natural recompute]
  - id: D5
    question: Is requested_changes present on every verdict a client reads?
    answer: "Yes. The API returns review.requested_changes on every verdict, 0 when no item is affected, and when the stored review predates this change or is missing. A change request with no stored verdict keeps returning a null verdict, and GET verdict keeps its 404"
    by: agent
    why: "A fixed shape is easier for clients than an optional key, and verdicts stored before the change survive on closed and merged change requests"
    rejected: ["clients treat a missing key as 0", "only present when above 0", "inventing a verdict where none is stored"]
  - id: D6
    question: What happens to the older durable requirements this change contradicts?
    answer: "The build rewrites openspec/specs/change-requests requirements 'Answers resolve needs_review', 'The verdict has four states', 'The verdict takes the highest-precedence outcome' and 'The verdict reports review progress', and the change-request-review scenario 'One of two weakenings accepted', to agree with this change"
    by: agent
    why: "The change-requests capability lives only under openspec; leaving it saying a request_change MUST keep needs_review would leave the two spec trees disagreeing, as summarize-verdict-reasons and add-stored-changes avoided for their own"
    rejected: ["leave the openspec specs as they are"]
  - id: D7
    question: What do released clients see?
    answer: "Released gf-change-build and gs-change-request-ship read the review packet only at needs_review, so until they read cr review or cr tasks when requested_changes is above 0 they report these change requests as blocked by a person with no items. The review packet stays unchanged; its items already carry each answer"
    by: agent
    why: "The skill change is cheap and lives in other repositories (N1); a new packet field would duplicate what items already say"
    rejected: ["a new field on the review packet"]
  - id: D8
    question: Does a change request merged while blocked by requested changes explain the block on its merged page?
    answer: "No; the explanation is for draft and open change requests only"
    by: agent
    why: "The merge report stores no review object, and adding one needs a migration this small change does not otherwise need"
    rejected: ["store review with the merge report"]
  - id: D9
    question: What does a client read for requested_changes when the change request has no stored verdict?
    answer: "Nothing: the verdict stays null and GET verdict stays 404, as D5 says. requested_changes is 0 only on a verdict that is returned, including one whose stored review predates this change or is missing"
    by: agent
    why: "Found while building: the requirement 'The verdict's review object counts requested changes' said requested_changes is 0 when the change request has no stored verdict, which contradicts D5; the API returns no verdict object to carry it, and the code keeps D5's null and 404"
    rejected: ["invent a verdict with requested_changes 0 when none is stored"]
  - id: D10
    question: Where do the durable rewrites D6 names live?
    answer: "In goodflows/specs/change-requests/spec.md and goodflows/specs/change-request-review/spec.md. The requirements and the scenario D6 names are rewritten there; openspec/specs no longer exists"
    by: agent
    why: "Found while building: D6 names openspec/specs/change-requests, but the openspec specs were migrated to goodflows/specs before this change was built, so the rewrites D6 asks for were made in the migrated files"
    rejected: ["recreate openspec/specs/change-requests to hold the rewrites"]
left_to_builder:
  - "Where in the verdict panel the requested-changes explanation sits and its wording, within the requirement 'The verdict panel says when a reviewer's request blocks merging'"
  - "Where in the recompute the block is applied, as long as the verdict rules never read answers or tasks and reasons stay as the rules give them"
  - "How the one-time recompute after deploy runs, as long as an operator can run it again, each change request is recomputed under the row lock answers take, no single transaction holds every active change request, and it covers every draft and open change request of every project. Other effects of re-running the rules with today's code, such as new verdict transitions, are accepted"
  - "Keeping openspec/specs/change-request-review and openspec/specs/change-request-dashboard consistent with these requirements, besides the rewrites D6 names"
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test"
---

## Why

tbrewer found that an agent shipping a change request cannot wait for a person's review. When the verdict reaches `needs_review`, gs-change-request-ship hands the review packet to the user and stops, and `goodflows cr wait` watches only the verdict state. An approve or choose answer that clears every item turns the state `mergeable`, but a `request_change` or `reject` answer leaves it at `needs_review`, so an agent running `cr wait --until mergeable` waits forever while a task sits for it. A separate change, add-project-event-webhooks, wakes harnesses that sleep instead of polling.

## Context

A recompute (`GoodFlows.ChangeRequests.recompute/3`) runs the pure rules, builds the packet items, then calls `GoodFlows.Review.Items.resolve/3` with the current answers at the head. Today `resolve/3` turns `needs_review` into `mergeable` when every item except `scenario_set_approval` has a current `approve` or `choose` answer, and returns the review counts `items` and `cleared`; it changes nothing else. Answers bind to the head they were given at, a new head makes open tasks `stale`, and the recompute already records `verdict_changed` whenever the state or the review counts change. Other events also supersede answers at the same head: storing a new diff set version supersedes every `diff_set_weakened` answer, and an item leaves the packet when its reason stops firing. Reporting an earlier head again brings that head's answers back. The goodflows CLI's `cr wait` compares only the verdict `state`.

The in-flight change reword-scenario-and-claim-review-items also touches change-request-review and change-request-dashboard, mostly item wording, item data and reason messages; its N1 keeps how answers resolve the verdict out of its scope. Its D14 makes a new diff set version supersede `diff_only_set` answers, which would lift a block from such an answer the same way. No requirement overlaps, and tbrewer chose to land this change independently of it.

## Approaches

1. Apply the block where answers already adjust the verdict, after the rules run, and count the affected items in the verdict's review object. Picked: the rules stay a pure function of code, runs and policy, the reasons stay as they are, and the change is small.
2. Add a verdict rule such as `review_task_open` with a blocked outcome. Rejected: the rules would have to read answers or tasks, which they never do today, and a new rule name is a new wire value every client meets.
3. Leave the verdict alone and have agents poll `cr tasks`. Rejected: every client needs a second loop, and `cr wait` still cannot see the answer.
