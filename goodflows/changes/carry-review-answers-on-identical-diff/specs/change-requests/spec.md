## MODIFIED Requirements

### Requirement: Git facts documents are validated
Refs: D1, D6
A `git-facts/1` document MUST contain only `format` (`git-facts/1`), `head`, `target` (only `branch` and `merge_base`), `commits` and `diff` (only `files` and an optional `patch_id`). Every SHA MUST be 40 or 64 lowercase hex characters. `diff.patch_id`, when present, MUST be 40 or 64 lowercase hex characters; it is the client's fingerprint of the diff from `target.merge_base` to `head`. A re-report that differs from the stored report for its head and target branch only by having or lacking `diff.patch_id` SHALL be treated as an equal report, and the stored value stays. `target.branch` MUST equal the change request's `target_branch`. `commits` MUST be oldest first and its last `sha` MUST equal `head`; it MAY be empty only when `head` equals `target.merge_base`. Violations MUST return `422` on the key.

#### Scenario: Wrong format
- **WHEN** a document has `format` `git-facts/2`
- **THEN** the API responds `422` with an error on `format` and stores nothing

#### Scenario: Target branch mismatch
- **WHEN** a change request targets `main` and a document has `target.branch` `release`
- **THEN** the API responds `422` with an error on `target.branch` and stores nothing

#### Scenario: Last commit is not the head
- **WHEN** a document's last commit `sha` differs from `head`
- **THEN** the API responds `422` with an error on `commits` and stores nothing

#### Scenario: Uppercase SHA
- **WHEN** a document's `head` contains uppercase hex digits
- **THEN** the API responds `422` with an error on `head`

#### Scenario: Malformed patch id
- **WHEN** a document has `diff.patch_id` `abc`
- **THEN** the API responds `422` with an error on `diff.patch_id` and stores nothing

#### Scenario: Fingerprint added on re-report
- **WHEN** head `H2` was reported without `diff.patch_id` and the same report is sent again with one
- **THEN** the API responds `200`, stores nothing, and `H2` still has no fingerprint
