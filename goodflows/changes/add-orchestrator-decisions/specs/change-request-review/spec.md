## MODIFIED Requirements

### Requirement: Who may answer
Refs: D3, D4, D5, D8, D16, G2
Any `sk_` key of the account SHALL answer any item except `scenario_set_approval` and `diff_set_weakened`. Answers on those two kinds MUST follow the policy's `scenarios.approver`: `any` allows any `sk_` key, `other_member` requires a membership other than the one that opened the change request, and `admin` requires an owner or admin. When the answerer is the project's orchestrator, `orchestrator.answer_reviews` of the current policy SHALL also allow the item, for an answer and for a re-applied one: `none` allows no item, `ordinary` every item except those of kind `sensitive_path`, `one_way_door` and `question` and a `merge_conflict_resolved` item whose subject names a policy glob, and `any` every item. This check SHALL come right after the `scenarios.approver` check, so that refusal wins when both refuse. Answers the orchestrator already gave SHALL keep carrying to new heads as other members' do, whatever the limits say now. An answer that limit refuses MUST return `403` with `errors.error` `orchestrator_forbidden`. A refused answer MUST return `403` and store nothing. `pk_` and `ck_` keys MUST return `403`.

#### Scenario: Author approves under other_member
- **WHEN** `scenarios.approver` is `other_member` and the membership that opened the change request answers `approve` on its `scenario_set_approval` item
- **THEN** the API responds `403` and stores nothing

#### Scenario: Author accepts a weakened diff set under other_member
- **WHEN** `scenarios.approver` is `other_member` and the membership that opened the change request answers `approve` on its `diff_set_weakened` item
- **THEN** the API responds `403` and stores nothing

#### Scenario: Non-admin answers a one-way door
- **WHEN** `scenarios.approver` is `admin` and a member who is not admin answers `approve` on a `one_way_door` item
- **THEN** the API responds `201`

#### Scenario: Public key answers
- **WHEN** a client with a `pk_` key posts an answer
- **THEN** the API responds `403` and stores nothing
