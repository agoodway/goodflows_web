---
paths:
  - "app/lib/good_flows/stored_changes.ex"
  - "app/lib/good_flows/stored_changes/**"
  - "app/lib/good_flows_web/controllers/api/v1/stored_change_*.ex"
  - "app/lib/good_flows_web/schemas/stored_change_*.ex"
  - "app/priv/repo/migrations/*_create_stored_changes.exs"
  - "app/priv/repo/migrations/*_create_stored_change_artifacts.exs"
  - "app/priv/repo/migrations/*_add_states_to_stored_changes.exs"
  - "app/lib/good_flows/caches/object_store.ex"
  - "app/lib/good_flows/caches/object_store/s3.ex"
  - "app/lib/good_flows/caches/sweep_job.ex"
  - "app/lib/good_flows_web/api_spec.ex"
  - "app/test/good_flows/stored_changes*.exs"
  - "app/test/good_flows_web/controllers/api/v1/stored_change_controller_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/stored_change_state_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/stored_change_artifact_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/stored_change_follow_test.exs"
  - "app/priv/repo/migrations/*_add_change_request_cause_to_stored_change_transitions.exs"
  - "goodflows/changes/drive-change-state-from-change-requests/**"
  - "goodflows/changes/archive/*-drive-change-state-from-change-requests/**"
  - "app/test/good_flows_web/stored_change_artifact_hygiene_test.exs"
  - "app/test/good_flows/migrations/add_states_to_stored_changes_migration_test.exs"
  - "app/test/support/fixtures/stored_change_fixtures.ex"
  - "app/test/support/object_store_fake.ex"
  - "app/lib/good_flows_web/router.ex"
  - "app/lib/good_flows_web/controllers/fallback_controller.ex"
  - "app/test/good_flows_web/controllers/api/v1/openapi_test.exs"
  - "app/lib/good_flows_web/plugs/body_parsers.ex"
  - "app/lib/good_flows_web/plugs/json_body.ex"
  - "app/lib/good_flows/project_events.ex"
  - "app/test/good_flows/migrations/create_projects_migration_test.exs"
  - ".agents/skills/verify-goodflows/features/stored-changes-api.md"
  - ".agents/skills/verify-goodflows/scripts/object-store"
  - "goodflows/specs/stored-changes/**"
  - "goodflows/changes/add-stored-changes/**"
  - "goodflows/changes/archive/*-add-stored-changes/**"
  - "goodflows/specs/change-artifacts/**"
  - "goodflows/changes/add-change-artifacts/**"
  - "goodflows/changes/archive/*-add-change-artifacts/**"
  - "goodflows/changes/add-change-states/**"
  - "goodflows/changes/archive/*-add-change-states/**"
---

# Stored changes API

An API client creates a goodflows change under a project with an id and a title, pushes its files (`change.md`, `qa-scenarios.md`, `verification.md` and `specs/<capability>/spec.md`) as versions written against the version it last read, and moves it among the states a person owns: `backlog`, `ready_for_human`, `ready_for_agent` (the approval of one version) and `abandoned`. The server owns each change's `state`, `title` and `approved_version`, keeps every move, and refuses ordinary pushes once a change is `in_progress` or later or abandoned. Private keys create, push, move, read and delete; public keys list changes and versions but cannot read a change, a version or its moves. A change that a change request links cannot be deleted.

## Sub-features

- `changes-create` creates a change in `backlog` with no version (`201`, `version` null, `files` `[]`, `approved_version` null, and the change requests already linking the id), from a body of `id`, `title` (trimmed, 1 to 200 characters, no control characters) and an optional `description` (trimmed plain text of at most 4,000 characters, null when blank); a second create of the id is `409` `change_exists` with its `state` and `title`; a bad id, title, description or extra key is `422`.
- `changes-push` stores the first push of a created change as version 1 with `base_version` 0 (`201`, `replaced_version` null), a changed push named against the latest version as the next version (`201`, `replaced_version` the previous number), and an identical push as nothing new (`200`, `duplicate` true). Every answer carries the change's `state` and `approved_version`.
- `changes-push-refused` answers `404` for an id never created, `422` for a `change.md` whose id differs from the URL's, a `goodflows-change/1` format, a `status` key, a missing `base_version`, a bad path or `source`, or an extra key, and `409` `version_conflict` with `latest_version` and the latest `files` and `artifacts` for a stale `base_version`, storing nothing.
- `changes-move` moves a change with `POST …/changes/<id>/state` `{to, version?, note?}`: `backlog` and `ready_for_human` (only with a version) to each other, any of `backlog`, `ready_for_human`, `ready_for_agent` to `abandoned`, `abandoned` to `backlog`, `ready_for_agent` back to `backlog` or `ready_for_human`, which clears `approved_version`, and `ready_for_agent` to `in_progress` (the start move, which keeps `approved_version`). `in_progress` and `in_review` move to `abandoned` too, clearing `approved_version`, but while a change request linking the change is `draft` or `open` that is `409` `change_request_active` listing those change requests by number and state. Every move out of `done` is `409` `transition_not_allowed`; any other move to `in_review` or `done`, or from `in_review` to `in_progress`, is `409` `state_derived`; any other move is `409` `transition_not_allowed` naming `from` and `to`. A move to the state the change is in, a repeated start included, answers `200` and records nothing. A body other than `to`, a positive-integer `version` and a 1 to 4,000 character `note` is `422`.
- `changes-approve` moves a change to `ready_for_agent` naming its latest `version`, which sets `approved_version` and marks that version `approved` true: no `version` is `422`, another number is `409` `version_conflict`, a version with no `qa-scenarios.md` is `422` on `files.qa-scenarios.md`, and a member the project's `scenarios.approver` refuses gets `403` `approver_forbidden` (`other_member`: the pusher of that version may not approve it).
- `changes-push-unapproves` stores a push to a change in `ready_for_agent` and moves it to `ready_for_human` with `approved_version` null, recording a move with cause `push`.
- `changes-follow` moves a change in `ready_for_agent`, `in_progress` or `in_review` as its change requests (`change_id` equal to its id) move: `done` when one merged, `in_progress` while a `draft` or `open` one needs an agent (draft, no or `pending` verdict, an agent rule not approved, or a `request_change` or `reject` answer), `in_review` while one is `open` and none needs an agent, and back to `ready_for_agent` with `approved_version` kept once all are `closed`. Creating a change request for an unstored change is `404` `change_not_found`, for a `done` one `409` `change_done`, and for one in `backlog`, `ready_for_human` or `abandoned` `409` `change_not_approved`.
- `changes-locked` refuses an ordinary push to a change in `in_progress`, `in_review`, `done` or `abandoned` with `409` `change_locked` naming the state. An archive push (`"archive": true`) is taken in `in_progress` and `in_review`, again after an earlier archive push, and once in `done` while the change has no archived version, storing an archived version and moving no state; in any other state it is `409` `archive_not_allowed`. A change in `done` with an archived version answers `409` `change_archived`.
- `changes-transitions` lists a change's moves newest first at `GET …/changes/<id>/transitions`, each with `from`, `to`, `cause` (`person`, `push` or `change_request`), `version`, `note`, `change_request_number`, `verdict_state`, `member`, `key_id` and `moved_at`; creation is the oldest, from null to `backlog`. A `change_request` move names the change request whose action made it and that change request's verdict state, with `version`, `note`, `member` and `key_id` null; the other causes have `change_request_number` and `verdict_state` null.
- `changes-list` lists the project's changes, most recently updated first (a push, a move or a field edit updates a change; see [Change work fields](./change-work-fields.md) for the other sorts), each row with `state`, `title`, `approved_version`, its version fields (null with no version) and its linked change requests, with `limit`, `cursor`, `next_cursor` and `state` (comma-separated); an unknown state or a `status` parameter is `422`.
- `changes-show` reads a change's `state`, `title`, `description`, `approved_version`, latest version with its files and linked change requests (version fields null, `links` null and no files for a change with no version), and one version with its files, `archived`, `approved` and the change's `state`.
- `changes-versions` lists a change's versions newest first, each with `archived`, `approved`, and `latest` true only for the newest.
- `changes-public-key` lets a public key list changes and versions, the versions list showing only `version`, `archived`, `approved`, `pushed_at`, `source`, `latest` and `pushed_by` null, and answers `403` naming the private key for a change, version or moves read, known id or not, and for a create, push or move.
- `changes-delete` deletes a change, every version and every move (`204`), refuses it with `409` listing the linking change requests, and answers `404` naming the id once it is gone; the id can then be created again with only its creation move.
- `artifacts-push` takes a push that declares `artifacts` (path under `artifacts/`, `size`, `content_type`, `sha256`): new digests answer `202` with a `push_id`, `expires_at` and one presigned upload per new digest; digests the project already stores answer `201` at once, with no upload; a known digest with another `size` is `422` `artifact_size_mismatch`; bad declarations and citations of undeclared or mismatched artifacts are `422` naming the artifact; an identical push compares artifact digests too (`200` `duplicate`).
- `artifacts-commit` commits a pending push once every object is uploaded (`201` with the version, its `artifacts` listed), answers a repeated commit with the same version, refuses a commit before every upload with `409` `uploads_missing` naming the missing paths, and answers `404` for another key's push or an expired one; a resend of the same push returns the same `push_id` with uploads for the missing objects only. A commit checks the push again: a `version_conflict`, `change_locked`, `archive_not_allowed` or `change_archived` `409` ends the pending push, so a later commit is `404`.
- `artifacts-download` redirects an `sk_` key's `GET …/versions/<n>/artifacts/<path>` (`302`) to a download with the declared bytes and the stored content type, answers `404` for a path the version does not list, and `403` for a `pk_` key.
- `artifacts-cleanup` keeps an object while any version or unexpired pending push uses it, and deletes it from the store on the sweep after its last user is gone.
- `artifacts-cap` refuses with `507` a push whose new artifacts would take the project's artifact bytes, counting unexpired pending pushes, over `STORED_CHANGE_ARTIFACT_QUOTA_BYTES`, storing and reserving nothing; a push of already-counted digests is not refused.
- `artifacts-no-store` answers `503` naming the next step for a push with artifacts when the server has no object store, and for a commit or download (`retry-after: 1` on the commit, the push left committable); a push without artifacts still answers `201`.

## How to get to it (user POV)

- `POST $GF_URL/api/v1/projects/<slug>/changes` with `{"id", "title"}` creates a change.
- `POST …/changes/<id>/versions` with `{"files": {<path>: <text>}, "source": {"commit", "branch", "dirty"}, "base_version": <n>}`, plus `"archive": true` for a build's final push and an `artifacts` list when the version cites artifacts, pushes a version.
- `POST …/changes/<id>/state` with `{"to", "version", "note"}` moves a change, and `GET …/changes/<id>/transitions` lists its moves.
- `GET …/changes` (with `?state=`), `GET …/changes/<id>`, `GET …/changes/<id>/versions`, `GET …/changes/<id>/versions/<n>` and `DELETE …/changes/<id>`.
- With artifacts: a `PUT` of each object to the presigned upload URL the `202` gives, then `POST …/changes/pushes/<push_id>/commit`. A stored artifact downloads from `GET …/changes/<id>/versions/<n>/artifacts/<path>`.
- Swagger UI at `$GF_URL/api/v1/docs`, under `Stored changes`.

## Driving it with control-goodflows

Preconditions:

- Baseline state. A private key (`verify-private`) and a public key (`verify-public`) of Acme Corp created by `user@example.com` on the API keys page, as in [API keys](./api-keys.md). Keep each token in a file outside the run folder and export the one a step needs as `GF_API_KEY`. The run's `verify-cli` key (the teammate's) is a second private key of another member, for the approver steps.
- A project `verify-changes` created with the private key: `$C api changes-project POST /api/v1/projects '{"slug":"verify-changes"}'` returns 201.
- Push bodies built with `jq -n` into files: `change.md` with front matter `format: goodflows-change/2`, `id: add-login`, `size: small`, `door: two_way` (no `status`), a `qa-scenarios.md` that opens with `qa-scenarios/2` front matter (`format`, `source: intent`, `change` set to the change id, `specs`, `review` and at least one scenario; a file without it is 422 on `files.qa-scenarios.md`), `source` `{"commit": "<40 hex>", "branch": "feat/login", "dirty": false}` and `base_version`. A minimal `qa-scenarios.md`:

  ```markdown
  ---
  format: qa-scenarios/2
  source: intent
  change: "add-login"
  specs: uncommitted
  review: null
  scenarios:
    - id: 1
      name: "Log in"
      priority: must
  ---

  ### 1. Log in (Must)
  ```

- **Create.** Run `$C api changes-create POST /api/v1/projects/verify-changes/changes '{"id":"add-login","title":"Sign in with a magic link"}'`: 201 with `state` `backlog`, `version` null, `files` `[]` and `approved_version` null. Create it again: 409 `change_exists` with `state` `backlog` and the first title. `{"id":"Bad_Id","title":"t"}`, a blank title and an extra key each answer 422.
- **Push.** Push `add-login` to `…/changes/add-login/versions` with `base_version` 0: 201 with `version` 1, `replaced_version` null, `duplicate` false and `state` `backlog`. Push it again: 200 with `duplicate` true. Change one line of `change.md` and push with `base_version` 1: 201 with `version` 2 and `replaced_version` 1.
- **Refused push.** Push to `…/changes/never-made/versions`: 404 `No stored change never-made in this project; …`. A `change.md` with `id: other`, with `format: goodflows-change/1`, or with a `status:` line, a body without `base_version`, a `notes.txt` file, and `source.branch` holding a tab each answer 422 naming the field. Push a new edit with `base_version` 1: 409 `version_conflict` with `latest_version` 2 and version 2's `files`. `$C db "select count(*) from stored_change_versions" stored-changes/db-versions.txt` still shows 2.
- **Moves.** Move `add-login` with `{"to":"ready_for_human","note":"ready for review"}`: 200 with `state` `ready_for_human`. Move it the same way again: 200, and the transitions list does not grow. `{"to":"in_progress"}`, `{"to":"done"}` and `{"to":"bogus"}` answer 409 `transition_not_allowed` (with `from` and `to`), 409, and 422. Create `empty-one` and move it to `ready_for_human`: 409 `transition_not_allowed` from `backlog`. Move `empty-one` to `abandoned`, push to it: 409 `change_locked` naming `abandoned`; move it to `backlog`: 200.
- **Approve.** Move `add-login` with `{"to":"ready_for_agent"}`: 422 on `version`. With `"version":1`: 409 `version_conflict` with `latest_version` 2. With `"version":2`: 200 with `approved_version` 2, and `GET …/changes/add-login/versions` shows `approved` true only on 2. Push a third version with `base_version` 2: 201 with `state` `ready_for_human` and `approved_version` null.
- **Approver policy.** Set `scenarios.approver` to `other_member` (`goodflows policy set`, as in [Review policy](./review-policy.md)), push a version of a new change with the private key and move it to `ready_for_agent` with the same key: 403 `approver_forbidden`, the state unchanged. The same move with the `verify-cli` key: 200.
- **Archive refused.** Push `add-login` with `"archive": true` and a `verification.md`: 409 `archive_not_allowed` naming its state.
- **Transitions.** `$C api changes-moves GET /api/v1/projects/verify-changes/changes/add-login/transitions` lists the moves newest first: the push move (cause `push`, `version` 3), the approving move, the move to `ready_for_human` with its note, and the creation from null to `backlog`, each with `member`, `key_id` and `moved_at`.
- **List.** Open a change request with `change_id` `add-login` (`$C api changes-cr POST /api/v1/projects/verify-changes/change-requests '{"title":"Login","source_branch":"feat/login","change_id":"add-login"}'`): 409 `change_not_approved` naming `ready_for_human`, and no change request exists. Move `add-login` to `ready_for_agent` with `"version":3` using the `verify-cli` key, which the approver policy allows, and open it again: 201, and `add-login` is `in_progress`. Then run `$C api changes-list GET '/api/v1/projects/verify-changes/changes?state=in_progress,backlog'`. It returns 200 with rows carrying `state`, `title` and `approved_version`, `add-login`'s with `change_requests` `[{"number": <n>, "state": "draft"}]`, `empty-one`'s with `version` null. `?state=bogus` and `?status=active` answer 422.
- **Show.** `GET …/changes/add-login` returns the latest version with every file's `path` and `text`, the change's `state`, `title`, `approved_version` and the same `change_requests`, and no `status`. `…/versions/1` returns version 1's files with `archived`, `approved` and `state`. `…/versions/9` returns 404 with `add-login has no version 9; …`. `GET …/changes/empty-one` returns `version` null, `links` null and `files` `[]`.
- **Public key.** With the public key, the list returns the same rows, and the versions list returns rows holding only `version`, `archived`, `approved`, `pushed_at`, `source`, `latest` and `pushed_by` null. `GET …/changes/add-login`, `…/changes/unknown` and `…/changes/add-login/transitions` return 403 naming the private key. A create, push, move or delete returns 403.
- **Delete.** With the private key, `$C api changes-delete-refused DELETE /api/v1/projects/verify-changes/changes/add-login` returns 409 whose `change_requests` lists the change request. Delete `empty-one`: 204 with no body, and `…/empty-one/transitions` is 404. Delete it again: 404 `No stored change empty-one in this project; …`. Create it again: 201, and its transitions hold only the creation. The event feed at `GET /api/v1/projects/verify-changes/events` holds `change_created`, `change_pushed`, `change_state_changed` and one `change_deleted` naming `empty-one`.
- **Proof.** Keep the `api/changes-*` files, the `db` output, and the event feed read.

### Artifacts: the run's object store

Launch starts a local S3-compatible object store for the run (`scripts/object-store`, bucket `verify`) and points the server at it, so the artifact sub-features need no setup. Its port is `GF_STORE_PORT` in `$GF_RUN_DIR/instance.env`; it checks no signatures, so a `curl -I http://127.0.0.1:$GF_STORE_PORT/verify/<key>` needs no credentials. For a pending push that expires within a run and a 10 MiB cap, export `CACHE_RESERVATION_TTL_SECONDS=150`, `CACHE_UPLOAD_URL_TTL_SECONDS=60` and `STORED_CHANGE_ARTIFACT_QUOTA_BYTES=10485760` before `eval "$($C launch)"` in the same shell.

For `artifacts-no-store`, launch a second instance with `VERIFY_OBJECT_STORE=none` (and `VERIFY_PORT=4401`) from a shell with every `CACHE_S3_*` unset, make its keys in its own UI, and clean it up on its own.

- **Artifact push and commit.** Write two files, compute each `sha256sum` and size, create `art-one`, and push it with `base_version` 0 and `"artifacts": [{"path": "artifacts/login.png", "size": …, "content_type": "image/png", "sha256": "…"}, …]`: 202 with `push_id`, `expires_at` and two `uploads`; `GET …/changes/art-one` still has `version` null. `PUT` each file with `curl --upload-file` to its upload `url`, sending exactly the `headers` the upload lists (`content-length`, `content-type`, `x-amz-checksum-sha256` are signed): 200 each. `$C api artifacts-commit POST /api/v1/projects/verify-changes/changes/pushes/<push_id>/commit` (no body) returns 201 with version 1; commit again: 201 with the same version. Before the uploads, a commit answers 409 `uploads_missing`; with a second `sk_` key, 404; after `expires_at`, 404.
- **Commit rechecked.** Push a new artifact to `art-one` with `base_version` 1 and leave it pending (202), push a change without artifacts with `base_version` 1 (201, version 2), upload the object and commit: 409 `version_conflict` with `latest_version` 2; commit again: 404. The versions list shows only 2 and 1.
- **Known digests.** Create `art-two` and push it declaring `login.png`'s digest: 201 with no `push_id`. The same digest with another `size`: 422 `artifact_size_mismatch`. The same digest as `artifacts/shot.bin` with `application/octet-stream`: the version lists it as `image/png`.
- **Download.** With the private key, `curl -s -D - -o /dev/null -H "authorization: Bearer $GF_API_KEY" $GF_URL/api/v1/projects/verify-changes/changes/art-one/versions/1/artifacts/login.png` shows 302; following the `location` returns bytes whose `sha256sum` is the declared one. A path the version does not list is 404; the public key gets 403 for both.
- **Cleanup.** Delete `art-two`: `login.png` still downloads for `art-one`. Delete `art-one` too, wait for the sweep (`Caches.SweepJob` runs every 5 minutes; the object goes once its last upload URL has expired), then `curl -I http://127.0.0.1:$GF_STORE_PORT/verify/<key>` answers 404. The key is the path of the download `location` after `/verify/`.
- **Cap.** In a project of its own, push an 8 MiB artifact and leave it pending (202), then push a new 3 MiB artifact: 507, and `$C db "select count(*) from stored_change_objects"` shows only the 8 MiB digest. A push declaring only the 8 MiB digest is not refused.
- **No store.** On the store-less instance, a push with an artifact answers 503 naming the next step, and `stored_change_versions` and `stored_change_pushes` stay empty; a push without artifacts answers 201.
- **Proof.** Keep the `api/` files, the `PUT` and download transcripts (status and headers, never the presigned query string in `run.md`), the `db` output and the store `HEAD` answers.

## Gotchas

- A push goes to `…/changes/<id>/versions` of a change created first; `POST …/changes` with `files` is the create route and answers 422. The id in `change.md` must equal the URL's.
- Every push names `base_version`: 0 for a change with no version, otherwise the latest version number. Read it from the last push answer or `GET …/changes/<id>` before each push; a stale one is 409 and stores nothing.
- A duplicate is decided by the set of paths, every file's bytes, the artifacts and the archive flag, and is answered before any lock or base check. Adding or removing a trailing newline is a new version.
- Only the start move (`{"to":"in_progress"}` from `ready_for_agent`) moves a change into `in_progress` by hand; `in_review` and `done` come only from its change requests' verdicts, closes and merge reports. To reach them, open a change request with the change's `change_id`, report Git facts and claims for a head, `ready` it, and report a merge; `$C db` is read-only and cannot set a state.
- A push to a change in `ready_for_agent` un-approves it. Approve after the last push a step needs.
- Under `other_member` the key that pushed the latest version cannot approve it; use the other member's key (the run's `verify-cli` key is the teammate's).
- A change request links a change by `change_id` alone, and a closed or merged one still blocks the delete. A run that needs to delete a linked change must use another id; change requests cannot be deleted.
- The artifact cap is server-wide (`STORED_CHANGE_ARTIFACT_QUOTA_BYTES`), applied to each project, so drive `artifacts-cap` in a project no other step fills.
- A commit right before `expires_at` still answers 409 for a push with missing uploads; read `expires_at` from the 202 and commit after it to see the 404.
- The run's object store answers 501 to multipart uploads; stored change artifacts never need them.
- Presigned upload and download URLs are bearer credentials. Keep them out of `run.md` and the reply; `server.log` must have no `X-Amz-Signature` match.
- `$C api` takes the body as one argument. Build bodies with `jq -n` into a file and pass `"$(cat file)"`, since `change.md` text holds newlines and quotes.
