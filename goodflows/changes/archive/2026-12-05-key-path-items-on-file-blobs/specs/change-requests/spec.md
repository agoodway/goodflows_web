## MODIFIED Requirements

### Requirement: Git facts documents are validated
Refs: D5
A `git-facts/1` document MUST contain only `format` (`git-facts/1`), `head`, `target` (only `branch` and `merge_base`), `commits` and `diff` (only `files` and an optional `patch_id`). Every SHA MUST be 40 or 64 lowercase hex characters. `diff.patch_id`, when present, MUST be 40 or 64 lowercase hex characters; it is the client's fingerprint of the diff from `target.merge_base` to `head`. A re-report that differs from the stored report for its head and target branch only by having or lacking `diff.patch_id`, or `blob` on file entries, SHALL be treated as an equal report, and the stored report stays. `target.branch` MUST equal the change request's `target_branch`. `commits` MUST be oldest first and its last `sha` MUST equal `head`; it MAY be empty only when `head` equals `target.merge_base`. Violations MUST return `422` on the key.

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

### Requirement: Git facts are reported once per head and target branch
Refs: D5, D10
`POST .../change-requests/:number/git-facts` SHALL accept one `git-facts/1` document per head and `target.branch` of a `draft` or `open` change request. A first report MUST respond `201` and make its head current. An equal report (same canonical JSON digest, or differing from the stored report only by having or lacking `diff.patch_id` or `blob` on file entries, whose stored values stay) MUST respond `200`, store nothing, and make its head current again. Any other different report for a stored pair, including one whose `blob` on an entry has another value, MUST respond `409`. The verdict MUST use only the report for the current head and `target_branch`. A server without this equality rule (after a rollback) answers `409` to a re-report of a head stored with `blob`, until the rule is deployed again.

#### Scenario: First report
- **WHEN** a client reports Git facts for head `H1` on a `draft` change request
- **THEN** the API responds `201` and the change request's `head` is `H1`

#### Scenario: Exact retry
- **WHEN** a client reports the same document for the current head `H1` again with object keys in a different order
- **THEN** the API responds `200` and nothing changes

#### Scenario: Different report for the same head
- **WHEN** Git facts for `H1` are stored and a client reports `H1` with a different `target.merge_base`
- **THEN** the API responds `409` and the stored report is unchanged

#### Scenario: The base moved
- **WHEN** a client reports `H1`, then `H2`
- **THEN** both respond `201` and the change request's `head` is `H2`

#### Scenario: Re-reporting an earlier head
- **WHEN** a client reports `H1`, then `H2`, then the identical `H1` document again
- **THEN** the third report responds `200` and the change request's `head` is `H1`

#### Scenario: Same head, another target branch
- **WHEN** Git facts for `H1` targeting `a` are stored, the change request's `target_branch` becomes `main` (a retarget, see `add-change-request-merge`), and a client reports `H1` targeting `main`
- **THEN** the API responds `201`, both reports are kept, and the verdict uses the `main` report

#### Scenario: Closed change request
- **WHEN** a client reports Git facts for a `closed` or `merged` change request
- **THEN** the API responds `409` and stores nothing

### Requirement: Git facts file entries are validated
Refs: D1, G2, A2, D9
Each commit MUST contain only `sha`, `parents` (a nonempty array of SHAs) and `changed_files`. Each file entry in `changed_files` and `diff.files` MUST contain `path`, `status` (`added`, `modified`, `deleted`, `renamed`, `copied` or `type_changed`), and nonnegative integer `additions` and `deletions`, and MAY contain `blob`. `old_path` MUST be present for `renamed` and `copied` and absent otherwise. `blob`, when present, MUST be 40 or 64 lowercase hex characters, the git object id of the file at `head` for a `diff.files` entry and at that commit for a `changed_files` entry, and MUST be absent when `status` is `deleted`. `blob` is absent for submodules, and the server does not check this. Any other key on a file entry MUST return `422` with `has an unknown field` on that entry, as before. Paths MUST be 1 to 4,096 bytes, relative, without control characters, and unique within a list. The OpenAPI document SHALL describe `blob`.

#### Scenario: Rename without old path
- **WHEN** a `diff.files` entry has `status` `renamed` and no `old_path`
- **THEN** the API responds `422` with an error on `diff.files[<index>].old_path`

#### Scenario: Old path on a modified file
- **WHEN** a `diff.files` entry has `status` `modified` and an `old_path`
- **THEN** the API responds `422` with an error on `diff.files[<index>].old_path`

#### Scenario: Unknown status
- **WHEN** a file entry has `status` `unmerged`
- **THEN** the API responds `422` with an error on that entry's `status`

#### Scenario: Absolute path
- **WHEN** a `diff.files` entry has `path` `/etc/passwd`
- **THEN** the API responds `422` with an error on `diff.files[<index>].path`

#### Scenario: Duplicate path
- **WHEN** `diff.files` lists `lib/a.ex` twice
- **THEN** the API responds `422` with an error on `diff.files`

#### Scenario: Blob on a deleted file
- **WHEN** a `changed_files` entry has `status` `deleted` and a `blob`
- **THEN** the API responds `422` with an error on that entry's `blob` and stores nothing
