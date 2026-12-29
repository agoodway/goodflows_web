# deployments Specification

## Requirements

### Requirement: Deployment routes require a key of the account
`/api/v1/projects/:project/deployments` and `/api/v1/projects/:project/environments` SHALL accept any active `sk_` or `pk_` key of the project's account for reads and only `sk_` keys for writes (start, set status). A `pk_` key on a write MUST get `403`, a cache key `403` on every route, and a project of another account `404`.

### Requirement: Start a deployment of a published release
`POST /api/v1/projects/:project/deployments` SHALL take a strict JSON body with `version`, `environment` and optional `url` and `external_id`, store a deployment with status `in_progress` and `started_at`, record a `deployment_status_changed` event with `from` null and `to` `in_progress`, and respond `201` with the deployment and its `id`, unless the project already has its `external_id` in that `environment`, which *Repeating a start with an external id* covers. `external_id` SHALL be null, which equals leaving it out, or 1 to 128 bytes matching `[A-Za-z0-9][A-Za-z0-9._:-]*`, case-sensitive. Starts without an `external_id` SHALL each store a new deployment. One that a database timeout or a transient database failure stops SHALL respond `500`, not `503`, because sending it again could store a duplicate. A version that names no published release of the project MUST be `422` on `version`; an invalid `environment`, `url` or `external_id` `422` on that field.

### Requirement: Finish a deployment once
`POST /api/v1/projects/:project/deployments/:id/status` SHALL take `status` `succeeded` or `failed`, set it with `finished_at` on an `in_progress` deployment, record a `deployment_status_changed` event, and respond `200`. Sending the status a finished deployment already has MUST respond `200` and record no event; any other status on a finished deployment MUST be `409`. Any other `status` value is `422`, and an unknown id `404`.

### Requirement: List deployments
`GET /api/v1/projects/:project/deployments` SHALL return the project's deployments newest first, keyset-paged, each with `id`, `version`, `commit`, `environment`, `status`, `url`, `external_id`, `started_at` and `finished_at`, filtered exactly by optional `environment`, `version`, `status` and `external_id`. `commit` SHALL be the full commit SHA of the deployed release and never null, here and in the responses to starting, repeating a start of, and finishing a deployment. Filtering by `external_id` without `environment` SHALL return up to one deployment per environment. `external_id` SHALL be null for a deployment without one, here and in the responses to starting and finishing a deployment. An `external_id` filter that is not a valid `external_id` MUST be `422` on that parameter.

### Requirement: Each environment shows its current release
`GET /api/v1/projects/:project/environments` SHALL list every environment the project has a deployment for, sorted by name, each with `current`: the `version`, `commit` (the release's full commit SHA), `deployment_id` and `deployed_at` (its `finished_at`) of the environment's latest succeeded deployment, the one that finished last, or null when none succeeded. An `in_progress` or `failed` deployment MUST NOT become `current`.

### Requirement: Environments and deployment history in the dashboard
The project page SHALL show each environment with its current version and when it was deployed, and a release's page SHALL list the deployments of that release with environment, status and time, and with the `external_id` of each deployment that has one.

### Requirement: Deployment routes are in the OpenAPI document
The OpenAPI document SHALL describe every deployment and environment route with its parameters, request body and responses.

### Requirement: Repeating a start with an external id
A project SHALL hold at most one deployment per `external_id` in each environment. A start with the same `external_id` in another environment SHALL store its own deployment and record its own event. A start whose `external_id` the project already has in its `environment` SHALL store nothing and record no event. When its `version` and `url` equal the stored deployment's, with an omitted `url` equal to null, it SHALL respond `200` with that deployment in its current status, finished or not, for any `sk_` key of the account. When either differs it MUST be `409` with, under `errors`, a `detail`, `error` `external_id_conflict`, `deployment_id` (the stored deployment's `id`) and `fields` (`version`, `url` or both, whichever differ). An invalid body or a version that names no published release stays `422`. Simultaneous starts with one `external_id` in one environment SHALL store one deployment and record one event, and every other one SHALL be answered as a repeat of it. When the start that others wait on rolls back, one of them SHALL store its own deployment and respond `201`. A start with an `external_id` that a database timeout or a transient database failure stops, including a wait of 15 seconds for another start, SHALL respond `503` with `Retry-After`, and sending the same body again SHALL be safe whether or not the first was stored.
