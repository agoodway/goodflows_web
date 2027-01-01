<!-- goodflows:formats -->
## File formats

This project lands work through goodflows. Before writing a scenario set, a verify run's run.md, a change
request's claims file, a feature file, or a review policy, run `goodflows schema show <format>` and follow it instead of a
skill's default format:

- Scenario sets: `qa-scenarios/2` (`--source intent` or `--source diff`)
- Verify run notes: `verify-run-notes/1`
- Change request claims: `change-claims/2`
- Feature files: `feature-file/1`
- Review policy (TOML): `review-policy/1`

After writing, run the validator the schema names and fix every error it lists.
<!-- /goodflows:formats -->

## Verification drivers

Drive verification runs on the first of these models the harness reaches:

1. DeepSeek V4.1 Flash, max effort.
2. GPT-6 Luna, high effort.
3. Gemini 4 Neon, low effort.

## CI

- No GitHub Actions or other hosted CI: `goodflows run ci` from the repo root is the only CI, so run it before pushing and don't subscribe to or wait on GitHub checks. See `.agents/skills/run-ci-goodflows`.
- Before shipping a build, apply the performance check in `.agents/skills/run-ci-goodflows/SKILL.md` after CI if the change could affect run-test reads, change placement, filtering, sorting, editor preview/validation/save, change pushes or validation. Include queries, indexes, shared dependencies, the benchmarks themselves and uncertain impact. Unrelated builds need no benchmark run.
- Stop shipment without a qualifying pass unless the user explicitly exempts this build. An exemption never covers production deployment.
