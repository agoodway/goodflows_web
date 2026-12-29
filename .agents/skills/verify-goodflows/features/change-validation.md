---
paths:
  - "app/lib/good_flows/specs_snapshots.ex"
  - "app/lib/good_flows/specs_snapshots/**"
  - "app/lib/good_flows/application.ex"
  - "app/lib/good_flows_web/controllers/api/v1/specs_snapshot_*.ex"
  - "app/lib/good_flows_web/schemas/specs_snapshot_*.ex"
  - "app/lib/good_flows/stored_changes/validator.ex"
  - "app/lib/good_flows/stored_changes/validation.ex"
  - "app/lib/good_flows/stored_changes/validation_slots.ex"
  - "app/priv/repo/migrations/*_create_specs_snapshots.exs"
  - "app/priv/repo/migrations/*_add_validation_to_stored_changes.exs"
  - "app/test/good_flows/specs_snapshots_test.exs"
  - "app/test/good_flows/stored_changes/**"
  - "app/test/good_flows_web/controllers/api/v1/specs_snapshot_controller_test.exs"
  - "app/test/good_flows_web/controllers/api/v1/stored_change_validation*_test.exs"
  - "app/test/support/change_validation_fixture.ex"
  - "app/test/support/fixtures/change_validation/**"
  - ".agents/skills/verify-goodflows/features/change-validation.md"
  - ".agents/skills/verify-goodflows/scripts/change-validation-bodies"
  - "goodflows/specs/specs-snapshots/**"
  - "goodflows/changes/add-server-change-validation/**"
  - "goodflows/changes/archive/*-add-server-change-validation/**"
---

# Change validation

An API client uploads a project's specs snapshot (every `goodflows/specs/**/spec.md` at a commit, plus the ids of archived changes), and the server checks every stored change version against goodflows' change rules with it. Each push stores the result with the version without ever being refused for it; the move to `ready_for_human`, the approving move and an archive push check the latest version again and refuse an invalid one with `409` `change_invalid`. A client can also validate files without storing them, and the dashboard shows each change's validity and the errors of each version.

## Sub-features

- `specs-upload` makes `PUT /api/v1/projects/<slug>/specs` with exactly `commit`, `files` and `archived` the current snapshot (`201` with the commit and file count), answers an identical upload `200` with `unchanged` true and no event, and `GET …/specs` returns the current snapshot byte for byte, or `404` when there is none. A `pk_` key gets `403` on both.
- `specs-limits` refuses a path outside `goodflows/specs/<capability>/spec.md`, an extra key, a bad `commit`, a file without `## Requirements`, a bad `archived` id, more than 500 files or a file over 8 MiB with `422`, and a body over 16 MiB with `413`, leaving the current snapshot as it was.
- `validation-push` stores each pushed version's `validation` (`valid`, `errors`, `warnings` of `{path, message}`, `errors_total`, `warnings_total`, `specs_commit`, `validated_at`) and answers the push `201` whether or not it is valid; `GET …/changes/<id>` and `…/versions/<n>` return it, the list rows and versions list carry `valid`, and `change_pushed` events carry `valid`.
- `validation-no-specs` gives a change that reads specs, in a project with no snapshot, one error with `path` null saying to upload the project's specs.
- `validation-gates` re-checks the latest version on the move from `backlog` to `ready_for_human`, the approving move and an archive push: an invalid result is `409` with `errors.error` `change_invalid` and `errors.validation`, changes no state, and replaces the stored result on a move. Withdrawing to `ready_for_human` is never refused for validity. A new snapshot changes no stored result until the next gate.
- `validation-dry-run` validates the files of `POST …/changes/validate` (exactly `files`, optional `artifacts`) as a push of that id would be (`200`), storing nothing and recording no event, for a change that exists or not and for an abandoned one; a bad path or extra key is `422`, a `pk_` key `403`.
- `validation-dashboard` shows each list row's validity (`#change-validity-<id>`: Valid, Invalid or Not validated), and on the detail page the version's validity and error count beside the title (`#change-validity`), its snapshot commit under Source and status (`#change-specs-commit`) and the Validation panel (`#validation-panel`, open at first when the version has errors and closed otherwise, `#validation-summary` counting both) listing errors (`#validation-errors`) and warnings (`#validation-warnings`) as escaped text, `No single file` for a null path, and `#not-validated` for a version stored before validation.

## How to get to it (user POV)

- `PUT $GF_URL/api/v1/projects/<slug>/specs` and `GET …/specs`.
- A push to `POST …/changes/<id>/versions`, a move to `POST …/changes/<id>/state`, and `POST …/changes/validate`.
- `goodflows` CLI releases that upload specs and validate changes against the server call the same routes.
- In the dashboard, `/dashboard/accounts/acme-corp/projects/<slug>/changes` and a change's detail page.
- Swagger UI at `$GF_URL/api/v1/docs`, under `Specs` and `Stored changes`.

## Driving it with control-goodflows

Preconditions:

- Baseline state, with the run's `verify-cli` key exported as `GF_API_KEY` and a project made with it: `$C api cv-project POST /api/v1/projects '{"slug":"verify-cv"}'` returns 201. `P=/api/v1/projects/verify-cv`.
- Request bodies written by `B="$GF_RUN_DIR/cv-bodies"; .agents/skills/verify-goodflows/scripts/change-validation-bodies "$B"`. They come from the committed fixture of the repository's specs and the `add-change-states` change at commit `5b5e2a6`: `specs.json`, `specs-missing.json` (lacking the requirement named in `missing-requirement.txt`), `push-good-one.json`, `push-bad-one.json`, `push-html-err.json` and `validate-bad-one.json`. Bodies this large go to `$C api` as `@<file>`.

- **No snapshot yet.** `$C api cv-specs-none GET $P/specs`: 404. Create `good-one` (`$C api cv-create-good POST $P/changes '{"id":"good-one","title":"Good"}'`) and push it with `$C api cv-push-nospecs POST $P/changes/good-one/versions @"$B/push-good-one.json"`: 201 with `validation.valid` false and one error with `path` null about uploading the project's specs.
- **Upload.** `$C api cv-specs-put PUT $P/specs @"$B/specs.json"`: 201 with `commit` `5b5e2a6` and 26 files. Send it again: 200 with `unchanged` true. `$C api cv-specs-get GET $P/specs` returns the same files.
- **Limits.** Edit a copy of `specs.json` with `jq` for each refusal (a path `goodflows/specs/Bad/spec.md`, a key `branch`, `commit` `xyz`, `archived` `["Bad_Id"]`): 422 naming the field each time, and `GET …/specs` still returns the first upload.
- **Valid and invalid pushes.** Push `good-one` again with `base_version` 1 after changing one line (`jq '.base_version=1 | .files["change.md"] += "\n"'`): 201 with `validation.valid` true, `specs_commit` `5b5e2a6`, and a warning with `path` null. Create `bad-one` and push `push-bad-one.json`: 201, version 1, `validation.valid` false with an error on `specs/stored-changes/spec.md` naming `No such requirement`. `GET $P/changes?state=backlog` shows `valid` true and false on the two rows.
- **Gates.** Move `bad-one` with `{"to":"ready_for_human"}`: 409 with `errors.error` `change_invalid`, state still `backlog`. Move `good-one` the same way: 200. Upload `specs-missing.json`: `GET $P/changes/good-one` still has `valid` true. Move `good-one` with `{"to":"ready_for_agent","version":2}` using a key the approver policy allows: 409 `change_invalid` naming the requirement in `missing-requirement.txt`, and the stored `validation` is now invalid. Upload `specs.json` again and repeat the move: 200 with `approved_version` 2.
- **Dry run.** `$C api cv-validate POST $P/changes/validate @"$B/validate-bad-one.json"`: 200 with `valid` false and the same errors; `$C api cv-versions GET $P/changes/bad-one/versions` still lists one version, and the event feed gains nothing. The same body with `"source":{}` added is 422.
- **Events.** `$C api cv-events GET $P/events` holds `specs_uploaded` events with `data` `commit` and `files` (none for the unchanged upload), and `change_pushed` events whose `data.valid` matches each push.
- **Dashboard.** Create `html-err` and push `push-html-err.json`. `$C login`, open `/dashboard/accounts/acme-corp/projects/verify-cv/changes?state=all`: `$C browser get text '#change-validity-good-one'` reads `VALID`, and `#change-validity-bad-one` and `#change-validity-html-err` read `INVALID`. Open `html-err`: `#change-validity` reads `INVALID`, `#change-specs-commit` shows `5b5e2a6`, and `#validation-errors` holds an entry at `specs/stored-changes/spec.md` whose text shows `<b>gone</b>` literally; `$C browser eval 'document.querySelectorAll("#validation-errors b").length'` is `0`.
- **Proof.** Keep the `api/cv-*` files, the event feed read, the dashboard screenshots and an ARIA snapshot of `#validation-panel`.

## Gotchas

- The validity badges are uppercased by CSS, so `get text` and the ARIA snapshot both read `VALID`, `INVALID` and `NOT VALIDATED`.
- An error in a spec delta keeps that delta from applying, so the version also gets `covers` errors for every requirement the delta ADDs. Check for the error you expect; don't expect it alone.
- The event feed answers a page at a time; read `next_cursor` before counting events, or count them with `$C db`.
- A push is never refused for its validity; only the gates and an archive push are. Read `validation` from the push answer, not its status.
- A new snapshot leaves every stored result as it was. To see a version checked against it, make a gate move.
- The fixture specs and change hold about 580 KB and 80 KB of text, over the 128 KiB a single shell argument may hold. Pass bodies as `@<file>`, never as `"$(cat file)"`.
- `PUT /specs` names the capability by its directory: a path must be `goodflows/specs/<capability>/spec.md` with lowercase segments.
- The approving move follows the project's `scenarios.approver` policy; under `other_member` use the other member's key, as in [Stored changes API](./stored-changes-api.md).
- `#not-validated` appears only for versions stored before validation existed. Reaching it needs the upgrade launch (`launch --at <merge base>`, then `launch --on-db`) from [Upgrade a database](../SKILL.md#upgrade-a-database).
