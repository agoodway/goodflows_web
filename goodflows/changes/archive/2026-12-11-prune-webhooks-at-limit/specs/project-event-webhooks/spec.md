## MODIFIED Requirements

### Requirement: A project holds at most 100 webhooks
Refs: D1, D6, G1
Registering a new webhook when the project already holds 100, active or disabled, and none of them is prunable SHALL return `422` with its error on `detail`, not on `url`, `types` or `change_request`, and create nothing; concurrent registrations MUST NOT take a project past 100. Re-registering an existing webhook SHALL succeed at the limit.

## ADDED Requirements

### Requirement: A new webhook at the limit replaces the oldest prunable webhook
Refs: D1, D2, D3, D4, D5, D6, D8, D9, D10, G1, A1
When a registration would create a new webhook and the project already holds 100 webhooks of which at least one is prunable, the server SHALL delete at most one prunable webhook, with its pending deliveries, and only while the project still holds 100 as the registration counted it, and create the new webhook, returning the usual `201`. A `DELETE` or cleanup that commits concurrently with the registration MAY leave the project below 100 after the prune. A prunable webhook is one that is `disabled`, or `active` and naming a change request that is `merged` or `closed` when the registration runs. The server SHALL pick a `disabled` webhook first, the one disabled earliest; otherwise the webhook of a finished change request whose finish is earliest, where finish is the later of the change request's latest merge or close and the webhook's first registration. Ties go to the webhook registered first, then the lowest id. An `active` webhook with `change_request` null or naming an open change request MUST NOT be deleted. A registration that does not commit SHALL delete nothing. As after `DELETE`, a request already in flight to the deleted webhook when the registration commits may still arrive. When a registration deletes a webhook, the server SHALL log the project and the deleted webhook's id, and MUST NOT log its URL or `auth_token`.

