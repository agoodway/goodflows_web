## MODIFIED Requirements

### Requirement: An approved intent set is required
Refs: D6, G1
With `scenarios.require_approved_intent` true and a linked change whose approved version is not a `chore`, or that has no approved version, the verdict MUST be `pending` with reason `scenario_set_approval` while the change request has no intent set or its current intent version's digest is not approved (its latest decision is not `approve`). The reason's `subject` MUST be `[<current digest>]`, or `[]` when no intent set exists. A linked change whose approved version is a `chore` SHALL add no `scenario_set_approval` reason; an intent set uploaded for it that no one approved SHALL stay ungraded, as today. No other verdict rule SHALL depend on the type. The type SHALL take effect the next time a verdict is computed; the approving move SHALL NOT recompute verdicts.

#### Scenario: No intent set yet
- **WHEN** change request 42 links `add-export`, has no intent set, and the policy requires an approved intent set
- **THEN** the verdict is `pending` with a `scenario_set_approval` reason whose `subject` is `[]`

#### Scenario: Unapproved edit
- **WHEN** digest `d1` was approved and version 2 with digest `d2` is uploaded
- **THEN** the verdict is `pending` with a `scenario_set_approval` reason with `subject` `["d2"]`

#### Scenario: Rejected digest
- **WHEN** digest `d2` is current and its latest decision is a rejection
- **THEN** the verdict is `pending` with a `scenario_set_approval` reason with `subject` `["d2"]`

#### Scenario: Default policy
- **WHEN** a project on policy version 0 has a change request linking `add-export` with no intent set
- **THEN** no `scenario_set_approval` reason is added

#### Scenario: Approval not required
- **WHEN** `require_approved_intent` is false and the current intent version is unapproved
- **THEN** no `scenario_set_approval` reason is added and the intent set's results are graded
