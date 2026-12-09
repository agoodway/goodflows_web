## ADDED Requirements

### Requirement: Deployment routes require a key of the account
Refs: D2, G2
`/api/v1/projects/:project/deployments` and `/api/v1/projects/:project/environments` SHALL accept any active `sk_` or `pk_` key of the project's account for reads and only `sk_` keys for writes (start, set status). A `pk_` key on a write MUST get `403`, a cache key `403` on every route, and a project of another account `404`.

### Requirement: Start a deployment of a published release
Refs: D5, D6, D16, D7, G2
`POST /api/v1/projects/:project/deployments` SHALL take a strict JSON body with `version`, `environment` and optional `url`, store a deployment with status `in_progress` and `started_at`, record a `deployment_status_changed` event with `from` null and `to` `in_progress`, and respond `201` with the deployment and its `id`. A version that names no published release of the project MUST be `422` on `version`; an invalid `environment` or `url` `422` on that field.

### Requirement: Finish a deployment once
Refs: D6, D13, D7
`POST /api/v1/projects/:project/deployments/:id/status` SHALL take `status` `succeeded` or `failed`, set it with `finished_at` on an `in_progress` deployment, record a `deployment_status_changed` event, and respond `200`. Sending the status a finished deployment already has MUST respond `200` and record no event; any other status on a finished deployment MUST be `409`. Any other `status` value is `422`, and an unknown id `404`.

### Requirement: List deployments
Refs: G2
`GET /api/v1/projects/:project/deployments` SHALL return the project's deployments newest first, keyset-paged, each with `id`, `version`, `environment`, `status`, `url`, `started_at` and `finished_at`, filtered exactly by optional `environment`, `version` and `status`.

### Requirement: Each environment shows its current release
Refs: D6, D15, D18, A3, G2
`GET /api/v1/projects/:project/environments` SHALL list every environment the project has a deployment for, sorted by name, each with `current`: the `version`, `deployment_id` and `deployed_at` (its `finished_at`) of the environment's latest succeeded deployment, the one that finished last, or null when none succeeded. An `in_progress` or `failed` deployment MUST NOT become `current`.

### Requirement: Environments and deployment history in the dashboard
Refs: G3
The project page SHALL show each environment with its current version and when it was deployed, and a release's page SHALL list the deployments of that release with environment, status and time.

### Requirement: Deployment routes are in the OpenAPI document
Refs: G2
The OpenAPI document SHALL describe every deployment and environment route with its parameters, request body and responses.
