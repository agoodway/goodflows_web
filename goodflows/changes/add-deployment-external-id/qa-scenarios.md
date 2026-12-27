---
format: qa-scenarios/2
source: intent
change: "add-deployment-external-id"
specs: uncommitted
review: null
scenarios:
  - id: 1
    name: "A repeated start returns the stored deployment"
    priority: must
    covers:
      - capability: "deployments"
        requirement: "Repeating a start with an external id"
        implied: true
      - capability: "deployments"
        requirement: "Start a deployment of a published release"
        implied: true
  - id: 2
    name: "A repeat with a different body is refused"
    priority: must
    covers:
      - capability: "deployments"
        requirement: "Repeating a start with an external id"
        implied: true
  - id: 3
    name: "Simultaneous starts store one deployment"
    priority: must
    covers:
      - capability: "deployments"
        requirement: "Repeating a start with an external id"
        implied: true
  - id: 4
    name: "External id limits and starts without one"
    priority: must
    covers:
      - capability: "deployments"
        requirement: "Start a deployment of a published release"
        implied: true
  - id: 5
    name: "Find a deployment by its external id"
    priority: must
    covers:
      - capability: "deployments"
        requirement: "List deployments"
        implied: true
  - id: 6
    name: "The release page shows the external id"
    priority: must
    covers:
      - capability: "deployments"
        requirement: "Environments and deployment history in the dashboard"
        implied: true
---

# QA: add-deployment-external-id

Run against an instance the verify-goodflows skill launches, with the run's `verify-cli` key (an `sk_` key of Acme Corp). Create a public project `ext` and a project `ext-two`. Publish releases `1.0.0` and `2.0.0` with no files in `ext`, and `1.0.0` in `ext-two`. `$P` stands for `/api/v1/projects/ext`, and `$H` for 64 lowercase hex characters.

## Scenarios

### 1. A repeated start returns the stored deployment (Must)

1. POST `$P/deployments` with `version` `1.0.0`, `environment` `production`, `url` `https://app.example.com` and `external_id` `$H:1`.
   - Expect: 201 with an `id`, `status` `in_progress` and `external_id` `$H:1`.
2. Send the same body again.
   - Expect: 200 with the same `id` and `started_at`.
3. Create a second `sk_` key of Acme Corp on the API keys page and send the same body with it.
   - Expect: 200 with the same `id` and `started_at`.
4. GET `$P/deployments` and `$P/events`.
   - Expect: one deployment, and one `deployment_status_changed` event whose `data` has no `external_id`.
5. POST `$P/deployments/<id>/status` with `status` `succeeded`, then send the start body again.
   - Expect: 200 for both; the repeat has the same `id`, `status` `succeeded` and the `finished_at` the first call returned; the feed holds two `deployment_status_changed` events.
6. Send the start body with `external_id` `$H:2`.
   - Expect: 201 with a different `id`.
7. POST the body of step 1 to `/api/v1/projects/ext-two/deployments`.
   - Expect: 201 with a different `id`.

### 2. A repeat with a different body is refused (Must)

1. POST `$P/deployments` with `version` `1.0.0`, `environment` `production`, `url` `https://app.example.com` and `external_id` `conflict:1`.
   - Expect: 201.
2. Send that body four more times, each with one change: `version` `2.0.0`; `environment` `staging`; `url` `https://other.example.com`; no `url`.
   - Expect: 409 each time, with `errors.error` `external_id_conflict`, `errors.deployment_id` the `id` from step 1, and `errors.fields` holding only the changed field.
3. Send it with `version` `9.9.9`, which does not exist.
   - Expect: 422 on `version`.
4. GET `$P/deployments?external_id=conflict:1` and `$P/events`.
   - Expect: one deployment with the values of step 1, and one event for its `id`.
5. Start `1.0.0` to `production` with `external_id` `nourl:1` and no `url`. Repeat it with `url` null, then with `url` `https://app.example.com`.
   - Expect: 201, then 200 with the same `id`, then 409.

### 3. Simultaneous starts store one deployment (Must)

1. Send six identical starts at the same time with `curl` in parallel, with `external_id` `race:1`.
   - Expect: one 201 and five 200, all with the same `id`.
2. GET `$P/deployments?external_id=race:1` and `$P/events`.
   - Expect: one deployment, and one `deployment_status_changed` event for its `id`.
3. Send six starts at the same time with `external_id` `race:2`, each to a different `environment`.
   - Expect: one 201 and five 409; the list holds one deployment with `external_id` `race:2`, in the environment of the 201.
4. With `psql` against the run's database (named in `run.md`), open a transaction, run `LOCK TABLE deployments IN SHARE MODE`, and hold it for 40 seconds. Record it in the run as setup. While it holds, start `1.0.0` to `production` with `external_id` `slow:1`.
   - Expect: 503 with a `retry-after` header, before the lock is released.
5. Once the lock is released, send the same body twice more.
   - Expect: a 201 or a 200, then a 200 with the same `id`; the list holds one deployment with `external_id` `slow:1`, and the feed one event for it.

### 4. External id limits and starts without one (Must)

1. Start `1.0.0` to `qa` with an `external_id` of 128 letters, then of 129.
   - Expect: 201; 422 on `external_id`.
2. Start with `external_id` `""`, `:a`, `a+b`, `a b`, `"a\n"` and the number `7`.
   - Expect: 422 on `external_id` each time.
3. Start with `external_id` `case:a`, then `case:A`.
   - Expect: 201 for both, with different ids.
4. Send one body with no `external_id` twice, then once with `external_id` null.
   - Expect: 201 three times, with three different ids and `external_id` null.

### 5. Find a deployment by its external id (Must)

1. Start `1.0.0` to `production` with `external_id` `find:1`, start it with `find:2`, and start it with none.
   - Expect: 201 for each.
2. GET `$P/deployments?external_id=find:1`.
   - Expect: exactly one deployment, with `external_id` `find:1`.
3. GET `$P/deployments?external_id=find:1&environment=staging` and `$P/deployments?external_id=find:3`.
   - Expect: 200 with an empty list for both.
4. GET `$P/deployments?external_id=a%20b`, and `$P/deployments?external_id=`.
   - Expect: 422 on `external_id` for both.
5. POST a `failed` status for the deployment without an `external_id`.
   - Expect: 200 with `external_id` null.
6. Without a key, GET `/p/acme-corp/ext`, `/p/acme-corp/ext/releases/1.0.0` as HTML, JSON and Markdown, and `/p/acme-corp/ext/releases.atom`.
   - Expect: 200, and none of them contains `find:1`.

### 6. The release page shows the external id (Must)

1. Start `2.0.0` to `production` with an `external_id` of 128 letters, and to `staging` with none.
2. Sign in as `user@example.com` and open release `2.0.0` of project `ext`.
   - Expect: the `production` deployment shows its `external_id`; the `staging` deployment shows no `external_id` and no empty line in its place.
3. Set the browser to a phone width of 390 pixels.
   - Expect: the whole `external_id` is readable, and the page does not scroll sideways.
