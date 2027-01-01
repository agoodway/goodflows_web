---
name: run-ci-goodflows
description: "Use when running GoodFlows checks or reading a goodflows failure in the GoodFlows web app (the Phoenix app in app/)."
---

# Run CI for GoodFlows Web

## What GoodFlows runs

Config: `goodflows.toml` at the repository root. It has no default workflow. `ci` mirrors `mix precommit` (see `app/mix.exs`) and adds two checks of the version the server reports. `performance` runs `benchmarks` (`mix test --only performance`) separately. `tooling` runs the `setup` and `control-goodflows` script tests from the root.

- `[settings]`: `workdir = "app"`, `fail_fast = false`, and `MIX_ENV = "test"`, `CI = "true"` for every job. `parallelism` is unset, so a run uses every logical CPU.
- `[environments.orb]`: `parallelism = 4`.
- `[reporting]`: project `goodflows-web` with `history = true`, so every run uploads its record to the GoodFlows server when `GOODFLOWS_URL` and `GOODFLOWS_API_KEY` are set. The change request flow (`gf-change-build`) relies on that upload for the policy's required `ci` workflow.

Jobs in workflow `ci`, in `depends_on` order:

| Job | Command in the config | Depends on |
|---|---|---|
| `compile` | `mix compile --warnings-as-errors` | none |
| `test` | `mix test --include slow` | `compile` |
| `deps` | `mix deps.unlock --check-unused` | `compile` |
| `format` | `mix format --check-formatted` | `compile` |
| `credo` | `mix credo --strict` | `compile` |
| `doctor` | `mix doctor` | `compile` |
| `sobelow` | `mix sobelow --config` | `compile` |
| `dialyzer` | `mix dialyzer` | `compile` |
| `api-version` | `mix api.version_check` | `compile` |
| `minimum-cli` | `mix minimum_cli.check` | `compile` |

## Scenarios

The map comes from the config and the commands its header comments name; nobody assigned other scenarios.

The binary is `goodflows` on `PATH`. `.agents/setup` installs the latest goodflows release into `/usr/local/bin`; outside an orb, install it as the [goodflows README](https://github.com/agoodway/goodflows#install) says.

| For | Run |
|---|---|
| **Default:** regular checks before finishing a change or shipping a change request | `goodflows run ci` |
| Regular checks in an Amp orb, with the orb's parallelism | `goodflows run ci --env orb` |
| Local benchmarks, credentials optional | `goodflows run performance` |
| Orb setup and verification control scripts | `goodflows run tooling` |
| Only the tests (and `compile`) while iterating | `goodflows run ci --jobs test` |
| Selected jobs, such as format and credo | `goodflows run ci --jobs format,credo` |
| Only the checks of the server version and the minimum CLI | `goodflows run ci --jobs api-version,minimum-cli` |
| Check the config parses, running nothing | `goodflows validate` |

A run's upload records the commit and whether the tree was dirty. A change request only counts a `ci` run from a clean tree at its head, so commit before the run that should satisfy it.

## Performance check

Apply the build rule in the root `AGENTS.md` before pushing, and check every production release except emergency rollback to a previously deployed image. Only `ci` is required by server policy.

1. From the repository root, run `goodflows history list --workflow performance --commit "$(git rev-parse HEAD)" --json` for `goodflows-web`. Check the latest attempt across environments, not the latest success. Check earlier attempts for retries and account for any known newer attempt that did not upload. Never fall back past a failure, cancellation, dirty or partial run. A qualifying pass has no age limit.
2. If there's no attempt for this commit, wait for CI to finish successfully. From a clean checkout run `goodflows run performance --require-reporting` (add `--env orb` in an orb). Keep CI jobs off the machine throughout every run. Check the resulting run ID against history again.
3. Use `goodflows history show RUN_ID --json` to confirm server receipt, exact commit, `source.dirty: false`, `execution.scope: full`, passed workflow and job, and a complete `benchmarks` report. The acknowledgement alone does not prove the timings arrived. With `RUN_ID` set to that ID, read the actual results:

   ```sh
   curl -fsS -H "Authorization: Bearer $GOODFLOWS_API_KEY" \
     "$GOODFLOWS_URL/api/v1/projects/goodflows-web/workflow-runs/$RUN_ID/tests?outcome=passed"
   ```

   Require six distinct passing results with numeric `duration_us`, one each for the 100,000-result read, placements, filters/sorts, editor, fixture push and maximum-size validation. Excluded tests can appear as skipped. Stop and name any missing or unverifiable evidence, including failed uploads. An unreported local pass cannot qualify. Missing evidence is not a benchmark failure.
4. For a benchmark failure or timeout, name the benchmark and investigate before at most one isolated rerun of all six on the unchanged commit using step 2, never `--failed`. Report both outcomes and run IDs even if the rerun qualifies. A verified pass clears the check. After a second failure stop for a user decision; don't restart the retry cycle on that commit.

## Run it locally

From the repository root:

```bash
goodflows run ci
```

| Job | Command in the config | Invocation that runs it |
|---|---|---|
| `compile` | `mix compile --warnings-as-errors` | `goodflows run ci` |
| `test` | `mix test --include slow` | `goodflows run ci` |
| `deps` | `mix deps.unlock --check-unused` | `goodflows run ci` |
| `format` | `mix format --check-formatted` | `goodflows run ci` |
| `credo` | `mix credo --strict` | `goodflows run ci` |
| `doctor` | `mix doctor` | `goodflows run ci` |
| `sobelow` | `mix sobelow --config` | `goodflows run ci` |
| `dialyzer` | `mix dialyzer` | `goodflows run ci` |
| `api-version` | `mix api.version_check` | `goodflows run ci` |
| `minimum-cli` | `mix minimum_cli.check` | `goodflows run ci` |

`test` and `minimum-cli` need the local PostgreSQL on port 5432 that `.agents/setup` and `.agents/resume` start in an orb.

`api-version` compares the OpenAPI document with the one at the merge base with origin's default branch, which it builds in a scratch directory. It needs `origin/HEAD` and that commit, so it fails in a shallow clone that lacks it. When it says the API changed, raise the version in `app/lib/good_flows_web/api_version.ex` as its message says.

`minimum-cli` runs the released CLI named in `app/lib/good_flows_web/minimum_cli_version.ex` against a loopback server with its own database and key. It downloads each release from GitHub once and keeps the verified archive under `app/_build/test/ci/`. It never uses your `GOODFLOWS_URL`, `GOODFLOWS_API_KEY` or `~/.env`. When it fails, the server broke that CLI: fix the server. Raising the minimum is a person's decision.

## Read a failure

- `goodflows last` prints the last run's report again.
- `goodflows run --failed` reruns the jobs that failed and the jobs skipped because a dependency did not pass.

For exit codes, error codes, the `Failures` section, `last`, `run --failed`, detached runs, and the JSON fields, run `goodflows agents`, which prints the guide for the installed goodflows.

## Green

`goodflows run ci` from the repository root passed, using `goodflows` on `PATH`.

## Keeping this skill accurate

When `goodflows.toml` changes, the job table and the scenario map have to match it: job names, commands, `depends_on`, profiles, and the default `goodflows run ci`. When the GoodFlows config changes, run `maintain-ci-skill` to keep this skill accurate. Install it with `goodflows skills install`.
