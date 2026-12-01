## ADDED Requirements

### Requirement: The verdict panel says when a reviewer's request blocks merging
Refs: D2, D8, G2
For a `draft` or `open` change request whose stored verdict is `blocked` with `review.requested_changes` above 0, the verdict panel SHALL say that a reviewer asked for changes, give the number of items, and lead to those items, which stay listed after their tasks are marked done, in addition to what the panel shows today.
