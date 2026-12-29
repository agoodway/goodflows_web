---
format: qa-scenarios/2
source: intent
change: "add-deployment-commit"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "Every deployment response names the deployed release's commit"
    priority: must
    covers:
      - capability: "deployments"
        requirement: "List deployments"
        implied: true
  - id: 2
    name: "An environment's commit follows its current release"
    priority: must
    covers:
      - capability: "deployments"
        requirement: "Each environment shows its current release"
        implied: true
---

# QA: add-deployment-commit

Run these against the isolated server the verify skill launches, with an `sk_` key of Acme Corp. Give each scenario its own new project. In each project, publish release `1.0.0` with a 40 character commit and then release `2.0.0` with a different, 64 character commit. Neither release needs files.

## Scenarios

### 1. Every deployment response names the deployed release's commit (Must)

1. Start a deployment of `1.0.0` to `production` with `external_id` `ship:1`
   - Expect: `201`, and `commit` equals all 40 characters of the commit of `1.0.0`
2. Send the same start again
   - Expect: `200` with the same `id` and the same `commit`
3. Finish that deployment as `succeeded`
   - Expect: `200` with the same `commit`
4. Start a deployment of `2.0.0` to `staging` without an `external_id`, then finish it as `failed`
   - Expect: `201` and then `200`, and in both `commit` equals all 64 characters of the commit of `2.0.0`
5. List the project's deployments
   - Expect: two deployments, each with the commit of its own `version`
6. Read the server's OpenAPI document
   - Expect: `commit` is a required string that is not nullable, both in a deployment and in an environment's `current`

### 2. An environment's commit follows its current release (Must)

1. Start a deployment of `2.0.0` to `production`, finish it as `succeeded`, and list the environments
   - Expect: `production` has a `current` with `version` `2.0.0` and the full commit of `2.0.0`
2. Start a deployment of `1.0.0` to `production` and list the environments before finishing it
   - Expect: `current` still has `version` `2.0.0` and the commit of `2.0.0`
3. Finish the deployment of `1.0.0` as `succeeded` and list the environments
   - Expect: `current` has `version` `1.0.0` and the full commit of `1.0.0`, although `2.0.0` is the newer release
4. Start a deployment of `2.0.0` to `staging`, finish it as `failed`, and list the environments
   - Expect: `staging` has `current` null, and `production` is unchanged
