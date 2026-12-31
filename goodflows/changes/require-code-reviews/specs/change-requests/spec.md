## ADDED Requirements

### Requirement: A required code review holds the verdict until one counts
Refs: D2, D4, D5, D12, D17, D18, G1
Only a code review whose `dirty` is false SHALL count for the verdict, whichever commit it names. The newest stored counting review decides. With `code_review.required` true, the verdict MUST have reason `code_review_missing` (outcome `pending`, `subject` `[]`) while no review counts or, with `code_review.cover_head` true, while the deciding review's `covers_head`, judged under the policy version the verdict is computed with, is false. `code_review_missing` MUST NOT fire together with `code_review_failed` or `code_review_needs_person`. The rule SHALL apply to every `draft` and `open` change request, whatever the linked change's type and whichever files the diff changes. None of the three code review rules SHALL run while `git_facts_missing` fires. The `inputs` of every verdict computed from now on SHALL hold `code_review`, the deciding review's `review_id` whether or not a rule ran, or null when no review counts; a verdict stored earlier SHALL be served without the key.

### Requirement: A failed code review follows the policy
Refs: D2, D3, D4, D8, D20, G2
A code review has failed when its `outcome` is `fix_first` or `dont_ship`. While the deciding review has failed, whether or not it covers the head: with `code_review.failed_outcome` `blocked` the verdict MUST have reason `code_review_failed` (outcome `blocked`), with `needs_review` it MUST have reason `code_review_needs_person` (outcome `needs_review`), and with `ignore` the outcome SHALL add no reason. Both reasons have `subject` `[<review_id>]` of the deciding review. This SHALL hold with `code_review.required` false too. The message of `code_review_needs_person` MUST NOT depend on the head, on whether a review covers it, or on a policy value, because an approval carries only while the message is the same.

### Requirement: Repeated failed code reviews go to a person
Refs: D2, D6, D10, D14, G3, A1
With `code_review.failed_outcome` `blocked`, `code_review_needs_person` SHALL replace `code_review_failed` once the number of failed counting reviews stored since the newest counting review with outcome `ship`, or since the first review when there is none, reaches `code_review.max_failed`. A new head, a policy version and an answer MUST NOT restart that count. When a change request already holds the most code reviews it can take, `code_review_needs_person` SHALL also replace `code_review_missing` and `code_review_failed`; its `subject` is then the `review_id` of the deciding review, or of the newest stored review when none counts.

## MODIFIED Requirements

### Requirement: The verdict covers only the last reported head
Refs: D4, D5
The verdict MUST be computed for the change request's current head only. Inputs for other heads, including claims and workflow runs on earlier heads, MUST NOT affect it. There are four exceptions: a code review, which counts whichever commit it names; a verify run on an earlier commit that counts for the head under the verify-runs rule for when a run counts for a change request; a merge-result verify run that decides the merge-result check of the `merge-coordination` capability; and a workflow run on the commit of an applying resolution, which decides that capability's required-workflow gate on the resolved merge commit.

#### Scenario: Workflow passed on an earlier head
- **WHEN** `ci` passed on `H1`, the head is now `H2`, and `ci` has no run on `H2`
- **THEN** the verdict is `pending` with a `required_workflow_missing` reason whose `subject` is `["ci"]`

#### Scenario: Verify run before a docs-only commit
- **WHEN** a final clean verify run graded the approved intent digest on `H1`, and the head is now `H2`, whose only commit after `H1` changes paths matching `evidence.ignore_paths`
- **THEN** the run counts for the verdict at `H2`

#### Scenario: Merge-result run on a merge commit
- **WHEN** CR 42 at head `H` holds a lease with `base` `B`, regrading applies, and a final clean run with `merge_result` `{base: B, commit: M}` and `source.commit` `M` passes every Must of the approved intent set
- **THEN** the merge-result check passes, although `M` is not `H`

### Requirement: Verdicts are recomputed when an input changes
Refs: D11, D13, G1
A `draft` or `open` change request's verdict MUST be recomputed in the transaction that accepts a Git facts report that sets the head, a claims upload, a state change, a new code review, or a workflow run whose `source.commit` is its head. A new policy version MUST recompute every `draft` and `open` change request of the project, in that transaction up to a configured count (default 100) and otherwise in a background job. `closed` and `merged` verdicts MUST NOT be recomputed.

#### Scenario: Workflow run on the head
- **WHEN** a change request's verdict is `pending` only because `ci` has no run on head `H`, and a passed `ci` run with `source.commit` `H` is uploaded
- **THEN** a show right after the upload returns the recomputed verdict without that reason

#### Scenario: New policy version
- **WHEN** an admin writes a policy version that sets `claims.one_way_door` to `ignore`
- **THEN** each `open` change request whose only reason was `one_way_door` now has verdict `mergeable` and `policy_version` equal to the new version

#### Scenario: Closed change request
- **WHEN** a `closed` change request's head gets a new workflow run
- **THEN** its verdict is unchanged

#### Scenario: Reopen recomputes
- **WHEN** a policy version is written while a change request is `closed`, and it is then reopened
- **THEN** its verdict names the new policy version
