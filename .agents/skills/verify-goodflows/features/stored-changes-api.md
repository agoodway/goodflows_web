---
paths:
  - "app/lib/good_flows/stored_changes.ex"
  - "app/lib/good_flows/stored_changes/**"
  - "app/lib/good_flows_web/controllers/api/v1/stored_change_*.ex"
  - "app/lib/good_flows_web/schemas/stored_change_*.ex"
  - "app/priv/repo/migrations/*_create_stored_changes.exs"
  - "app/priv/repo/migrations/*_create_stored_change_artifacts.exs"
  - "app/priv/repo/migrations/20261202125903_add_links_to_stored_change_versions.exs"
  - "app/lib/good_flows/caches/object_store.ex"
  - "app/lib/good_flows/caches/sweep_job.ex"
  - "app/lib/good_flows/caches/sweep_scheduler.ex"
  - "app/lib/good_flows/caches/sweep.ex"
  - "app/config/runtime.exs"
  - "app/lib/good_flows_web/api_spec.ex"
  - "app/test/good_flows/stored_changes*.exs"
  - "app/test/good_flows_web/controllers/api/v1/stored_change_controller_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/stored_change_artifact_test.exs"
  - "app/test/good_flows_web/stored_change_artifact_hygiene_test.exs"
  - "app/test/support/object_store_fake.ex"
  - "app/lib/good_flows_web/router.ex"
  - "app/lib/good_flows_web/controllers/fallback_controller.ex"
  - "app/test/good_flows_web/controllers/api/v1/openapi_test.exs"
  - "app/lib/good_flows_web/plugs/body_parsers.ex"
  - "app/lib/good_flows_web/plugs/json_body.ex"
  - "app/lib/good_flows/project_events.ex"
  - "app/test/good_flows/migrations/create_projects_migration_test.exs"
  - ".agents/skills/verify-goodflows/features/stored-changes-api.md"
  - "goodflows/specs/stored-changes/**"
  - "goodflows/changes/archive/*-add-stored-changes/**"
  - "goodflows/specs/change-artifacts/**"
  - "goodflows/changes/archive/*-add-change-artifacts/**"
  - "goodflows/changes/archive/2026-12-02-add-stored-change-links/**"
---

# Stored changes API

An API client stores the files of a goodflows change (`change.md`, `qa-scenarios.md`, `verification.md` and `specs/<capability>/spec.md`) under a project before any change request exists for it, through `/api/v1/projects/<slug>/changes`. Every push that changes a file is kept as a new version, so the change's history can be listed and read, and an identical push stores nothing. Private keys push, read and delete; public keys list changes and versions but cannot read a change or a version. A change that a change request links cannot be deleted.

## Sub-features

- `changes-push` stores a new change as version 1 (`201`, `replaced_version` null), a changed push as the next version (`201`, `replaced_version` the previous number), and an identical push as nothing new (`200`, `duplicate` true).
- `changes-push-refused` refuses a push with a bad path, a bad `change.md` or `source`, or an extra key with `422` naming the field, and a push over an archived change with `409`, storing nothing.
- `changes-list` lists the project's changes, newest push first, each row with its linked change requests as number and state, with `limit`, `cursor`, `next_cursor` and `status`.
- `changes-show` reads a change's latest version with its files, `links` and linked change requests, and one version with its files, `links` and the change's `latest_status`. `links` holds the `tickets` and `threads` of that version's `change.md` front matter, or null when they are missing or malformed (the push still succeeds); push answers and both lists omit it.
- `changes-versions` lists a change's versions newest first, with `latest` true only for the newest.
- `changes-public-key` lets a public key list changes and versions, the versions list showing only `version`, `status`, `pushed_at`, `source`, `latest` and `pushed_by` null, and answers `403` with a detail naming the private key for a change or version read, known id or not.
- `changes-delete` deletes a change and every version (`204`), refuses it with `409` listing the linking change requests, and answers `404` naming the id once it is gone.
- `artifacts-push` takes a push that declares `artifacts` (path under `artifacts/`, `size`, `content_type`, `sha256`): new digests answer `202` with a `push_id`, `expires_at` and one presigned upload per new digest; digests the project already stores answer `201` at once, with no upload; a known digest with another `size` is `422` `artifact_size_mismatch`; bad declarations and citations of undeclared or mismatched artifacts are `422` naming the artifact; an identical push compares artifact digests too (`200` `duplicate`).
- `artifacts-commit` commits a pending push once every object is uploaded (`201` with the version; the change and version reads list its `artifacts`), answers a repeated commit with the same body, refuses a commit before every upload with `409` `uploads_missing` naming the missing paths, and answers `404` for another key's push or an expired one; a resend of the same push returns the same `push_id` with uploads for the missing objects only.
- `artifacts-download` redirects an `sk_` key's `GET …/versions/<n>/artifacts/<path>` (`302`) to a download with the declared bytes and the stored content type, answers `404` for a path the version does not list, and `403` for a `pk_` key.
- `artifacts-cleanup` keeps an object while any version or unexpired pending push uses it, and deletes it from the store on the sweep after its last user is gone.
- `artifacts-cap` refuses with `507` a push whose new artifacts would take the project's artifact bytes, counting unexpired pending pushes, over `STORED_CHANGE_ARTIFACT_QUOTA_BYTES`, storing and reserving nothing; a push of already-counted digests is not refused.
- `artifacts-no-store` answers `503` naming the next step for a push with artifacts when the server has no object store, and for a commit or download (`retry-after: 1` on the commit, the push left committable); a push without artifacts still answers `201`.

## How to get to it (user POV)

- `POST $GF_URL/api/v1/projects/<slug>/changes` with `{"files": {<path>: <text>}, "source": {"commit", "branch", "dirty"}}`, or `goodflows change push` from a checkout once the CLI ships it.
- `GET …/changes`, `GET …/changes/<id>`, `GET …/changes/<id>/versions`, `GET …/changes/<id>/versions/<n>` and `DELETE …/changes/<id>`.
- With artifacts: the same `POST …/changes` with an `artifacts` list, a `PUT` of each object to the presigned upload URL the `202` gives, then `POST …/changes/pushes/<push_id>/commit`. A stored artifact downloads from `GET …/changes/<id>/versions/<n>/artifacts/<path>`.
- Swagger UI at `$GF_URL/api/v1/docs`, under `Stored changes`.

## Driving it with control-goodflows

Preconditions:

- Baseline state. A private key (`verify-private`) and a public key (`verify-public`) of Acme Corp created on the API keys page, as in [API keys](./api-keys.md). Keep each token in a file outside the run folder and export the one a step needs as `GF_API_KEY`.
- A project `verify-changes` created with the private key: `$C api changes-project POST /api/v1/projects '{"slug":"verify-changes"}'` returns 201.
- A push body in a file: `change.md` with front matter `format: goodflows-change/1`, `id: add-login`, `status: proposed`, `links: {tickets: [GOO-1]}`, and `source` `{"commit": "<40 hex>", "branch": "feat/login", "dirty": false}`.

- **Push.** With the private key, run `$C api changes-push1 POST /api/v1/projects/verify-changes/changes "$(cat push1.json)"`. It returns 201 with `version` 1, `replaced_version` null, `duplicate` false and no `links`. Push it again: 200 with `duplicate` true and `version` 1. Change one line of `change.md` and drop its `links`, and push: 201 with `version` 2 and `replaced_version` 1.
- **Refused push.** Push a body with a `notes.txt` file: 422 naming `files.notes.txt`. Push `change.md` without `format`: 422 naming `files.change.md.format`. Push with `source.branch` holding a tab: 422 naming `source.branch`. `$C db "select count(*) from stored_change_versions" stored-changes/db-versions.txt` still shows 2.
- **List.** Open a change request with `change_id` `add-login` (`$C api changes-cr POST /api/v1/projects/verify-changes/change-requests '{"title":"Login","source_branch":"feat/login","change_id":"add-login"}'`), then run `$C api changes-list GET /api/v1/projects/verify-changes/changes`. It returns 200 with one row: `change_id` `add-login`, `version` 2, `status` `proposed`, `change_requests` `[{"number": 1, "state": "draft"}]`, and `next_cursor` null.
- **Show.** `$C api changes-show GET /api/v1/projects/verify-changes/changes/add-login` returns version 2 with every file's `path` and `text`, `links` null and the same `change_requests`. `…/versions/1` returns version 1's files with `links` `{"tickets": ["GOO-1"]}` and `latest_status` `proposed`. A push of a new id whose `links` has a ticket `GOO,2` answers 201, and its read shows `links` null. `…/versions/9` returns 404 with `add-login has no version 9`.
- **Versions.** `$C api changes-versions GET /api/v1/projects/verify-changes/changes/add-login/versions` returns versions 2 and 1, with `latest` true only on 2 and `pushed_by.user_id` set.
- **Public key.** With the public key, the list returns the same row with its `change_requests`, and the versions list returns rows holding only `version`, `status`, `pushed_at`, `source`, `latest` and `pushed_by` null. `GET …/changes/add-login` and `GET …/changes/unknown` both return 403 with `Public (pk_) keys cannot read a stored change or one of its versions; use a private (sk_) key, …`. A push or a delete returns 403.
- **Delete.** With the private key, `$C api changes-delete-refused DELETE /api/v1/projects/verify-changes/changes/add-login` returns 409 whose `change_requests` lists number 1. Push a second change `add-logout`, delete it: 204 with no body. Delete it again: 404 with `No stored change add-logout in this project`. The event feed at `GET /api/v1/projects/verify-changes/events` holds one `change_deleted` event naming `add-logout`.
- **Proof.** Keep the `api/changes-*` files, the `db` output, and the event feed read.

### Artifacts: object store first

Launch gives the server no object store, so every artifact sub-feature except `artifacts-no-store` needs one supplied through the `CACHE_S3_*` environment before launch. Use versitygw 1.11.0 with its posix backend. MinIO's download is gone (its download URL answers 410), and moto's `HEAD` after a presigned `PUT` has no `x-amz-checksum-sha256`, so every commit answers `409` `uploads_missing`.

1. Download and unpack `https://github.com/versity/versitygw/releases/download/v1.11.0/versitygw_v1.11.0_Linux_x86_64.tar.gz` into a directory of its own, such as `/tmp/vgw-dl/`.
2. Pick a free port (`9198` below) and an empty data dir, make throwaway credentials (`VGW_KEY`, `VGW_SECRET`, local only, never in the run folder), and start it as an orb service so it survives a CLI restart: `amp orb service start vgw-verify --command "/tmp/vgw-dl/versitygw_v1.11.0_Linux_x86_64/versitygw --access $VGW_KEY --secret $VGW_SECRET --port 127.0.0.1:9198 posix /tmp/vgw-data"`.
3. Create the bucket: `curl -s -o /dev/null -w '%{http_code}\n' --aws-sigv4 aws:amz:us-east-1:s3 --user "$VGW_KEY:$VGW_SECRET" -X PUT http://127.0.0.1:9198/gfbucket` prints 200.
4. Export `CACHE_S3_BUCKET=gfbucket CACHE_S3_ENDPOINT=http://127.0.0.1:9198 CACHE_S3_REGION=us-east-1 CACHE_S3_ACCESS_KEY_ID=$VGW_KEY CACHE_S3_SECRET_ACCESS_KEY=$VGW_SECRET`, plus `CACHE_RESERVATION_TTL_SECONDS=150` and `CACHE_UPLOAD_URL_TTL_SECONDS=60` so a pending push expires within a run, and `STORED_CHANGE_ARTIFACT_QUOTA_BYTES=10485760` for a 10 MiB cap. Then `eval "$($C launch …)"` in the same shell. Write the non-secret settings to `STORE.txt` in the run folder.
5. At teardown, after `$C cleanup`: `amp orb service stop vgw-verify` and delete the data dir.

For `artifacts-no-store`, launch a second instance (`VERIFY_PORT=4401`) from a shell with every `CACHE_S3_*` unset, make its keys in its own UI, and clean it up on its own.

- **Artifact push and commit.** Write two files, compute each `sha256sum` and size, and push a new id `add-artifacts` (`add-login` already exists from the steps above) with `"artifacts": [{"path": "artifacts/login.png", "size": …, "content_type": "image/png", "sha256": "…"}, …]`: 202 with `push_id`, `expires_at` and two `uploads`; `GET …/changes/add-artifacts` is still 404. `PUT` each file with `curl --upload-file` to its upload `url`, sending exactly the `headers` the upload lists (`content-length`, `content-type`, `x-amz-checksum-sha256` are signed): 200 each. `$C api artifacts-commit POST /api/v1/projects/verify-changes/changes/pushes/<push_id>/commit` (no body) returns 201 with version 1 and no `artifacts` key (`GET …/changes/add-artifacts` lists them); commit again: the same 201 body. Before the uploads, a commit answers 409 `uploads_missing`; with a second `sk_` key, 404; after `expires_at`, 404.
- **Known digests.** Push `add-logout` declaring `login.png`'s digest: 201 with no `push_id`. The same digest with another `size`: 422 `artifact_size_mismatch`. The same digest as `artifacts/shot.bin` with `application/octet-stream`: the version lists it as `image/png`.
- **Download.** With the private key, `curl -s -D - -o /dev/null -H "authorization: Bearer $GF_API_KEY" $GF_URL/api/v1/projects/verify-changes/changes/add-artifacts/versions/1/artifacts/login.png` shows 302; following the `location` returns bytes whose `sha256sum` is the declared one. A path the version does not list is 404; the public key gets 403 for both.
- **Cleanup.** Delete `add-logout`: `login.png` still downloads for `add-login`. Delete `add-login` too, wait for the sweep (`Caches.SweepJob` runs every 5 minutes; the object goes once its last upload URL has expired), then `curl --aws-sigv4 … -I http://127.0.0.1:9198/gfbucket/<key>` answers 404. The key is the path of the download `location` after `/gfbucket/`.
- **Cap.** In a project of its own, push an 8 MiB artifact and leave it pending (202), then push a new 3 MiB artifact: 507, and `$C db "select count(*) from stored_change_objects"` shows only the 8 MiB digest. A push declaring only the 8 MiB digest is not refused.
- **No store.** On the store-less instance, a push with an artifact answers 503 naming the next step, and `stored_change_versions` and `stored_change_pushes` stay empty; a push without artifacts answers 201.
- **Proof.** Keep the `api/` files, the `PUT` and download transcripts (status and headers, never the presigned query string in `run.md`), the `db` output and the store `HEAD` answers.

## Gotchas

- The id comes only from `change.md`'s front matter, never from the URL, so a push to `…/changes` with another id in the path does not exist as a route.
- A duplicate is decided by the set of paths and every file's bytes. Adding or removing a trailing newline is a new version.
- Once the latest version's status is `archived`, every push of that id except an identical one is 409. Use a new id for a new change in the same run.
- A change request links a change by `change_id` alone, and a closed or merged one still blocks the delete. A run that needs to delete a linked change must use another id; change requests cannot be deleted.
- The artifact cap is server-wide (`STORED_CHANGE_ARTIFACT_QUOTA_BYTES`), applied to each project, so drive `artifacts-cap` in a project no other step fills.
- A commit right before `expires_at` still answers 409 for a push with missing uploads; read `expires_at` from the 202 and commit after it to see the 404.
- Presigned upload and download URLs are bearer credentials. Keep them out of `run.md` and the reply; `server.log` must have no `X-Amz-Signature` match.
- `$C api` takes the body as one argument. Build bodies with `jq -n` into a file and pass `"$(cat file)"`, since `change.md` text holds newlines and quotes.
