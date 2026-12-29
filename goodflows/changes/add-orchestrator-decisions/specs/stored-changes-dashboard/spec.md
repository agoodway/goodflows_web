## MODIFIED Requirements

### Requirement: Dashboard writes are made as the signed-in member
Refs: D3, G2
Every create, move, placement, field edit, tag change and save from the dashboard SHALL be allowed to any member of the account, whatever their role, except the approving move, which SHALL follow `scenarios.approver` and, for the project's orchestrator, `orchestrator.approve_changes`, applied to the signed-in member's membership. Each SHALL check the membership when it runs; a user no longer a member of the account SHALL have nothing written and be sent to their accounts page, `/dashboard`, which opens an account they still belong to. Each SHALL be credited to the member's membership with no key: the move it records SHALL read `key_id` null on the change's moves list, a version it stores SHALL have the member as pusher and no key, and the event it records SHALL have `actor` with the member's `user_id`, `key_id` null and `channel` `dashboard`.
