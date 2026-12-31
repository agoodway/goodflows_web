## ADDED Requirements

### Requirement: Code reviews change the verdict only through the policy
Refs: D1, D16, G2
Under a policy whose `code_review.required` is false and `code_review.failed_outcome` is `ignore`, storing a review SHALL NOT change the verdict's state, its reasons or the review packet. A verdict reason, its message and a review item MUST NOT hold a finding's text or the report.

## REMOVED Requirements

### Requirement: Code reviews never change the verdict
Refs: D1
**Reason**: A project's policy can now require a code review and let its outcome gate the merge.
**Migration**: None. Version 0 leaves both settings off, so verdicts stay as they are until a project turns one on.
