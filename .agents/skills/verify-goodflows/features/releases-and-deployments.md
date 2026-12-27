---
paths:
  - "app/lib/good_flows/releases.ex"
  - "app/lib/good_flows/releases/**"
  - "app/lib/good_flows/deployments.ex"
  - "app/lib/good_flows/deployments/**"
  - "app/lib/good_flows/storage_errors.ex"
  - "app/lib/good_flows_web/controllers/api/v1/release_*.ex"
  - "app/lib/good_flows_web/controllers/api/v1/deployment_*.ex"
  - "app/lib/good_flows_web/controllers/release_file_controller.ex"
  - "app/lib/good_flows_web/plugs/deployment_start.ex"
  - "app/lib/good_flows_web/live/release_live/**"
  - "app/lib/good_flows_web/components/release_components.ex"
  - "app/lib/good_flows_web/schemas/release_*.ex"
  - "app/lib/good_flows_web/schemas/deployment*.ex"
  - "app/lib/good_flows_web/schemas/environment_*.ex"
  - "app/priv/repo/migrations/*_create_releases.exs"
  - "app/priv/repo/migrations/*_create_deployments.exs"
  - "app/priv/repo/migrations/*_add_external_id_to_deployments.exs"
  - "app/lib/good_flows/keyset_cursor.ex"
  - "app/lib/good_flows/caches.ex"
  - "app/lib/good_flows/caches/sweep_job.ex"
  - "app/lib/good_flows_web/live/project_live/show.ex"
  - "app/lib/good_flows_web/router.ex"
  - "app/lib/good_flows_web/controllers/fallback_controller.ex"
  - "app/lib/good_flows_web/plugs/body_parsers.ex"
  - "app/lib/good_flows/project_events.ex"
  - "app/test/good_flows/releases_concurrency_test.exs"
  - "app/test/good_flows/deployments_concurrency_test.exs"
  - "app/test/good_flows/storage_errors_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/release_controller_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/deployment_controller_test.exs"
  - "app/test/good_flows_web/live/release_live_test.exs"
  - "app/test/good_flows_web/release_hygiene_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/openapi_test.exs"
  - ".agents/skills/verify-goodflows/scripts/object-store"
  - ".agents/skills/verify-goodflows/features/releases-and-deployments.md"
  - "goodflows/specs/releases/**"
  - "goodflows/specs/deployments/**"
  - "goodflows/changes/archive/*-add-releases-and-deployments/**"
  - "goodflows/changes/archive/*-add-deployment-external-id.md"
---

# Releases and deployments

A release script stores a project's versioned releases in GoodFlows instead of GitHub Releases: it creates a draft with a version, commit, Markdown notes and declared files, uploads each file to the object store by presigned `PUT`, and publishes once every file is there with its declared size and SHA-256. Keys of the account list and show releases and download a published release's files. A deploy script then records each deployment of a published release to a named environment and finishes it once as `succeeded` or `failed`; the environments list shows each environment's current release. Members see releases, their files and each environment's current release in the dashboard.

## Sub-features

- `releases-create` creates a draft (`201`) with one presigned upload per declared file and an `expires_at` 24 hours out; the identical body again answers `200` with fresh uploads, a different body for the same version `409`, and invalid fields (`version`, `commit`, duplicate file names, a size over 5 GiB) `422` naming the field.
- `releases-publish` publishes once every object matches (`200`, `published_at` set, `expires_at` null, one `release_published` event), refuses with `422` on `files` naming each missing or differing file while the release stays a draft, and answers a second publish with the same body and no second event.
- `releases-read` lists releases newest first with `file_count`, filters by `status` and `commit` (`422` naming the accepted values for a malformed one), pages with `limit` and `next_cursor`, and shows one release with its notes and files.
- `releases-download` redirects a published release's file (`302`) to a download with the declared bytes, and answers `404` for a draft's file, an unknown name or an unknown version.
- `releases-expire` hides a draft past its `expires_at` from show, list and publish, and the sweep deletes it and queues its objects.
- `releases-delete` deletes a release (`204`) and queues its objects, and answers `409` for a release a deployment names.
- `deployments-record` starts a deployment of a published release (`201`, `in_progress`), finishes it once (`200`; the same status again is `200` with no event, another status `409`), lists deployments with filters, and refuses a draft or unknown version, an empty `environment` and a non-http `url` with `422`.
- `deployments-external-id` makes a start safe to repeat: an `external_id` is unique per project and environment. A start with an `external_id` its environment already has answers `200` with the stored deployment and no event, or `409` `external_id_conflict` naming the stored `deployment_id` and the differing `fields` (`version`, `url` or both). The same `external_id` in another environment starts its own deployment (`201`). A malformed `external_id` is `422`, `GET /deployments?external_id=` finds up to one deployment per environment, and a database timeout is `503` with `retry-after` instead of `500`.
- `environments-current` lists every environment with a deployment in name order, each with the succeeded deployment that finished last as `current`, or null.
- `releases-keys` lets a `pk_` key read, list and download but answers `403` on every write; no key or a revoked key is `401`; another account's key is `404`.
- `releases-dashboard` shows a project's Releases page, a release page with rendered notes, a file table and download links only when published, the release's deployments with the `external_id` of each that has one, and an Environments card on the project page.

## How to get to it (user POV)

- API under `$GF_URL/api/v1/projects/<slug>`: `POST /releases`, `POST /releases/<version>/publish`, `GET /releases`, `GET /releases/<version>`, `GET /releases/<version>/files/<name>`, `DELETE /releases/<version>`, `POST /deployments`, `POST /deployments/<id>/status`, `GET /deployments`, `GET /environments`. Swagger UI at `$GF_URL/api/v1/docs`.
- Dashboard: the project page `/dashboard/accounts/acme-corp/projects/<slug>` (Environments card, Releases link), `/…/projects/<slug>/releases` and `/…/projects/<slug>/releases/<version>`.

## Driving it with control-goodflows

Preconditions:

- Object storage needs no setup: launch starts the run's local store (`scripts/object-store`, bucket `verify`) and points the server at it. Its port is `GF_STORE_PORT` in `$GF_RUN_DIR/instance.env`.
- `export GF_API_KEY="$(. "$GF_RUN_DIR/cli.env"; echo "$GOODFLOWS_API_KEY")"` (an `sk_` key of Acme Corp). For `releases-keys`, create a public key `verify-public` on Acme Corp's API keys page and a public key on Globex Industries' page, as in [API keys](./api-keys.md).
- A project: `$C api rel-project POST /api/v1/projects '{"slug":"rel"}'` returns 201.
- Build each release body with `jq -n` into a file: `{"version", "commit": "<40 hex>", "notes", "files": [{"name", "size", "sha256", "content_type"}]}`, with `size` and `sha256` from `stat -c %s` and `sha256sum` of a local file.

- **Create and publish.** `$C api rel-create POST /api/v1/projects/rel/releases "$(cat r1.json)"` returns 201, `status` `draft`, one `uploads` entry. `PUT` the file with `curl --upload-file` to its `upload_url`, sending every header in `upload_headers`: 200. `$C api rel-publish POST /api/v1/projects/rel/releases/1.0.0/publish '{}'` returns 200 with `status` `published`. Publishing a release with an un-uploaded file returns 422 naming that file, and `GET …/releases/<version>` still shows `draft`.
- **Retry and conflict.** Send the same create body again: 200 with fresh uploads. Change the `commit`: 409.
- **Read and download.** `GET …/releases`, `?status=published`, `?commit=<sha>`, `?limit=1` then `next_cursor`, and `GET …/releases/1.0.0` (notes and files). `curl -s -D - -o /dev/null -H "authorization: Bearer $GF_API_KEY" $GF_URL/api/v1/projects/rel/releases/1.0.0/files/<name>` shows 302; the bytes at `location` have the declared `sha256sum`.
- **Expire.** Create a draft, then expire it with a logged setup write: `psql` against the run database named in `run.md` (`update releases set expires_at = now() - interval '1 minute' where version = '3.0.0'`). Show and publish answer 404. Run the sweep once: `cd app && BRANCH_DB=<run branch db> MIX_ENV=dev mix run -e 'IO.inspect(GoodFlows.Caches.SweepJob.perform(%{}, %PgFlow.Context{run_id: Ecto.UUID.generate(), step_slug: :sweep, task_index: 0, attempt: 1, repo: GoodFlows.Repo}), label: "sweep")'` prints `releases_expired` 1, and `$C db "select object_key from cache_object_deletions"` lists the file's object.
- **Deploy.** `$C api dep-start POST /api/v1/projects/rel/deployments '{"version":"1.0.0","environment":"production","url":"https://app.example.com"}'` returns 201 `in_progress`. `POST …/deployments/<id>/status '{"status":"succeeded"}'` returns 200; `failed` afterwards returns 409. Leave a second production deployment `in_progress` and fail one in `staging`, then `GET …/environments`: `production` current is the succeeded one, `staging` current is null. `DELETE …/releases/1.0.0` returns 409.
- **Repeat a start.** `$C api dep-ext POST /api/v1/projects/rel/deployments '{"version":"1.0.0","environment":"production","external_id":"deploy:1"}'` returns 201. The same command again returns 200 with the same `id`, and `GET …/events` still holds one event for that `id`. With `"url":"https://other.example.com"` added it returns 409 with `errors.error` `external_id_conflict` and `errors.fields` `["url"]`. With `"environment":"staging"` it returns 201 with another `id`, then 200 with that `id`. `GET …/deployments?external_id=deploy:1` now lists both deployments, `&environment=production` only the first, and `?external_id=a%20b` returns 422.
- **Simultaneous starts.** Send six identical starts with a new `external_id` in parallel with `curl`: one 201 and five 200, all with one `id`. Six starts with one new `external_id`, each to a different `environment`, return six 201 with six ids.
- **Database timeout.** Hold `LOCK TABLE deployments IN SHARE MODE` in a `psql` transaction on the run database for 40 seconds, recorded as setup. A start with an `external_id` returns 503 with `retry-after` after about 15 seconds. After the lock is released, the same body returns 201 or 200, then 200 with the same `id`.
- **Events.** `GET …/events` holds one `release_published` per publish and one `deployment_status_changed` per start and finish, all with `number` null and `actor.channel` `cli`.
- **Dashboard.** `$C login`, open `/dashboard/accounts/acme-corp/projects/rel/releases` and the release page, take screenshots and an ARIA snapshot, follow a download link, and open the project page for the Environments card. On the release page, `#deployment-external-id-<id>` shows a deployment's `external_id` and does not exist for a deployment without one.
- **Proof.** Keep the `api/rel-*` and `api/dep-*` files, the `PUT` and download transcripts (status and headers only), the `db` output, screenshots and snapshots.
- **Teardown.** `$C cleanup` stops the server and the run's store and drops their data.

## Gotchas

- Release creation reserves `latest` in every letter case. Submit a valid commit with `"version":"Latest"` and an empty files list. Expect 422 on `version`. See [Public pages](./public-pages.md) for the newest published release selector.

- Presigned upload and download URLs are bearer credentials. Keep them out of `run.md` and the reply; `server.log` must have no `X-Amz-Signature` match.
- `$C db` only reads. The expire step's write goes through `psql` and is recorded in the run as setup, not proof.
- A deployment cannot be deleted, and a release a deployment names cannot be deleted, so a project with a deployment can never be deleted. Use a scratch project for deployment steps.
- `psql` needs `PGHOST`, `PGUSER` and `PGPASSWORD`, which `$C` sets only for itself. Before a start that should meet a table lock, check in `pg_locks` that the lock is granted; without it the start answers 201.
- Keep `external_id` to `[A-Za-z0-9._:-]`, starting with a letter or digit, at most 128 bytes. A finished deployment never restarts, so a new attempt in the same environment needs a new `external_id`.
- A deployment needs a published release; a draft or unknown version answers 422 on `version`.
- Version and file name allow only `[A-Za-z0-9._+-]`, starting with a letter or digit, because both appear in URL paths.
- `$C api` takes the body as one argument; build bodies with `jq -n` into a file and pass `"$(cat file)"`.
- In the headless browser, opening a release page's Download link starts a file download, so the page URL never leaves the app. Prove the link with curl and the member's session cookie instead: read `_good_flows_key` from `$C browser cookies`, then `curl -s -D - -o /dev/null -b "_good_flows_key=<value>" <the link's href>` shows 302 to the store, and the bytes at its `location` have the declared `sha256sum`.
