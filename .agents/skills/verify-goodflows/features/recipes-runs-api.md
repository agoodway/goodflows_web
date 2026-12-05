---
paths:
  - "app/lib/good_flows_web/controllers/api/v1/recipe_controller.ex"
  - "app/lib/good_flows_web/controllers/api/v1/recipe_json.ex"
  - "app/lib/good_flows_web/controllers/api/v1/run_controller.ex"
  - "app/lib/good_flows_web/controllers/api/v1/run_json.ex"
  - "app/lib/good_flows_web/controllers/api/v1/sprites_credential_controller.ex"
  - "app/lib/good_flows_web/schemas/recipe*.ex"
  - "app/lib/good_flows_web/schemas/run*.ex"
  - "app/lib/good_flows_web/schemas/sprites_credential*.ex"
  - "app/lib/good_flows_web/api_params.ex"
  - "app/lib/good_flows_web/plugs/load_project.ex"
  - "app/lib/good_flows_web/plugs/api_auth.ex"
  - "app/lib/good_flows_web/router.ex"
  - "app/lib/good_flows_web/controllers/fallback_controller.ex"
  - "app/lib/good_flows_web/controllers/changeset_json.ex"
  - "app/lib/good_flows_web/controllers/error_json.ex"
  - "app/lib/good_flows/spry.ex"
  - "app/lib/good_flows/spry/**"
  - "app/priv/repo/migrations/*_create_recipes.exs"
  - "app/priv/repo/migrations/*_create_sprites_credentials.exs"
  - "app/priv/repo/migrations/*_create_runs.exs"
  - "app/priv/repo/migrations/*_create_run_steps.exs"
  - "app/test/good_flows_web/controllers/api/v1/recipe_controller_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/run_controller_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/sprites_credential_controller_test.exs"
  - "app/test/good_flows/spry/**"
  - "app/test/support/fixtures/spry_fixtures.ex"
  - ".agents/skills/verify-goodflows/features/recipes-runs-api.md"
---

# Recipes, runs, and the Sprites credential API

An API client with a dashboard-created key keeps a project's recipes under `/api/v1/projects/<slug>/recipes`. A recipe is a sprite name template plus the shell lines of four phases: `setup`, `start`, `stop`, and `teardown`. The client starts a phase as a run (or previews it as a dry run) and reads the run's status and steps. Runs execute on a Sprites VM with the account's Sprites token, which an owner or admin sets once at `/api/v1/sprites-credential` and which the API never returns. Reads accept any key. Writes and runs need a private `sk_` key.

## Sub-features

- `recipes-create` creates a recipe from `{"name": …, "setup": […], "start": […], "stop": […], "teardown": […]}` and returns 201. Omitted phases become `[]`, and `project` is the URL's slug.
- `recipes-list` lists the project's recipes ordered by name.
- `recipes-show` reads one recipe at `/api/v1/projects/<slug>/recipes/<id>`.
- `recipes-update` replaces a recipe with `PUT`. Omitted phases become empty, `name` is required again, and the project never changes.
- `recipes-delete` removes a recipe with 204, after which reads return 404. It is refused with 409 `The recipe has a queued or running run` while a run of the recipe is queued or running.
- `recipes-validation` rejects a missing or invalid `name`, a duplicate name in the project, non-string (host) steps, unknown placeholders, and `org` or `project` in the body, with 422 keyed by field (`setup[1]`, `name`, …).
- `recipes-public-readonly` returns 403 to a `pk_` key on create, update, delete, and starting runs, and 200 on reads.
- `recipe-runs-start` starts a phase with `POST …/recipes/<id>/runs` and returns 202 with a `queued` run. Needs a stored credential and the Sprites service.
- `recipe-runs-dry-run` returns the expanded plan (`sprite_name`, `sprite_exists`, `steps`) with 200 for a true `dry_run`, and creates no run. Needs a stored credential and the Sprites service.
- `recipe-runs-validation` rejects an invalid `phase`, a misplaced `no_create` or `no_destroy`, a missing or malformed `branch`, `commit`, or `remote`, and an invalid sprite name, with 422. These checks come before the credential check.
- `recipe-runs-no-credential` refuses a run or dry run with 422 when the account has no Sprites credential, and creates no run.
- `recipe-runs-conflict` refuses a second run for a sprite that already has a queued or running run with 409 and that run's `active_run_id`. Needs a run that is still active, so it needs the Sprites service.
- `recipe-runs-list` lists a recipe's runs newest first, without steps, in pages (`limit` 1 to 200, default 50; `cursor` from `next_cursor`).
- `recipe-runs-show` reads a run at `/api/v1/runs/<id>` with its steps. A `pk_` key gets the steps without `command` and `output`. Unknown ids return 404.
- `sprites-credential-status` reports `configured`, `last4`, and `updated_at` to any key, and never the token.
- `sprites-credential-set` sets or replaces the token with `PUT`, returning the same status body with 200. A blank or missing token is 422.
- `sprites-credential-delete` removes the token with 204, also when none was set.
- `sprites-credential-admin-only` returns 403 on `PUT` and `DELETE` to a `pk_` key and to a plain member's `sk_` key, while `GET` stays 200.

## How to get to it (user POV)

- Send HTTP requests with `Authorization: Bearer <key>` to:
  - `$GF_URL/api/v1/projects/<slug>/recipes` and `…/recipes/<id>` (`GET`, `POST`, `PUT`, `DELETE`),
  - `$GF_URL/api/v1/projects/<slug>/recipes/<id>/runs` (`GET` to list, `POST` to start or dry-run),
  - `$GF_URL/api/v1/runs/<run id>` (`GET`),
  - `$GF_URL/api/v1/sprites-credential` (`GET`, `PUT`, `DELETE`).
- Browse the endpoints under the `Spry` tag in Swagger UI at `$GF_URL/api/v1/docs`.

## Driving it with control-goodflows

Preconditions:

- Baseline state. Neither seeded account has a Sprites credential, recipes, or runs.
- A private key was created through the dashboard **while it showed Acme Corp** (where the seeded user is owner), as in [API keys](./api-keys.md), and its token is exported as `GF_API_KEY`. `GET /api/v1/me` reports `role` `owner`.
- Acme Corp has a project: run `$C api rr-project POST /api/v1/projects '{"slug":"verify-spry"}'` (201), as in [Projects API](./projects-api.md).
- No real Sprites token is available. Do not store a real one in a verify run. The steps below never contact the Sprites service.

- **Credential not set.** Run `$C api cred-none GET /api/v1/sprites-credential`. The result is HTTP 200 with `data` `{"configured": false, "last4": null, "updated_at": null}`.
- **Create.** Run `$C api recipe-create POST /api/v1/projects/verify-spry/recipes '{"name":"verify-{{branch_slug}}","setup":["echo hi"],"teardown":["echo bye"]}'`. The result is HTTP 201 with `data.project` set to `verify-spry`, `start` and `stop` set to `[]`, and a `data.id`. Export it as `RECIPE_ID`.
- **Duplicate.** Send the same request as `recipe-duplicate`. The result is HTTP 422 with `name: ["has already been taken by another recipe in this project"]`.
- **Recipe validation.** Each of these returns HTTP 422:
  - `$C api recipe-bad-name POST /api/v1/projects/verify-spry/recipes '{"name":"Bad Name"}'` returns `name: ["must form a valid sprite name (lowercase letters, digits, and hyphens, starting with a letter or digit, at most 63 characters)"]`.
  - `$C api recipe-host-step POST /api/v1/projects/verify-spry/recipes '{"name":"x","setup":["echo",{"host":"ls"}]}'` returns `setup[1]: ["host steps are not supported by the API"]`.
  - `$C api recipe-org POST /api/v1/projects/verify-spry/recipes '{"name":"x","org":"acme"}'` returns `org: ["is not supported; the Sprites organization comes from the account's Sprites credential"]`.
  - `$C api recipe-body-project POST /api/v1/projects/verify-spry/recipes '{"name":"x","project":"other"}'` returns `project: ["is not supported; the project comes from the URL"]`.
  - `$C api recipe-placeholder POST /api/v1/projects/verify-spry/recipes '{"name":"x","start":["echo {{foo}}"]}'` returns an error under `start[0]` that names `{{foo}}` and `start`.
- **List and show.** `$C api recipe-list GET /api/v1/projects/verify-spry/recipes` and `$C api recipe-show GET /api/v1/projects/verify-spry/recipes/$RECIPE_ID` both return 200, and the list holds `verify-{{branch_slug}}`. `$C api recipe-missing GET /api/v1/projects/verify-spry/recipes/00000000-0000-0000-0000-000000000000` returns 404 `Not Found`.
- **Update.** Run `$C api recipe-update PUT /api/v1/projects/verify-spry/recipes/$RECIPE_ID '{"name":"verify-{{branch_slug}}","start":["echo up"]}'`. The result is HTTP 200 with `start` set to `["echo up"]`, and `setup` and `teardown` set to `[]`. `$C api recipe-update-noname PUT /api/v1/projects/verify-spry/recipes/$RECIPE_ID '{"start":["x"]}'` returns 422 `name: ["can't be blank"]`, and a re-read shows the recipe unchanged.
- **Run validation.** Each of these returns HTTP 422 and no `errors.detail`:
  - `$C api run-bad-phase POST /api/v1/projects/verify-spry/recipes/$RECIPE_ID/runs '{"phase":"deploy"}'` returns an error under `phase`.
  - `$C api run-no-branch POST /api/v1/projects/verify-spry/recipes/$RECIPE_ID/runs '{"phase":"start"}'` returns `branch: ["is required to expand {{branch_slug}} in the sprite name"]`.
  - `$C api run-bad-branch POST /api/v1/projects/verify-spry/recipes/$RECIPE_ID/runs '{"phase":"start","branch":"-x"}'` returns `branch: ["must be letters, digits, and . _ / + -, starting with a letter or digit"]`.
  - `$C api run-misplaced-flag POST /api/v1/projects/verify-spry/recipes/$RECIPE_ID/runs '{"phase":"start","branch":"x","no_destroy":true}'` returns `no_destroy: ["is only allowed with phase teardown"]`.
- **No credential.** Run `$C api run-no-cred POST /api/v1/projects/verify-spry/recipes/$RECIPE_ID/runs '{"phase":"start","branch":"feat/x"}'` and `$C api dry-run-no-cred POST /api/v1/projects/verify-spry/recipes/$RECIPE_ID/runs '{"phase":"start","branch":"feat/x","dry_run":true}'`. Both return HTTP 422 `A Sprites credential must be configured for this account (PUT /api/v1/sprites-credential) before starting a run`. `$C db "select count(*) from runs" recipes-runs-api/db-runs.txt` shows `0`.
- **Runs list and show.** `$C api recipe-runs-list GET "/api/v1/projects/verify-spry/recipes/$RECIPE_ID/runs?limit=10"` returns 200 `{"data": [], "next_cursor": null}`. `$C api runs-bad-limit GET "/api/v1/projects/verify-spry/recipes/$RECIPE_ID/runs?limit=0"` returns 422 with `limit: ["must be greater than or equal to 1"]`. `$C api runs-bad-cursor GET "/api/v1/projects/verify-spry/recipes/$RECIPE_ID/runs?cursor=nope"` returns 422 with `cursor: ["is invalid"]`. `$C api run-missing GET /api/v1/runs/00000000-0000-0000-0000-000000000000` returns 404 `Not Found`.
- **Set the credential.** Run `$C api cred-blank PUT /api/v1/sprites-credential '{"token":" "}'`. The result is 422 `token: ["can't be blank"]`. Then run `$C api cred-set PUT /api/v1/sprites-credential '{"token":"verify-placeholder-wxyz"}'`. The result is HTTP 200 with `configured` `true`, `last4` `wxyz`, and an `updated_at`. No response contains the token. `$C api cred-short PUT /api/v1/sprites-credential '{"token":"abcd"}'` returns 200 with `last4` `null`. `$C api cred-read GET /api/v1/sprites-credential` shows the same status. `$C db "select last4 from sprites_credentials" recipes-runs-api/db-cred.txt` shows one row.
- **Delete the credential.** Run `$C api cred-delete DELETE /api/v1/sprites-credential` twice (`cred-delete-again` the second time). Both return 204. `GET /api/v1/sprites-credential` then reports `configured` `false`. Never send a run or dry-run request while the placeholder is stored, so it never reaches the Sprites service.
- **Delete the recipe.** Run `$C api recipe-delete DELETE /api/v1/projects/verify-spry/recipes/$RECIPE_ID`, then `$C api recipe-gone GET /api/v1/projects/verify-spry/recipes/$RECIPE_ID`. The delete returns 204 and the read returns 404 `Not Found`.
- **Public key.** With a `pk_` key of Acme Corp exported, `$C api pk-recipe-create POST /api/v1/projects/verify-spry/recipes '{"name":"pk-try"}'`, `$C api pk-run POST /api/v1/projects/verify-spry/recipes/$RECIPE_ID/runs '{"phase":"start","branch":"x"}'` (the key is refused before the recipe is looked up, so the deleted recipe's id works), `$C api pk-cred-set PUT /api/v1/sprites-credential '{"token":"verify-placeholder-wxyz"}'`, and `$C api pk-cred-delete DELETE /api/v1/sprites-credential` each return 403 `Forbidden - insufficient permissions`. `$C api pk-recipe-list GET /api/v1/projects/verify-spry/recipes` and `$C api pk-cred GET /api/v1/sprites-credential` return 200.
- **Member key.** Switch the dashboard to Globex Industries (see [Account dashboard](./account-dashboard.md)), create a private key there, and export it. `$C api member-me GET /api/v1/me` reports `role` `member`. `$C api member-cred-set PUT /api/v1/sprites-credential '{"token":"verify-placeholder-wxyz"}'` and `$C api member-cred-delete DELETE /api/v1/sprites-credential` return 403 `Forbidden - insufficient permissions`. `$C api member-cred GET /api/v1/sprites-credential` returns 200 with `configured` `false`.
- **Proof.** Keep every `api/recipe-*`, `api/run*`, `api/cred-*`, `api/pk-*`, and `api/member-*` file, and the `db` outputs.

## Gotchas

- `recipe-runs-start`, `recipe-runs-dry-run`, `recipe-runs-conflict`, and the 409 branch of `recipes-delete` cannot be driven without a real Sprites token. A dry run looks the sprite up on the Sprites service during the request. A real run is accepted as `queued` (202), then the background worker contacts Sprites and the run ends `succeeded` or `failed`. A conflict needs a run that is still `queued` or `running`. Report these as unreachable, with the 422 no-credential response as the observable refusal. Do not store a placeholder token and then start a run: that sends the placeholder to the real Sprites service, and the outcome depends on that service, not on this app.
- The no-credential check runs after request validation. An invalid `phase` or a missing input returns 422 on that field, not the credential message, even with no credential stored.
- With no runs, `recipe-runs-show` can only be driven to its 404. The `pk_` view that hides step `command` and `output` needs an existing run.
- A recipe whose name uses `{{branch_slug}}` needs `branch` on every run request, including `stop` and `teardown`.
- Recipe names are unique per project, not per account. Another project of the account may reuse a name, and the one-active-run rule applies to the expanded sprite name across all of the account's projects.
- `PUT` on a recipe is a full replacement. Send `name` and every phase you want to keep.
- `$C api` writes an empty `.json` file for a 204 response. The `.status` file is the proof.
- A recipe of another project of the same account, or a recipe id that is not a UUID, returns 404 `Not Found`, as an unknown id does.
- The credential is per account. A key made while the dashboard showed Globex Industries reads and changes Globex's credential, not Acme Corp's. Check `account.name` and `role` with `GET /api/v1/me`.
- Send `content-type: application/json` on writes; `$C api` sets it whenever a body is given. An unparseable content type returns 415.
