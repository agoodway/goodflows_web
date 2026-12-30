# GoodFlows

GoodFlows is the server behind the `goodflows` CLI. You list a project's checks as jobs in `goodflows.toml`, and `goodflows run ci` runs them in dependency order. The server keeps what those runs produce for each project: workflow runs, test reports, job caches and change requests.

```toml
[[workflows.ci.jobs]]
name = "compile"
command = "mix compile --warnings-as-errors"

[[workflows.ci.jobs]]
name = "test"
command = "mix test"
depends_on = ["compile"]
```

```sh
goodflows run ci
```

## What the server stores

Each account has projects, and each project has its own records.

- Workflow runs. The CLI uploads one record per run, so you can compare the same job across commits.
- Test reports and per-test timings.
- Job caches. The archives live in S3-compatible object storage, scoped to a branch. Clients upload and restore them through presigned URLs.
- Change requests, which replace pull requests on any Git host. A client reports the Git facts and claims for each head commit, and the server computes a verdict from them and the project's review policy. The verdict says whether a person needs to look.
- Reviews. A person sees only the items the review policy flagged at the current head, with the evidence next to each one. An answer that asks for changes becomes a task for the author's agent.
- Verify runs, the record of an agent grading one commit against a set of QA scenarios, with screenshots and other artifacts.
- Merge leases. Each target branch has one merge slot. The server never merges. A client holds the lease while it merges on its Git host.
- Deployments, releases, project event webhooks and public project pages.

Clients reach the server through the JSON API under `/api/v1`, documented at `/api/v1/docs`, and through an MCP endpoint for agents at `/accounts/:account_slug/mcp`.

## Run it locally

You need Elixir 1.17 or later and PostgreSQL. The Phoenix app lives in [app/](app/).

```sh
cd app
mix setup
mix phx.server
```

`mix setup` installs dependencies, creates and migrates the database, seeds it and builds the assets. The server listens on [localhost:7654](http://localhost:7654). Sign in as `user@example.com` with the password `password1234password1234`, which the seeds create.

To run production with Docker, see [app/README.md](app/README.md). It lists the required environment variables and the migration step.

## Checks

`goodflows run ci` from the repository root is the only CI. It runs the jobs in [goodflows.toml](goodflows.toml): compile, tests, unused dependencies, formatting, Credo, Doctor, Sobelow, Dialyzer, and checks on the API version and the minimum CLI version the server reports. To run only the tests and the jobs they depend on:

```sh
goodflows run ci --jobs test
```

Inside `app/`, `mix precommit` runs the same checks in one process.

## Repository layout

| Path | Contents |
| --- | --- |
| [app/](app/) | The Phoenix app: web UI, JSON API and MCP server |
| [goodflows/specs/](goodflows/specs/) | One spec per capability, describing how the server behaves |
| [goodflows/changes/](goodflows/changes/) | Planned and archived changes to those specs |
| [goodflows/review-policy.toml](goodflows/review-policy.toml) | The review policy this repository's own change requests use |
| [DESIGN.md](DESIGN.md) | The visual design system. Read it before changing the UI |
| [scripts/](scripts/) | End-to-end smoke tests for the CLI and the remote cache |

## License

GoodFlows is released under the [MIT License](LICENSE).
