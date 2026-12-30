## ADDED Requirements

### Requirement: The detail page shows builders' questions and the orchestrator's decisions
Refs: D1, D5, G1
The change request detail page SHALL show each question with its recommendation, whether it is risky, and its answer with who gave it, when and any note, and the merge approval with who gave it, when and any note. It SHALL show submitted text as plain text, never as markup, and SHALL show a new question, answer or merge approval without a reload.

## MODIFIED Requirements

### Requirement: Dashboard answers follow the API's rules
Refs: D3, D8, D17, G2
The dashboard MUST apply the API's rules on who may answer: any member may answer an item, except that `scenario_set_approval` and `diff_set_weakened` follow the policy's `scenarios.approver`. When the signed-in member may not answer an item, the item MUST show no answer actions and SHALL say who may answer it (`Another member must approve this set` or `An owner or admin must approve this set`). When the member is the project's orchestrator, the limits of `orchestrator.answer_reviews` SHALL apply too, and an item they refuse MUST show no answer actions and SHALL say that the project's orchestrator limit refuses it. Withdrawing an answer stores none, so it is not an answer action here and the orchestrator's limits SHALL NOT apply to it: an item they refuse SHALL still offer the orchestrator Unapprove or Withdraw choice wherever it would offer them to another member.

#### Scenario: Author under other_member
- **WHEN** `scenarios.approver` is `other_member` and the member who opened change request 46 views its `scenario_set_approval` item
- **THEN** the item shows no answer actions and says that another member must approve the set
