## RENAMED Requirements

- FROM: `### Requirement: Only the dashboard reads a set's body`
- TO: `### Requirement: Only the dashboard and the only-adds check read a set's body`

## ADDED Requirements

### Requirement: A set only adds scenarios when everything approved stays the same
Refs: D1, D10, D16, A1, A2
A `qa-scenarios.md` file N SHALL only add scenarios to a reference file R exactly when all of these hold:
- both are `qa-scenarios/2` intent sets whose front matter parses;
- N's front matter, compared as parsed values, has the same keys and values as R's, except `scenarios`;
- N's `scenarios` holds every entry of R with the same `id`, `name`, `priority` and `covers`, in the same relative order, and any further entries have ids R does not have (the added scenarios), where ids are compared in string form as uploads compare them, so `1` and `"1"` are the same id;
- each scenario of R has exactly one section in R, and each scenario of N has exactly one section in N, under the rule the dashboard uses: under the `## Scenarios` heading, a level 3 or 4 heading `<id>. <name>` starts a section that runs to the next heading of the same or a higher level, or the end of the file, and headings inside fenced code blocks do not count;
- no added scenario's section lies inside another scenario's section;
- read each body (everything after the front matter) as an alternating sequence of scenario sections and the text between them, including the text before the first section and after the last, where a section that lies inside another scenario's section is part of that section; once N's added sections are dropped and the text on either side of each is joined, N's sequence equals R's piece for piece, with each piece byte-equal to R's except for trailing whitespace (spaces, tabs, carriage returns and newlines) at the end of the piece.

A file byte-equal to R SHALL only add scenarios, with none added, even when R does not meet the conditions above. The server SHALL decide this from the bytes of N and R alone and MUST NOT rely on any section digest a client sent.

#### Scenario: Scenario appended after the last approved one
- **WHEN** R ends with approved scenario 2's last line and a newline, and N appends a blank line and `### 3. Retry (Must)` with its steps after it, with scenario 3 added to the front matter
- **THEN** N only adds scenarios, with scenario 3 added

### Requirement: Added scenarios cover requirements of the reference version
Refs: D2, D3, D12, A3
An added scenario SHALL count only when it has `covers` and every entry names a capability that has a delta in the change version whose file is R, and a requirement under that delta's `## ADDED Requirements` or `## MODIFIED Requirements` heading, matched by exact name; an entry with `scenario` SHALL also name a `#### Scenario:` of that requirement in the delta. Any priority SHALL be allowed. A file with an added scenario that does not count MUST NOT only add scenarios.

## MODIFIED Requirements

### Requirement: Section digests match the scenario IDs
Refs: D8, A2
`sections` MUST hold exactly one entry `{id, sha256}` for each scenario ID in the front matter, with `sha256` 64 lowercase hex characters. A missing, extra or duplicate ID MUST get `422` on `sections`. The server SHALL store the section digests as sent and MUST NOT check them against the body, except that a change approval of a set that adds scenarios SHALL compare them with the sections it splits from `content`.

#### Scenario: Missing section digest
- **WHEN** the front matter lists `S1`, `S2` and `S3` and `sections` has entries only for `S1` and `S2`
- **THEN** the API responds `422` with an error on `sections` and stores nothing

#### Scenario: Uppercase digest
- **WHEN** a `sections` entry has a `sha256` in uppercase hex
- **THEN** the API responds `422` with an error on `sections`

### Requirement: Only the dashboard and the only-adds check read a set's body
Refs: D1
The dashboard MAY split a stored version's Markdown body into scenario sections for display, and the server SHALL split it to decide whether a file only adds scenarios to a reference file. Splitting the body MUST NOT change what an upload accepts, what is stored, or any digest, and uploads SHALL keep parsing only the front matter.

#### Scenario: Body without a Scenarios heading
- **WHEN** a client uploads a set whose body has no `## Scenarios` heading, with valid front matter and sections
- **THEN** the API responds `201` and stores the set as sent

### Requirement: The server parses only the front matter
Refs: D1
`content` MUST start with a YAML front matter block between a first line `---` and the next line `---`. The server SHALL parse only that block to validate and store an upload and MUST NOT interpret the Markdown body, except to split sections as *Only the dashboard and the only-adds check read a set's body* allows. Content without a front matter block, or with front matter that is not a YAML mapping, MUST get `422` on `content`. Validation errors MUST NOT echo submitted values.

#### Scenario: No front matter
- **WHEN** a client uploads `content` that starts with `# QA scenarios`
- **THEN** the API responds `422` with an error on `content` and stores nothing

#### Scenario: Body is not read
- **WHEN** the Markdown body names a scenario `S9` that the front matter does not list
- **THEN** the API stores the set and its scenarios are only those in the front matter

### Requirement: A change approval follows the approved change's bytes
Refs: D5, D7, D8, D13, D15, G1, A4
For an intent upload with `"approval": "change"`, the server SHALL take the project's stored change named by the change request's `change_id`, and the version that approves it: its `approved_version`, or, when it has none, the version stored by its archive push together with the approving move recorded before that push. The reference file SHALL be the `qa-scenarios.md` of the version the approving move named. When such a version exists, the uploaded `content` is byte-equal to the reference file or, when the project's current `scenarios.approver` is `any`, only adds scenarios to it, when it adds at least one scenario each section digest stored with the uploaded version, which for a duplicate upload is the one stored by its first upload, equals the SHA-256 of that scenario's section in `content`, the membership of the approving move still exists, the key that made the move, when the move was made with a key, is neither revoked nor expired, and the project's current `scenarios.approver` allows that membership, where `other_member` allows it when it differs from the membership that pushed the version the approving move named or that membership was deleted, the server SHALL record an `approve` decision on the uploaded digest attributed to that membership and the key that made the approving move, or no key for a move made in the dashboard, with `channel` `change`, a link to the change and the approved version, and the ids of the added scenarios, and the verdict the upload responds with SHALL reflect it. This SHALL hold for a duplicate upload as well as a new version. An upload that stores a new version and records a change approval SHALL write at most one `verdict_changed` event, and SHALL compute it after recording the approval. Otherwise it MUST record nothing, and the upload still succeeds. The reason is `no_approved_change_version` when the change has no approving move behind an approved or archived version, including a change archived before approving moves existed, `content_differs` when it has one but `content` differs from the reference file and does not only add scenarios to it, differs from it while `scenarios.approver` is `other_member` or `admin`, or has a stored section digest that does not match, and `approver_forbidden` when the policy refuses the mover's membership, that membership was deleted, or the key that made the move is revoked or expired. A change approval already standing on the uploaded digest SHALL be handled by *A change approval respects earlier decisions on the digest*, whatever the policy is now. A refused upload SHALL NOT change the change's state. Moving a change out of `ready_for_agent` SHALL NOT change a decision already recorded on a digest. For an approving move made in the dashboard, the `scenario_set_approved` event SHALL have `actor` with the mover's `user_id`, `key_id` null and `channel` `change`.

### Requirement: The upload says whether the change approval was recorded
Refs: D4, D5, D9
The response of an upload with `approval`, `201` or `200`, SHALL carry `change_approval` with `recorded` (boolean) and, when `recorded` is false, `reason`, one of `digest_rejected`, `no_approved_change_version`, `content_differs` or `approver_forbidden`. When `recorded` is true, `change_approval` SHALL carry `added`: the ids, as strings in the set's order, of the scenarios recorded as added on the change approval that stands on the digest, and an empty list when there are none. A response to an upload without `approval` MUST NOT carry `change_approval`. The OpenAPI document SHALL describe `approval` on the upload request and `change_approval`, with `added`, on the response.

### Requirement: Decisions record their channel
Refs: D4, D9, D11
A decision's `channel` SHALL be `cli` for a decision made with an API key through the approval and rejection routes or a review answer, `dashboard`, with the key null, for a decision recorded by a review answer made in the dashboard, `mcp`, with the key null, for one made through an MCP client, and `change` for a change approval. Every decision response SHALL carry `change`: `{id, version, added}` for a change approval, where `id` and `version` name the linked stored change version and `added` lists the ids, as strings in the set's order, of the scenarios the approval recorded as added, and null otherwise, for `sk_` and `pk_` keys alike. A change approval recorded before `added` existed SHALL read `added` as an empty list. Project events SHALL NOT carry `added`. The OpenAPI document SHALL list `change` among the channel values and describe the `change` field.

#### Scenario: Approval from the dashboard
- **WHEN** membership M approves the `scenario_set_approval` item for digest `d2` in the dashboard
- **THEN** `d2` reads as approved, and its decision names M, has no key, and has `channel` `dashboard`
