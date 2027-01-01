---
name: deploying-goodflows
description: "Deploys the GoodFlows web app (the Phoenix app in app/) to the Fly app goodflows, checks which commit is live, and rolls back a bad release. Use when asked to deploy, ship to production or Fly, check whether the latest code is deployed, find the deployed commit, or roll back."
---

# Deploying GoodFlows to Fly

Production is the Fly app `goodflows` (org `goodway`, region `iad`, one machine, served at https://app.goodflows.dev). `flyctl` in the orb is already signed in.

Deploying changes production. Deploy or roll back only when the user asked for that in this thread; checking what is live never needs approval.

## Facts about this deployment

- `app/fly.toml` and `app/fly.just` are gitignored. They live on the maintainers' machines, so an orb usually has neither. Never commit them.
- The image is built from `app/Dockerfile`. It takes `GIT_SHA` and `BUILT_AT` build args and stores each as the environment variable of the same name in the running machine. `GET /api/v1/version` reports them as `commit` and `built_at`, without an API key. Releases deployed before an arg existed do not have it, and releases older than the route answer it with 404.
- `deploy.release_command` is `/app/bin/migrate`, which runs `GoodFlows.Release.migrate` in a temporary machine before the new release starts. If it fails, the deploy stops and the old release keeps serving.
- Migrations are not rolled back by a rollback. A rollback to an image older than the newest migration must still work with the migrated schema.
- The change editor uploads artifacts from the browser straight to the object store bucket (`CACHE_S3_BUCKET`) through presigned PUTs. The bucket needs a CORS rule for the dashboard's origin, or every dashboard upload fails in the browser and the editor reports that the store could not be reached or refused the origin. On R2 or S3 the rule is:

  ```json
  [{"AllowedOrigins": ["https://app.goodflows.dev"],
    "AllowedMethods": ["PUT", "GET", "HEAD"],
    "AllowedHeaders": ["content-type", "x-amz-checksum-sha256"],
    "ExposeHeaders": ["ETag"], "MaxAgeSeconds": 600}]
  ```

  Before the first deploy with the editor, check that the bucket has it. Setting it changes shared infrastructure, so do it only when the user asks. `app/.env.sample` documents the same rule.
- `/app/releases/COOKIE` in the image is a secret. Do not print it, and do not dump `/app/releases` or the environment wholesale; read only the variable you need.

## Check what is live

```bash
fly releases -a goodflows --image | head -5
curl -sS https://app.goodflows.dev/api/v1/version    # data.commit, data.built_at and data.version
```

- Images deployed by this skill are labelled `main-<short sha>`, which `fly releases --image` shows.
- If the route answers 404 or `commit` is `null`, read the variable instead: `fly ssh console -a goodflows -C 'printenv GIT_SHA'`.
- If `GIT_SHA` is empty too and the label is a `deployment-…` ID, the release predates the build arg. Estimate the commit from the release build time instead: `fly ssh console -a goodflows -C 'ls -l --time-style=full-iso /app/releases'` and find the last `origin/main` commit before that time. Also compare the newest migration in `/app/lib/good_flows-*/priv/repo/migrations` with `app/priv/repo/migrations`. Report this as an estimate.

To see whether a deploy would ship anything, compare the live commit with `origin/main`, looking only at what goes into the image:

```bash
git fetch --quiet origin
git log --oneline <live-sha>..origin/main -- app ':!app/test'
```

No output means `main` has no app changes since the live release.

## Deploy

1. Deploy a pushed commit from `main`, normally `origin/main`. Check out a clean tree at that commit (`git status --short` is empty), so `GIT_SHA` names exactly what was built. If the user wants a different commit, use that one and say so.
2. Make sure `goodflows run ci` passed on that commit. If you have no passing run for it, run it from the repository root (see the `run-ci-goodflows` skill) and stop on failure.
3. If `app/fly.toml` is missing, fetch the live config: `cd app && fly config save -a goodflows`. Leave the file uncommitted.
4. Deploy from `app/`:

   ```bash
   cd app
   fly deploy -a goodflows --remote-only \
     --build-arg GIT_SHA=$(git rev-parse HEAD) \
     --build-arg BUILT_AT=$(date -u +%Y-%m-%dT%H:%M:%SZ) \
     --image-label main-$(git rev-parse --short HEAD)
   ```

   The build takes several minutes. Run it in the background and follow its output with `shell_command_status`. Do not start a second deploy while one is running.

5. Verify:

   ```bash
   fly releases -a goodflows --image | head -3          # new version, status complete, label main-<sha>
   test "$(curl -sS https://app.goodflows.dev/api/v1/version | jq -r .data.commit)" = "$(git rev-parse HEAD)" &&
     echo "live commit matches"                        # the live route reports the deployed commit
   curl -s -o /dev/null -w '%{http_code}\n' https://app.goodflows.dev/users/log-in  # 200
   fly logs -a goodflows --no-tail | tail -50          # no crash loop or migration errors
   ```

Report the release version, the deployed commit as a link to `https://github.com/agoodway/goodflows_web/commit/<sha>`, and the checks above.

## Roll back

Only when the user asks. Pick the last good release's image from `fly releases -a goodflows --image`, then redeploy that image without building:

```bash
cd app
fly deploy -a goodflows --image registry.fly.io/goodflows:<tag>
```

The release command runs migrations again, which is a no-op for an older image. Verify the same way as a deploy, but compare the live `commit` with the commit in the image's label, not with `HEAD`. An image older than the version route answers it with 404. Warn the user if the newer release added migrations, since the schema stays migrated.

### Rolling back past the code review rules

Version 1.14.0 added the verdict rules `code_review_missing`, `code_review_failed` and `code_review_needs_person`. An older release does not know them. While a stored verdict still has one, the older release can answer 500 to a write on another change request that links the same stored change. `bin/recompute_verdicts` cannot repair two linked change requests that both have one, because it recomputes one at a time and reads the other's old reasons.

When the live `version` is 1.14.0 or later and the image you roll back to is older, tell the user before the rollback that:

- The older release ignores every project's `code_review` settings. A change request that only those rules held becomes mergeable, and can merge, until you roll forward.
- It also refuses a policy that has a `code_review` section with 422. A policy written without the section turns the settings off for good, also after rolling forward.

Then:

1. Roll back as above and verify it.
2. Open a shell on the machine with `fly ssh console -a goodflows` and recompute each project's verdicts together:

   ```bash
   /app/bin/good_flows eval 'Application.ensure_all_started(:ssl); Application.load(:good_flows); Ecto.Migrator.with_repo(GoodFlows.Repo, fn _ -> for(p <- GoodFlows.Repo.all(GoodFlows.Projects.Project), do: IO.inspect({p.slug, try do GoodFlows.ChangeRequests.recompute_project(p.id) rescue e -> {:failed, Exception.message(e)} end})) end)'
   ```

   It covers the projects of every account and prints each project's slug with the number of change requests it recomputed; an archived project shows 0. It writes no policy version. It was tested on 1.13.0, the release before these rules. A project that fails prints `:failed` with the error and does not stop the others. Fix its cause and run the command again, which is safe.
3. In the same shell, run `/app/bin/recompute_verdicts; echo $?`. It must print `0`. Otherwise it names each change request that still fails.

After rolling forward to 1.14.0 or later, the verdicts the older release computed still lack the code review rules. Run `fly ssh console -a goodflows -C /app/bin/recompute_verdicts` once the new release is live. It applies each project's current policy again, so a change request without a passing review is held again. It cannot undo a merge made in between.

### Rolling back past service accounts

The release that added service accounts (migration `20270101090000_create_service_accounts`) checks each service token against its grant and per-project entries. An older release does not: it honours a service token with the service user's plain membership, so a connected bot could read and write every project in its account.

When the image you roll back to is older than that release, before the rollback:

1. Note whether `fly secrets list -a goodflows` shows `SERVICE_ACCOUNTS_ENABLED`. The roll-forward step below depends on it.
2. Turn service access off so no new grant is issued: `fly secrets unset SERVICE_ACCOUNTS_ENABLED -a goodflows` (this restarts the machines), and wait until the restart completes.
3. End every active service grant, with its tokens and webhook subscriptions:

   ```bash
   fly ssh console -a goodflows -C "/app/bin/good_flows eval GoodFlows.Release.end_service_grants"
   ```

   It prints how many grants it ended and is safe to run again. Run it once more right before the rollback if anyone could have connected in between.
4. Roll back as above and verify it.

After rolling forward, wait until every machine runs the new release. If `SERVICE_ACCOUNTS_ENABLED` was set before the rollback, turn service access back on: `fly secrets set SERVICE_ACCOUNTS_ENABLED=true -a goodflows` (the value must be exactly `true`; this restarts the machines). Until then no bot can connect. Once the restart completes, ask owners and admins for fresh consent for each bot, and register its webhooks again. If it was not set, leave it unset and skip the consent request.

## Failures

- Build fails: read the builder output; it is the same Dockerfile `mix release` path, so reproduce locally with `MIX_ENV=prod mix release` in `app/` if the error is unclear.
- Release command fails: `fly logs -a goodflows --no-tail` shows the migration error. The previous release is still serving; fix forward with a new commit.
- Dashboard artifact uploads fail with "could not be reached, or its CORS rule does not allow PUT": the bucket lacks the CORS rule above for `https://app.goodflows.dev`.
- Machine fails health checks after starting: check `fly logs` for a boot error, such as a missing secret (`fly secrets list -a goodflows` shows names only). Roll back if the user wants production restored before the fix.
