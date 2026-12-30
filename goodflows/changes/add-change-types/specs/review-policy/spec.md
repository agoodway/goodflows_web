## MODIFIED Requirements

### Requirement: Scenario settings are opt-in
Refs: D6, G1
Only the scenario settings SHALL depend on the linked change, and version 0 turns each of them off. `scenarios.require_approved_intent` true holds a change request `pending` until it has an approved intent set, which needs a linked change, or a diff scenario set, except that a change request linking a change whose approved version is a `chore` needs neither. `scenarios.spec_gaps` reads the intent set's coverage of spec scenarios. `scenarios.diff_only` applies only under `require_approved_intent`. `scenarios.should_failures` applies to any uploaded scenario set, intent or diff. A project that links changes opts in by writing a version that sets `require_approved_intent` true and, if wanted, `spec_gaps` `needs_review`.

#### Scenario: Project opts in to scenario gating
- **WHEN** an admin writes a policy with `scenarios.require_approved_intent` true and a change request has no `change_id` and no diff scenario set
- **THEN** its verdict has a `scenario_set_missing` reason with outcome `pending`
