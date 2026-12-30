## MODIFIED Requirements

### Requirement: The packet describes the current head
Refs: D6, D10, G1
The packet SHALL return `data` with `number`, `head`, `base` (`branch`, `merge_base`), `policy_version`, `verdict` (the verdict state at the head), `passed`, `pending`, `blocked`, and `items`. `head` and `base` MUST be null when no `git-facts` report exists. `passed` MUST hold `must`, `should` (scenarios passed in counted runs) and `workflows` (required workflows passed on the head). The packet MUST come from the stored verdict at the current head and policy version.

#### Scenario: Header of a packet
- **WHEN** change request 42 has head `a1b2c3d…`, merge base `9f8e7d6…` on `main`, policy version 7, 6 Must and 2 Should scenarios passed and `ci` passed
- **THEN** the packet has `head` `a1b2c3d…`, `base` `{"branch": "main", "merge_base": "9f8e7d6…"}`, `policy_version` `7`, and `passed` `{"must": 6, "should": 2, "workflows": ["ci"]}`

#### Scenario: No facts reported yet
- **WHEN** change request 43 has no `git-facts` report
- **THEN** the packet has `head` null, `base` null, `verdict` `pending`, an empty `items` list, and a `pending` entry with rule `git_facts_missing`

#### Scenario: Intent set to approve before code
- **WHEN** change request 42 links a change not approved as a `chore`, has no `git-facts` report, `scenarios.require_approved_intent` is `true`, and its current intent version has unapproved digest `5e1c…`
- **THEN** the packet has `head` null, `base` null, `verdict` `pending`, a `pending` entry with rule `git_facts_missing`, and exactly one item, of kind `scenario_set_approval` with subject `["5e1c…"]` and `answer` null

#### Scenario: Mergeable change request
- **WHEN** change request 44's verdict is `mergeable` with no reasons
- **THEN** the packet has `verdict` `mergeable` and empty `items`, `pending` and `blocked` lists

### Requirement: Pending and blocked reasons are context only
Refs: D6, D10, G1
Every `pending` and `blocked` reason of the verdict SHALL appear in the packet's `pending` or `blocked` list with its `rule`, `subject` and `message`. These entries MUST NOT be items, MUST NOT carry an `id` or allowed answers, and MUST NOT be answerable. The one exception is a `scenario_set_approval` reason whose `subject` names a digest (an intent version exists): it SHALL be an item although its outcome is `pending`. With `subject` `[]` it stays in the `pending` list. A linked change whose approved version is a `chore` gives no `scenario_set_approval` reason, so its packet SHALL have neither the item nor the `pending` entry.

#### Scenario: Missing workflow run
- **WHEN** change request 42 has no run of required workflow `ci` on its head
- **THEN** the packet's `pending` list has an entry with rule `required_workflow_missing` and subject `["ci"]`, and no item refers to it

#### Scenario: Failed Must scenario
- **WHEN** a counted run failed Must scenario `S3` of the intent set
- **THEN** the packet's `blocked` list has a `must_failed` entry with subject `["intent", "S3"]` and no item for `S3` exists

#### Scenario: No intent set yet
- **WHEN** change request 42 links a change not approved as a `chore`, has no intent set, and `scenarios.require_approved_intent` is `true`
- **THEN** the packet's `pending` list has a `scenario_set_approval` entry with subject `[]` and no `scenario_set_approval` item exists

#### Scenario: Unapproved intent set
- **WHEN** change request 42 links a change not approved as a `chore`, its current intent set version is not approved and `scenarios.require_approved_intent` is `true`
- **THEN** the packet has a `scenario_set_approval` item, and the `pending` list does not repeat that reason
