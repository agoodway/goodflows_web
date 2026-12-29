## MODIFIED Requirements

### Requirement: The approver setting decides who may decide
Refs: D3, D8, G2
The approval and rejection routes SHALL apply `scenarios.approver` from the project's current review policy when the decision is made: `any` allows any `sk_` key of the account, `other_member` allows a membership other than the one that opened the change request, and `admin` allows an owner or admin membership. When the key's member is the project's orchestrator, the routes SHALL also refuse it with `403` and `errors.error` `orchestrator_forbidden` while `orchestrator.answer_reviews` is `none`, right after the `scenarios.approver` check. An approval recorded because an intent upload asked for the change's approval SHALL NOT apply the orchestrator's limits again, since `orchestrator.approve_changes` was applied when the change was approved. A refused key MUST get `403` and record nothing.

#### Scenario: Author approves under other_member
- **WHEN** the policy has `approver = "other_member"` and the membership that opened change request 42 approves its intent set
- **THEN** the API responds `403` and records no approval

#### Scenario: Teammate approves under other_member
- **WHEN** the policy has `approver = "other_member"` and another member's `sk_` key approves
- **THEN** the API responds `201`

#### Scenario: Member approves under admin
- **WHEN** the policy has `approver = "admin"` and a key of a `member` role approves
- **THEN** the API responds `403`

#### Scenario: Default approver
- **WHEN** the project has no policy and the author's own key approves
- **THEN** the API responds `201`, because version 0 has `approver = "any"`
