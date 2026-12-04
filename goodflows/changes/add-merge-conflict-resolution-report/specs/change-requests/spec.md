## MODIFIED Requirements

### Requirement: The merge record keeps the verdict at merge
Refs: D7, D11, D17
The response's `merge` MUST hold `merged_commit`, `target_branch`, `merged_at`, the `head`, the `verdict_state`, `policy_version` and `reasons` of the verdict at that head, `merged_without_mergeable_verdict`, `merged_without_lease`, `head_count`, `fix_iterations`, `conflict_resolved` and `resolution`. `conflict_resolved` MUST be true when a reported resolution applied to the change request at merge, with `resolution` holding its `commit`, `base`, `paths` and `patch_id`, whether or not `merged_commit` equals that `commit`, and false with `resolution` null otherwise. `conflict_resolved` and `resolution` MUST be null for a merge recorded before they existed. `head_count` and `fix_iterations` MUST be null for a merge recorded before they existed. These values MUST NOT change after the merge is recorded.

#### Scenario: Verdict stored with the merge
- **WHEN** an `open` change request whose verdict at head `H` is `needs_review` under policy version `4` with one `one_way_door` reason is reported merged
- **THEN** `merge` has `head` `H`, `verdict_state` `needs_review`, `policy_version` `4`, and `reasons` with that `one_way_door` reason

#### Scenario: Merge record after a policy change
- **WHEN** a change request was merged under policy version `4` and an admin then writes version `5`
- **THEN** its `merge.policy_version` is still `4` and `merge.reasons` are unchanged

#### Scenario: Merge recorded before the counts existed
- **WHEN** a client shows a change request merged before `head_count` and `fix_iterations` were added
- **THEN** `merge.head_count` and `merge.fix_iterations` are null

### Requirement: The verdict covers only the last reported head
Refs: D5
The verdict MUST be computed for the change request's current head only. Inputs for other heads, including claims and workflow runs on earlier heads, MUST NOT affect it. There are three exceptions: a verify run on an earlier commit that counts for the head under the verify-runs rule for when a run counts for a change request, a merge-result verify run that decides the merge-result check of the `merge-coordination` capability, and a workflow run on the commit of an applying resolution, which decides that capability's required-workflow gate on the resolved merge commit.

#### Scenario: Workflow passed on an earlier head
- **WHEN** `ci` passed on `H1`, the head is now `H2`, and `ci` has no run on `H2`
- **THEN** the verdict is `pending` with a `required_workflow_missing` reason whose `subject` is `["ci"]`

#### Scenario: Verify run before a docs-only commit
- **WHEN** a final clean verify run graded the approved intent digest on `H1`, and the head is now `H2`, whose only commit after `H1` changes paths matching `evidence.ignore_paths`
- **THEN** the run counts for the verdict at `H2`

#### Scenario: Merge-result run on a merge commit
- **WHEN** CR 42 at head `H` holds a lease with `base` `B`, regrading applies, and a final clean run with `merge_result` `{base: B, commit: M}` and `source.commit` `M` passes every Must of the approved intent set
- **THEN** the merge-result check passes, although `M` is not `H`
