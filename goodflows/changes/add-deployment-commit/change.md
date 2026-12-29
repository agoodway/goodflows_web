---
format: goodflows-change/2
id: add-deployment-commit
size: small
door: one_way
capabilities: [deployments]
depends_on: []
links:
  threads: ["https://ampcode.com/threads/T-05d9d6c0-ce8f-4400-9ddc-4771d8875c59"]
goals:
  - {id: G1, text: "Goodbase can show which commit a deployment shipped, and which commit is live in each environment, without a second request"}
non_goals:
  - {id: N1, text: "Adding the commit to deployment_status_changed events or their webhooks"}
  - {id: N2, text: "Filtering the deployments list by commit"}
  - {id: N3, text: "Changing the dashboard, whose release page already shows the commit"}
anti_goals: []
decisions:
  - id: D1
    question: Which deployment responses carry the commit, and in what form?
    answer: Start, repeated start, finish and list each return `commit`, always present, holding the release's full 40 or 64 character SHA
    by: user
    why: "Accepted recommendation: the name and format match the commit field on releases"
    rejected: [a shortened SHA]
  - id: D2
    question: Does the environments route also return the commit?
    answer: Yes, `commit` is in each environment's `current`
    by: user
    why: "Accepted recommendation: this route answers what is live in an environment, where a commit is most useful"
    rejected: [deployment responses only]
left_to_builder:
  - How the server reads the commit, as long as it comes from the deployed release and listing deployments or environments runs no extra query per row
  - Wording of the field descriptions in the OpenAPI document, as long as both schemas list `commit` as required and not nullable
  - How each requirement is tested, as long as breaking the behavior of any Must scenario fails an automated test
---

## Why

Goodbase will read the commit to show what shipped. Today a deployment names only the version of its release, so a caller has to fetch the release to learn which code that was.

## Context

A deployment always belongs to a published release, and a release always has a commit. No code edits a release's commit after the release is created, and a release that a deployment names cannot be deleted.

The start, finish and list responses already read the version from the release. The environments route already joins the release for its version.

A server without this change does not return the field. Goodbase must be able to read a response without `commit` until this change is live, and after a rollback.

## Approaches

- Read the commit from the release when building the response. This needs no migration, and the value cannot differ from the release's. Picked.
- Copy the commit onto each deployment when it starts. This needs a new column and a backfill, for a value that never changes.
