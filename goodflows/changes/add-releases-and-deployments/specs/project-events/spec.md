## ADDED Requirements

### Requirement: Release and deployment events are recorded in the project feed
Refs: D7, D14
The feed SHALL record `release_published` once when a release becomes `published`, with `data` `version`, `commit` and `file_count`, and `deployment_status_changed` once when a deployment starts and once when it finishes, with `data` `deployment_id`, `version`, `environment`, `from` (null when it starts) and `to`. Each is written in the transaction that makes the change, with `number` null, and its `actor` is the key and its membership. The OpenAPI document SHALL list both types with their payload fields.
