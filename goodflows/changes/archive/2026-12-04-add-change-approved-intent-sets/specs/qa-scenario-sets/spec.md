## ADDED Requirements

### Requirement: An intent upload may ask for the change's approval
Refs: D1, N3
A set upload body MAY carry `approval` with the value `"change"`. Any other value of `approval`, and `approval` on an upload whose front matter `source` is `diff`, MUST get `422` with an error on `approval` and store nothing. An upload without `approval` SHALL behave as it does without this field.

### Requirement: A change approval follows the approved change's bytes
Refs: D2, D3, D4, D11, D12, D14, D19, D22, G1, A1
For an intent upload with `"approval": "change"`, the server SHALL look for the newest version of the project's stored change named by the change request's `change_id` whose `status` is `approved` or `archived` and whose `qa-scenarios.md` equals the uploaded `content` byte for byte, whatever the status of later versions. When it finds one, and the project's current `scenarios.approver` allows that version's pushing membership, the server SHALL record an `approve` decision on the uploaded digest attributed to that membership and the key that pushed the version, with `channel` `change` and a link to the version, and the verdict the upload responds with SHALL reflect it. This SHALL hold for a duplicate upload as well as a new version. An upload that stores a new version and records a change approval SHALL write at most one `verdict_changed` event, and SHALL compute it after recording the approval. Otherwise it MUST record nothing, and the upload still succeeds. The reason is `no_approved_change_version` when no version of the change is `approved` or `archived`, `content_differs` when such versions exist but none matches, and `approver_forbidden` when the policy refuses the pushing membership, that membership was deleted, or the key that pushed the version is revoked or expired.

### Requirement: A change approval respects earlier decisions on the digest
Refs: D5, D6, D11, D15, A2
When the uploaded digest's latest decision is `reject`, an upload with `"approval": "change"` MUST record nothing, with reason `digest_rejected`, before any other check. When the matching change version is found and the digest's latest decision is a change approval linked to that version, it SHALL record nothing and report `recorded` true, without applying `scenarios.approver` again.

### Requirement: The upload says whether the change approval was recorded
Refs: D7
The response of an upload with `approval`, `201` or `200`, SHALL carry `change_approval` with `recorded` (boolean) and, when `recorded` is false, `reason`, one of `digest_rejected`, `no_approved_change_version`, `content_differs` or `approver_forbidden`. A response to an upload without `approval` MUST NOT carry `change_approval`. The OpenAPI document SHALL describe `approval` on the upload request and `change_approval` on the response.

## MODIFIED Requirements

### Requirement: Decisions record who decided and how
Refs: D6, D15
Each decision SHALL store `decision` (`approve` or `reject`), the membership, the key, the digest, the `note` (null for approvals), the time, and the `channel`. A decision with the `decision` and `note` of the digest's latest decision, when that was made by the same membership and neither of the two is a change approval, MUST respond `200` and add no row. A change approval equals the latest decision only when that is a change approval linked to the same change version; a decision that is not a change approval never equals a change approval. Decision responses MUST include `decision`, `digest`, `note`, `decided_by` (with `user_id`), `decided_at` and `channel`.

#### Scenario: Approval record
- **WHEN** membership M approves digest `d2` with key K
- **THEN** the response has `decision` `approve`, `digest` `d2`, `decided_by.user_id` M's user id and `channel` `cli`, and the stored row names key K

#### Scenario: Repeated approval
- **WHEN** membership M approves `d2` twice
- **THEN** the first responds `201`, the second `200`, and one decision row exists

#### Scenario: Approval again after another member's rejection
- **WHEN** membership M approves `d2`, membership N rejects `d2`, and M approves `d2` again
- **THEN** the third decision responds `201`, three decision rows exist, and `d2` reads as approved

#### Scenario: Rejection with a different note
- **WHEN** membership M rejects `d2` with note `first`, again with note `first`, then with note `second`
- **THEN** the responses are `201`, `200` and `201`, and two decision rows exist

#### Scenario: Rejection record
- **WHEN** membership M rejects `d2` with note `S2 tests the wrong path`
- **THEN** the response has `decision` `reject` and that `note`, and the row names M, the key, `d2`, the time and `channel` `cli`

#### Scenario: Public key reads decisions
- **WHEN** a client with a `pk_` key reads a version with a rejection
- **THEN** that decision has `note` null and `decided_by.user_id` null

### Requirement: A set is uploaded as the raw Markdown file
Refs: D1
`POST /api/v1/projects/:project/change-requests/:number/scenario-sets` SHALL accept a JSON object with exactly `content` (the set file as a string) and `sections` (one entry per scenario), and optionally `approval`. The server MUST store `content` byte for byte and MUST NOT reformat it. A body over 1 MiB MUST get `413`, a non-JSON content type `415`, and an unknown key `422`.

#### Scenario: Content stored as sent
- **WHEN** a client uploads `content` with CRLF line endings and trailing spaces
- **THEN** a later read of that version returns `content` with the same CRLF line endings and trailing spaces

#### Scenario: Unknown body key
- **WHEN** an upload body has a `digest` key besides `content`, `sections` and `approval`
- **THEN** the API responds `422` with `has an unknown field` on `body` and stores nothing

#### Scenario: Oversized set
- **WHEN** a client uploads a body of 1,048,577 bytes
- **THEN** the API responds `413` and stores nothing

### Requirement: Decisions record their channel
Refs: D8, D17, D18, G2, A3
A decision's `channel` SHALL be `cli` for a decision made with an API key through the approval and rejection routes or a review answer, `dashboard`, with the key null, for a decision recorded by a review answer made in the dashboard, `mcp`, with the key null, for one made through an MCP client, and `change` for a change approval. Every decision response SHALL carry `change`: `{id, version}` of the linked stored change version for a change approval, and null otherwise, for `sk_` and `pk_` keys alike. The OpenAPI document SHALL list `change` among the channel values and describe the `change` field.

#### Scenario: Approval from the dashboard
- **WHEN** membership M approves the `scenario_set_approval` item for digest `d2` in the dashboard
- **THEN** `d2` reads as approved, and its decision names M, has no key, and has `channel` `dashboard`
