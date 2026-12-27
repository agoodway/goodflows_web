---
format: goodflows-change/2
id: add-deployment-external-id
size: small
door: one_way
capabilities: [deployments]
depends_on: []
links:
  threads: ["https://ampcode.com/threads/T-05d9d6c0-ce8f-4400-9ddc-4771d8875c59"]
goals:
  - {id: G1, text: "A deploy coordinator that retries a start after a timeout gets the deployment it already started, not a duplicate that stays in_progress forever"}
  - {id: G2, text: "A caller, or a member in the dashboard, finds a deployment by the caller's own id for it"}
non_goals:
  - {id: N1, text: "A rollback marker, a commit field on deployments, and a superseded status; each is a later change"}
  - {id: N2, text: "Finishing or merging the duplicate deployments that are already stored"}
  - {id: N3, text: "Finishing a deployment by its external_id"}
anti_goals:
  - {id: A1, text: "An external_id on a public /p page, in its Markdown or JSON, or in the Atom feed"}
  - {id: A2, text: "A start that answers with success while the stored deployment names another version, environment or url"}
decisions:
  - id: D1
    question: What does a start do when its external_id is stored with a different version, environment or url?
    answer: "It responds 409, stores nothing and changes nothing. An omitted url equals null; otherwise the three values are compared exactly. The error names the fields that differ and the stored deployment's id."
    by: user
    why: "Accepted recommendation: returning the stored deployment would tell the caller one version is deploying while the record names another. Creating a release already answers 409 to a different body."
    rejected: [return the stored deployment and ignore the difference, update the stored deployment]
  - id: D2
    question: What does a repeated start with the same body do?
    answer: "It responds 200 with the stored deployment in its current status, also when that deployment has finished. The first start stays 201."
    by: user
    why: "Accepted recommendation: this matches creating an existing release version. A new attempt needs a new external_id, so a finished deployment never restarts."
    rejected: [restart a finished deployment, 409 once the deployment has finished]
  - id: D3
    question: Does a repeated start record an event?
    answer: "No, and the deployment_status_changed payload does not gain external_id."
    by: user
    why: "Accepted recommendation: nothing changed, and a second event would send a second webhook for one start."
    rejected: [an event per request]
  - id: D4
    question: What is a valid external_id?
    answer: "1 to 128 bytes matching [A-Za-z0-9][A-Za-z0-9._:-]*, case-sensitive. It is optional, and null means absent. Anything else is 422 on external_id."
    by: user
    why: "Accepted recommendation: a SHA-256, a colon and a 64-bit generation take at most 84 bytes. A plus sign is left out because a query string decodes it to a space, which would break the filter."
    rejected: [free-form text, the release version rule with its plus sign]
  - id: D5
    question: Where is an external_id unique?
    answer: "In its project, across environments. Two projects may use the same one."
    by: user
    why: "Accepted recommendation: the request asked for uniqueness per project."
    rejected: [unique per project and environment]
  - id: D6
    question: What does the list do with a malformed external_id filter?
    answer: "It responds 422 on that parameter. A well-formed value that no deployment has returns an empty list."
    by: user
    why: "Accepted recommendation: this is the rule of the commit filter on releases. A typo should not look like a missing deployment."
    rejected: [an empty list]
  - id: D7
    question: What happens when starts with one external_id arrive at the same time?
    answer: "A unique index in the database decides. One start stores the deployment. Every other start waits for it, then answers as a repeat, 200 or 409. When the first start rolls back, one that waited stores its own."
    by: user
    why: "Accepted recommendation: a retry can arrive while the timed-out request is still running, so a lookup before the insert is not enough."
    rejected: [a lookup before the insert, an advisory lock]
  - id: D8
    question: Does the dashboard show the external_id?
    answer: "Yes, with the deployment on its release's page, only when the deployment has one."
    by: user
    why: "Accepted recommendation: an operator can match a GoodFlows deployment to the coordinator's own."
    rejected: [API only]
  - id: D9
    question: Which error wins when a start repeats an external_id but also names a version that is not published?
    answer: "The 422 on version. Any other 422 for an invalid body wins over the 409 too."
    by: agent
    why: "An exact repeat always passes that check, because a release named by a deployment cannot be deleted, so only a changed body can meet both errors."
    rejected: [409 first]
  - id: D10
    question: What do deployment responses carry for a deployment without an external_id?
    answer: "external_id null, on every deployment response."
    by: agent
    why: "url and finished_at are null in the same way, so a client reads one shape."
    rejected: [leave the key out]
  - id: D11
    question: May another key repeat a start?
    answer: "Yes. Any sk_ key of the account gets the same answer, and the stored deployment keeps the key that started it."
    by: agent
    why: "A coordinator can rotate its key between a timeout and the retry, and every sk_ key of the account can already read and finish the deployment."
    rejected: [409 for another key]
  - id: D12
    question: How does a program read the 409 for a different body?
    answer: "Under errors, next to the readable detail: error is external_id_conflict, deployment_id is the stored deployment's id, and fields lists the names that differ, from version, environment and url."
    by: agent
    why: "The caller is a program. It needs the id to finish the stored deployment, and the code to tell this from a failure it should retry. Other 409 responses already carry an error code and fields this way."
    rejected: [the id and the fields only in the detail sentence]
  - id: D13
    question: Do pk_ keys see external_id?
    answer: "Yes. They read it in the list and may filter by it."
    by: agent
    why: "A pk_ key already reads the deployment's id, url and version, and hiding one field would need a second response shape."
    rejected: [null for pk_ keys]
  - id: D14
    question: What does a start with an external_id answer when the database times out or fails for a moment, such as when it waits too long for another start?
    answer: "503 with Retry-After. No database call of a start waits longer than 15 seconds. The outcome is unknown, and sending the same body again is safe. A start without an external_id keeps answering 500, because a retry of it could store a duplicate."
    by: agent
    why: "Found by the builder check: today this is a 500, which a coordinator may treat as final and so leave the deployment in_progress forever. Workflow run uploads already answer 503 with Retry-After here, with the same 15 seconds."
    rejected: [500 for every start, 503 for every start]
left_to_builder:
  - "Wording of every error a person reads, as long as each names the field or state at fault and what to do next"
  - "How each requirement is tested, as long as breaking the behavior of any Must scenario fails an automated test, and the automated test for simultaneous starts fails every time against a lookup before the insert with nothing else to stop a duplicate"
  - "How the external_id is stored and migrated, as long as the code from before this change can still start, finish and list deployments against the migrated database"
  - "Where the release page puts the external_id, as long as a 128-byte value wraps inside the table on a phone-width screen and a deployment without one shows no empty line"
---

## Why

Goodbase's deploy coordinator starts a GoodFlows deployment and finishes it later. When a start times out, the coordinator cannot tell whether GoodFlows stored it. Its retry creates a second deployment, and nobody ever finishes the first, so it stays `in_progress` forever.

## Context

`POST /api/v1/projects/:project/deployments` stores a new row on every call. It reads the published release under `FOR KEY SHARE`, inserts the deployment and records one `deployment_status_changed` event, in one transaction. `GoodFlows.WorkflowRuns` already handles retried uploads by inserting with a conflict target and comparing with the stored row on a conflict.

Goodbase would send its deployment id, a 64-character lowercase SHA-256, with its generation, such as `<sha256>:3`. If one Goodbase deployment and generation can target several environments of a GoodFlows project, Goodbase must put the environment in the `external_id` too (D5). Nobody has checked this in Goodbase yet.

The start body is strict, so a server without this change answers `422` to `external_id`. GoodFlows must deploy before Goodbase sends it, and Goodbase must stop sending it before GoodFlows is rolled back.

The public-pages spec already bans deployments from every `/p` route, and public code reads no deployment data.

## Approaches

The caller names each start with its own id, and the project holds that id once. The id stays on the deployment, so the caller can also find the deployment by it. This change picks this one.

An `Idempotency-Key` header would make a retry safe, but it needs stored responses with an expiry, and a retry after the expiry would create a duplicate again. It also gives the caller nothing to search by.

GoodFlows could instead return the open deployment for the same version and environment. That needs no new field, but it would merge two deliberate deployments of one version.
