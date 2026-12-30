---
paths:
  - "app/lib/good_flows/caches.ex"
  - "app/lib/good_flows/caches/**"
  - "app/lib/good_flows_web/controllers/api/v1/cache_*.ex"
  - "app/lib/good_flows_web/schemas/cache_*.ex"
  - "app/lib/good_flows_web/plugs/require_cache_access.ex"
  - "app/lib/good_flows_web/plugs/api_auth.ex"
  - "app/lib/good_flows_web/plugs/load_project.ex"
  - "app/lib/good_flows/accounts/api_key.ex"
  - "app/lib/good_flows_web/api_params.ex"
  - "app/lib/good_flows_web/router.ex"
  - "app/lib/good_flows_web/controllers/fallback_controller.ex"
  - "app/lib/good_flows_web/controllers/error_json.ex"
  - "app/config/config.exs"
  - "app/config/runtime.exs"
  - "app/priv/repo/migrations/*_cache_*.exs"
  - "app/test/good_flows/caches/**"
  - "app/test/good_flows/caches_*.exs"
  - "app/test/good_flows_web/cache_hygiene_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/cache_*_test.exs"
  - "app/test/support/fixtures/cache_fixtures.ex"
  - "app/test/support/object_store_fake.ex"
  - "app/scripts/minio.sh"
  - "scripts/e2e-cache-smoke.sh"
  - "scripts/cache-object-store-check.sh"
  - "goodflows/specs/cache-storage/**"
  - "openspec/changes/archive/*-add-remote-cache-storage/**"
  - "openspec/changes/archive/*-add-multipart-cache-uploads/**"
  - ".agents/skills/verify-goodflows/features/caches-api.md"
---

# Caches API

A CI job saves and restores a project's job caches through `/api/v1/projects/<slug>/caches`. It reserves a 64-hex key in a scope (a branch or any other label), uploads the archive to the presigned URL it gets back, and commits it. Later jobs restore it by exact key or by the newest entry with a partial key: first in their own scope, then in the project's default-branch scope, and never in any other scope. A private key mints project cache keys (`ck_`) for CI at `/api/v1/projects/<slug>/cache-keys`, with read or read-write access and an optional bound scope. The same private key lists and purges entries. Public keys get no cache access, and a cache key works on its own project's cache routes and nowhere else. Every `/caches` route answers 503 while the server has no cache bucket. The `/cache-keys` routes work without one.

## Sub-features

- `cache-keys-mint` mints a `ck_` key with `access` `read` or `read_write`, an optional `scope` and `ttl_seconds`, and an optional `name` (`201`, the token shown only in this response, `ttl_seconds` omitted gives 21,600 seconds). It answers `422` naming the field for a bad `access`, `scope`, `name`, lifetime or extra key, and `422` with `The project has <n> active cache keys, the most allowed; revoke one first` at the cap.
- `cache-keys-list` lists the project's active cache keys newest first, without tokens, with `limit`, `cursor` and `next_cursor`.
- `cache-keys-revoke` revokes a cache key (`204`, again `204` when already revoked), after which the key gets `401`. It answers `404` for another project's key, an `sk_` key's id, or an id that is not a UUID.
- `caches-lookup-key` restores an entry by exact key at `GET …/caches/entries/<key>?scope=<s>` (`200` with `download_url` and `download_url_expires_at`), falling back to the default-branch scope, and answers `404` for a key only another scope or a reservation holds.
- `caches-lookup-partial` restores the newest committed entry with `partial` at `GET …/caches/entries?partial=<p>&scope=<s>`, where an entry in the requested scope beats a newer one on the default branch. `partial` is required (`422` without it).
- `caches-reserve` reserves a key in a scope from `name`, `partial`, `scope`, `size` and `sha256` (`201` with `upload_id`, `upload_url`, `upload_headers`, `upload_url_expires_at` and `expires_at`, or `upload_parts` when the body has `parts`). It answers `409` `The key is already committed or reserved in this scope`, `415` for a body that is not JSON, `422` naming a bad or extra field, and `404` for a path key that is not 64 lowercase hex.
- `caches-commit` commits an uploaded reservation at `POST …/caches/uploads/<upload_id>/commit` (`200` with the entry and a download URL, and `200` again with the same entry on a repeat). Before the upload it answers `422` with `errors.upload` `["is missing"]` and frees the key. It answers `404` for another key's reservation, an expired one, or an `upload_id` that is not a lowercase UUID.
- `caches-list` lists committed entries newest first at `GET …/caches`, filtered by `name` and `scope`, without download URLs, with `usage` (`bytes`, `entries`, `quota_bytes`, `max_entries`) counting committed entries and unexpired reservations.
- `caches-purge` deletes one key in one scope at `DELETE …/caches/entries/<key>?scope=<s>` (`200` `{"data": {"deleted": 1}}`, `0` when nothing matched, `422` on `scope` without one), and every entry and reservation matching `name`, `scope` and `partial` at `DELETE …/caches/entries` (`422` `Give at least one of name, scope or partial` without a filter).
- `caches-scope-access` lets a bound key read its own scope, the default branch, or no scope, and write only its own scope. An unbound `read_write` key writes any scope, and a `read` key never reserves or commits. A key that cannot satisfy the request gets `403` before its body or query is checked.
- `caches-limits` refuses a reservation above `CACHE_MAX_ENTRY_BYTES` with `413` `size is above the cache entry cap`, evicts the least recently used committed entries to fit a new reservation into the project's quota, and answers `507` `Unexpired reservations fill the project's cache quota; retry later` when reservations alone fill it.
- `caches-no-store` answers `503` `Remote caches are not configured on this server` on every `/caches` route while the server has no cache bucket, and `503` `The cache object store is unavailable; retry the request` with `retry-after: 1` when the store cannot be reached on a commit, keeping the reservation for a retry.
- `caches-key-refusals` answers `403` `Forbidden - insufficient permissions` to a `pk_` key on every `/caches` and `/cache-keys` route, and to a `ck_` key on another project's caches, on `GET …/caches`, on both purges, on `/cache-keys`, and on every route outside the cache routes (`/api/v1/me`, `/api/v1/projects`). Missing, expired and revoked keys get `401`.

## How to get to it (user POV)

- `POST`, `GET` and `DELETE $GF_URL/api/v1/projects/<slug>/cache-keys[/<id>]` with a private key.
- `GET …/caches/entries/<key>`, `GET …/caches/entries?partial=…`, `POST …/caches/entries/<key>` and `POST …/caches/uploads/<upload_id>/commit` with a private or cache key, plus a `PUT` of the archive to `upload_url` and a `GET` of `download_url`, both without `Authorization`.
- `GET …/caches`, `DELETE …/caches/entries/<key>?scope=…` and `DELETE …/caches/entries?…` with a private key.
- Swagger UI at `$GF_URL/api/v1/docs`, under `Caches` and `Cache keys`.

## Driving it with control-goodflows

Preconditions:

- Baseline state. A private key (`verify-private`) and a public key (`verify-public`) of Acme Corp created on the API keys page, as in [API keys](./api-keys.md). Keep each token in a file outside the run folder and export the one a step needs as `GF_API_KEY`.
- A project `verify-cache` created with the private key: `$C api cache-project POST /api/v1/projects '{"slug":"verify-cache"}'` returns 201 with `default_branch` `main`.
- For everything except `cache-keys-*`, `caches-key-refusals` and the first half of `caches-no-store`: a cache bucket. Set up versitygw as in [Stored changes API](./stored-changes-api.md#artifacts-object-store-first), steps 1 to 3 and 5. In step 4, export the five `CACHE_S3_*` variables, plus `CACHE_RESERVATION_TTL_SECONDS=150` and `CACHE_UPLOAD_URL_TTL_SECONDS=60` so a reservation expires within a run. Launch from that shell. Write the non-secret settings to `STORE.txt` in the run folder.
- Keys and digests: `K1=$(printf k1 | sha256sum | cut -c1-64)` and `P=$(printf deps | sha256sum | cut -c1-64)`. An archive `a.tgz` of a few hundred bytes, with `SHA=$(sha256sum a.tgz | cut -c1-64)` and `SIZE=$(stat -c %s a.tgz)`.

Cache keys (no bucket needed):

- **Mint.** With the private key, run `$C api ck-rw POST /api/v1/projects/verify-cache/cache-keys '{"access":"read_write","scope":"feature/login","ttl_seconds":3600}'`. The result is HTTP 201 with `data.token` starting `ck_`, `access` `read_write`, `scope` `feature/login` and `expires_at` an hour ahead. Mint `ck-read` with `{"access":"read"}` (`expires_at` 21,600 s ahead), `ck-forever` with `{"access":"read","ttl_seconds":null,"name":"orbs"}` (`expires_at` null), and `ck-free` with `{"access":"read_write"}`. Keep each token in a file outside the run folder.
- **Mint refused.** Each of these returns 422 naming the field: `{"access":"read_write","ttl_seconds":null}` (`ttl_seconds: is required for read_write keys`), `{"access":"read_write","ttl_seconds":86401}` (`ttl_seconds`), `{"access":"read","ttl_seconds":null}` (`name: is required for a key without expiry`), `{"access":"write"}` (`access`), and `{"access":"read","ttl":3600}` (`ttl: is not allowed`). `$C db "select count(*) from api_keys where type in ('cache_read','cache_write')" caches/db-keys.txt` still shows 4.
- **List.** `$C api ck-list GET /api/v1/projects/verify-cache/cache-keys` returns 200 with four rows, newest first, each with `id`, `name`, `access`, `scope`, `token_prefix`, `expires_at`, `last_used_at` and `inserted_at`, and no `token`. `?limit=2` returns two rows and a `next_cursor`. `?cursor=bogus` and `?limit=0` return 422.
- **Revoke.** Revoke `ck-read` with `$C api ck-revoke DELETE /api/v1/projects/verify-cache/cache-keys/<id>`: 204. The same request again: 204. With `ck-read` exported, `$C api ck-revoked GET /api/v1/projects/verify-cache/caches/entries/$K1` returns 401. With the private key, `DELETE …/cache-keys/not-a-uuid` returns 404.
- **Refusals.** With the public key, `GET`, `POST` and `DELETE` on `…/cache-keys` each return 403 `Forbidden - insufficient permissions`. With `ck-free`, `GET /api/v1/me`, `GET /api/v1/projects` and `GET …/verify-cache/cache-keys` each return 403.

Caches with a bucket:

- **Reserve.** With `ck-rw`, run `$C api cache-reserve POST /api/v1/projects/verify-cache/caches/entries/$K1 "{\"name\":\"deps\",\"partial\":\"$P\",\"scope\":\"feature/login\",\"size\":$SIZE,\"sha256\":\"$SHA\"}"`. It returns 201 with `upload_id` (a UUID), `upload_url`, `upload_headers` holding exactly `content-length`, `content-type` (`application/gzip`) and `x-amz-checksum-sha256`, `upload_url_expires_at` and `expires_at`. `GET …/caches/entries/$K1?scope=feature/login` still returns 404.
- **Upload and commit.** `curl -s -o /dev/null -w '%{http_code}\n' -X PUT --upload-file a.tgz -H 'content-type: application/gzip' -H "x-amz-checksum-sha256: <value from upload_headers>" "<upload_url>"` prints 200. `$C api cache-commit POST /api/v1/projects/verify-cache/caches/uploads/<upload_id>/commit` (no body) returns 200 with `key`, `partial`, `name`, `scope`, `size`, `sha256`, `created_at`, `download_url` and `download_url_expires_at`. Commit again: 200 with the same fields apart from the download URL and its expiry. `curl -s "<download_url>" | sha256sum` prints `$SHA`.
- **Multipart.** Reserve `K1` in a new scope such as `feature/multi` with a two-part archive of at least 5,242,880 bytes per part (the last part shorter), declaring `"parts": {"size": 5242880, "md5": ["<base64 MD5 of part 1>", "<base64 MD5 of part 2>"]}`. The 201 has `upload_parts`, one `{number, url, headers}` per part, and no `upload_url`. `PUT` each part to its `url` with that part's `content-length` and `content-md5` (`200`), then commit: 200, and `curl -s "<download_url>" | sha256sum` prints the archive's SHA-256.
- **Commit refused.** Reserve `K2=$(printf k2 | sha256sum | cut -c1-64)` in `feature/login` with `ck-rw` and commit without uploading: 422 with `errors.upload` `["is missing"]`, and reserving `K2` again returns 201. Commit that new reservation with the private key: 404 `Not Found`. Commit `…/uploads/not-a-uuid/commit`: 404. Wait past the 201's `expires_at` and commit with `ck-rw`: 404.
- **Conflict.** Reserve `K1` in `feature/login` again with `ck-rw`: 409 `The key is already committed or reserved in this scope`. With the private key, reserve `K1` in scope `main` with the same archive, upload and commit it: 201 then 200.
- **Reserve refused.** With the private key: an extra body key `"project":"verify-cache"` returns 422 with `project: is not allowed`, a missing `sha256` returns 422 on `sha256`, `"size":0` and `"size":"10"` return 422 on `size`, and `"scope":"main\n"` returns 422 on `scope`. A path key in uppercase hex returns 404. `curl -s -o /dev/null -w '%{http_code}\n' -X POST -H "authorization: Bearer $GF_API_KEY" -H 'content-type: application/x-www-form-urlencoded' --data 'name=deps' "$GF_URL/api/v1/projects/verify-cache/caches/entries/$K2"` prints 415.
- **Lookup by key.** With the private key, `GET …/caches/entries/$K1?scope=feature/login` returns the `feature/login` entry. Purge it with `DELETE "…/caches/entries/$K1?scope=feature/login"` (see Purge), and the same request returns the `main` entry (`data.scope` `main`). `GET …/caches/entries/$K1?scope=feature/other` returns the `main` entry too, and `GET …/caches/entries/$K1` without `scope` reads only `main`. Commit a key `K3` only in `feature/other`: `GET …/caches/entries/$K3?scope=feature/login` and `GET …/caches/entries/$K3` both return 404.
- **Lookup by partial.** With the private key, commit one `feature/login` entry with `partial` `$P` under a new key, then two `main` entries with `partial` `$P` under two more new keys, each with the Reserve body's `name` `deps` and `partial`. `GET …/caches/entries?partial=$P&scope=main` returns the last `main` entry committed. `…&scope=feature/login` returns the `feature/login` entry even though both `main` ones are newer. `GET …/caches/entries` without `partial` returns 422 on `partial`.
- **Scope access.** With `ck-rw` (bound to `feature/login`), reserving in scope `main` returns 403. With `ck-forever` (read, unbound), a lookup with `scope=feature/login` returns 200 and any reserve returns 403. Mint a key with `{"access":"read","scope":"feature/login"}`: `GET …/caches/entries/$K1` with no scope, `scope=main` and `scope=feature/login` all return 200, and `GET …/caches/entries?partial=$P&scope=feature/other` returns 403. With `ck-free` (unbound read-write), reserving in `pr-42` returns 201.
- **List.** With the private key, `$C api cache-list GET "/api/v1/projects/verify-cache/caches?name=deps"` returns 200 with committed `deps` entries newest first, with no `download_url`, and `usage` whose `entries` counts committed entries and unexpired reservations. `?limit=500` returns 422. With `ck-free`, `GET …/caches` returns 403.
- **Purge.** With the private key, `$C api cache-purge-one DELETE "/api/v1/projects/verify-cache/caches/entries/<key>?scope=pr-42"`, for the key `ck-free` reserved under Scope access, returns 200 `{"data": {"deleted": 1}}`, since a reservation counts too. The same request again returns `{"data": {"deleted": 0}}`. Without `?scope=…` it returns 422 on `scope`. `DELETE "…/caches/entries?name=deps&scope=main"` returns the count, and `GET …/caches/entries?partial=$P&scope=main` then returns 404. `DELETE …/caches/entries` with no query returns 422 `Give at least one of name, scope or partial`. With `ck-free`, either purge returns 403.
- **Refusals with a bucket.** With the public key, `GET …/caches/entries/$K1?scope=main` returns 403 with no `download_url` in the body, and reserve, commit, `GET …/caches` and `DELETE …/caches/entries?name=deps` each return 403. Create a second project `verify-cache-2`: `ck-free` gets 403 on `GET /api/v1/projects/verify-cache-2/caches/entries/$K1` and on a reserve there.
- **Limits.** Launch a second instance (`VERIFY_PORT=4401`) from a shell with the same store settings plus `CACHE_PROJECT_QUOTA_BYTES=1000` and `CACHE_MAX_ENTRY_BYTES=600`, make its private key in its own UI, and clean it up on its own. These limits apply to every project of that instance, so they would evict the entries of the steps above. With its private key, in a project `verify-quota`: reserve `"size":601`: 413 `size is above the cache entry cap`. Reserve and commit a 500-byte archive, then reserve `"size":600` under a new key: 201, and `GET …/caches` no longer lists the committed entry. Reserve `"size":600` under a third key without uploading the second: 507 `Unexpired reservations fill the project's cache quota; retry later`.
- **Store unavailable.** Reserve and upload a new key, then `amp orb service stop vgw-verify` and commit: 503 `The cache object store is unavailable; retry the request` with `retry-after: 1` (`curl -s -D - -o /dev/null -X POST -H "authorization: Bearer $GF_API_KEY" "$GF_URL/api/v1/projects/verify-cache/caches/uploads/<upload_id>/commit"`). Start the service again with the same command and commit: 200.
- **No bucket.** On the baseline launch with every `CACHE_S3_*` unset (or a second instance on `VERIFY_PORT=4401` with its own keys), with the private key, `GET …/caches`, `GET …/caches/entries/$K1?scope=main`, a reserve and `DELETE …/caches/entries?name=deps` each return 503 `Remote caches are not configured on this server`, while `GET …/cache-keys` returns 200. The public key gets 403 on the same routes, and an unknown project slug gets 404 `Not Found`.
- **Proof.** Keep every `api/ck-*` and `api/cache-*` file, the `PUT`, download and `retry-after` transcripts (status and headers only, never the presigned query string in `run.md`), the `db` output, and `STORE.txt`.

## Gotchas

- `key`, `partial` and `sha256` are exactly 64 lowercase hex characters. A bad path key is 404, not 422, and a bad `partial` or body `sha256` is 422 on that field.
- A scope is any label of 1 to 256 bytes with no control characters, compared byte for byte, so `pr 42..head` is a valid scope. The fallback scope is the project's current `default_branch`. A `PATCH` of `default_branch` changes which entries a lookup falls back to.
- A key that cannot satisfy the request gets 403 before anything is validated: a read key reserving with a malformed body, or a bound key asking for another scope, is 403, not 422 or 404. Drive field errors with the private key or an unbound read-write key.
- Only the key that reserved an upload can commit it. A commit with any other key, the private key included, is 404.
- A plain member's private key also mints, lists and revokes cache keys and purges caches. Only the `sk_`/`pk_` type is checked, not the role.
- The mint response saved by `$C api` holds the full `ck_` token in `api/ck-*.json`. The run database is dropped at cleanup, so the token is dead afterwards, but never paste it into `run.md` or the reply.
- The single `PUT` signs `content-length`, `content-type` and `x-amz-checksum-sha256`, so the store refuses a body whose size or SHA-256 differs. You cannot upload wrong bytes to reach a 422 on `upload` other than `is missing`.
- A reservation with `parts` needs parts of 5,242,880 bytes or more, with one base64 MD5 per part. Multipart uploads work against versitygw: upload each part to its `upload_parts` URL with its `content-length` and `content-md5`, then commit; the download's SHA-256 matches the archive's.
- `CACHE_MAX_ENTRY_BYTES` must be at most `CACHE_PROJECT_QUOTA_BYTES`, and `CACHE_UPLOAD_URL_TTL_SECONDS` at most `CACHE_RESERVATION_TTL_SECONDS`. Otherwise the server refuses to boot and launch times out.
- The 503 for a missing bucket comes after the key and project checks: a `pk_` key, another project's `ck_` key, and an unknown slug get 403 or 404 first, and a `ck_` key on `GET …/caches` or a purge gets 403. That 503 has no `retry-after`. Only the store-unavailable 503 has one.
- Purged and evicted entries leave the store on a later sweep (every 5 minutes, at least 60 s after the entry's upload URL expired), not at once. A `HEAD` of the object right after a purge still answers 200.
- Presigned upload and download URLs are bearer credentials. Keep them out of `run.md` and the reply. `server.log` must have no `X-Amz-Signature` match.
