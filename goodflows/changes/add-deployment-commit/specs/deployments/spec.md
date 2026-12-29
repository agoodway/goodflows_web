## MODIFIED Requirements

### Requirement: List deployments
Refs: D1, G1
`GET /api/v1/projects/:project/deployments` SHALL return the project's deployments newest first, keyset-paged, each with `id`, `version`, `commit`, `environment`, `status`, `url`, `external_id`, `started_at` and `finished_at`, filtered exactly by optional `environment`, `version`, `status` and `external_id`. `commit` SHALL be the full commit SHA of the deployed release and never null, here and in the responses to starting, repeating a start of, and finishing a deployment. Filtering by `external_id` without `environment` SHALL return up to one deployment per environment. `external_id` SHALL be null for a deployment without one, here and in the responses to starting and finishing a deployment. An `external_id` filter that is not a valid `external_id` MUST be `422` on that parameter.

### Requirement: Each environment shows its current release
Refs: D2, G1
`GET /api/v1/projects/:project/environments` SHALL list every environment the project has a deployment for, sorted by name, each with `current`: the `version`, `commit` (the release's full commit SHA), `deployment_id` and `deployed_at` (its `finished_at`) of the environment's latest succeeded deployment, the one that finished last, or null when none succeeded. An `in_progress` or `failed` deployment MUST NOT become `current`.
