## ADDED Requirements

### Requirement: The diff-only and proof reasons explain themselves
Refs: D10, G1, A1
The `diff_only_set` reason message SHALL say that no approved scenarios came before the change and that a person must confirm the scenarios written with it are enough. The `proof_below_minimum` reason message SHALL give the number of claims about why the change is safe whose proof is below the policy's minimum, with the right singular or plural, and name that minimum. Both reasons' rule, outcome and subject, and their items' ids, MUST stay as they are. No migration or backfill SHALL rewrite the messages of stored verdicts or merge reports; a verdict recomputed after the change carries the new messages.
