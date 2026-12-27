## ADDED Requirements

### Requirement: Repeating a start with an external id
Refs: D1, D2, D3, D5, D7, D9, D11, D12, D14, G1, A2
A project SHALL hold at most one deployment per `external_id`. A start whose `external_id` the project already has SHALL store nothing and record no event. When its `version`, `environment` and `url` equal the stored deployment's, with an omitted `url` equal to null, it SHALL respond `200` with that deployment in its current status, finished or not, for any `sk_` key of the account. When any of them differs it MUST be `409` with, under `errors`, a `detail`, `error` `external_id_conflict`, `deployment_id` (the stored deployment's `id`) and `fields` (the names that differ). An invalid body or a version that names no published release stays `422`. Simultaneous starts with one `external_id` SHALL store one deployment and record one event, and every other one SHALL be answered as a repeat of it. When the start that others wait on rolls back, one of them SHALL store its own deployment and respond `201`. A start with an `external_id` that a database timeout or a transient database failure stops, including a wait of 15 seconds for another start, SHALL respond `503` with `Retry-After`, and sending the same body again SHALL be safe whether or not the first was stored.

## MODIFIED Requirements

### Requirement: Start a deployment of a published release
Refs: D2, D4, G1
`POST /api/v1/projects/:project/deployments` SHALL take a strict JSON body with `version`, `environment` and optional `url` and `external_id`, store a deployment with status `in_progress` and `started_at`, record a `deployment_status_changed` event with `from` null and `to` `in_progress`, and respond `201` with the deployment and its `id`, unless the project already has its `external_id`, which *Repeating a start with an external id* covers. `external_id` SHALL be null, which equals leaving it out, or 1 to 128 bytes matching `[A-Za-z0-9][A-Za-z0-9._:-]*`, case-sensitive. Starts without an `external_id` SHALL each store a new deployment. A version that names no published release of the project MUST be `422` on `version`; an invalid `environment`, `url` or `external_id` `422` on that field.

### Requirement: List deployments
Refs: D6, D10, D13, G2
`GET /api/v1/projects/:project/deployments` SHALL return the project's deployments newest first, keyset-paged, each with `id`, `version`, `environment`, `status`, `url`, `external_id`, `started_at` and `finished_at`, filtered exactly by optional `environment`, `version`, `status` and `external_id`. `external_id` SHALL be null for a deployment without one, here and in the responses to starting and finishing a deployment. An `external_id` filter that is not a valid `external_id` MUST be `422` on that parameter.

### Requirement: Environments and deployment history in the dashboard
Refs: D8, G2
The project page SHALL show each environment with its current version and when it was deployed, and a release's page SHALL list the deployments of that release with environment, status and time, and with the `external_id` of each deployment that has one.
