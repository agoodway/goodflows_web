---
format: goodflows-change/1
id: widen-default-coverage-ignore-paths
status: archived
size: small
door: one_way
capabilities: [review-policy]
depends_on: [ignore-goodflows-change-files]
goals:
  - {id: G1, text: "A project that turns on coverage.unmapped_areas without listing coverage.ignore_paths does not get review items for documentation, plain config files or goodflows change plans"}
non_goals:
  - {id: N1, text: "Changing evidence.ignore_paths or its default"}
  - {id: N2, text: "Changing the goodflows CLI's review-policy/1 schema template; it lives in the CLI repository"}
anti_goals:
  - {id: A1, text: "Source code a project's features verify silently dropped from coverage by the default"}
decisions:
  - id: D1
    question: Which globs does version 0's coverage.ignore_paths hold?
    answer: "[\"**/*.md\", \"**/*.txt\", \"**/*.toml\", \"**/*.yaml\", \"**/*.yml\", \"**/*.ini\", \"**/*.cfg\", \"**/*.conf\", \"goodflows/changes/**\"]"
    by: user
    why: "The user asked for Markdown, TOML, YAML and text files, other config file extensions, and the goodflows/changes directory. The agent filled in the other config extensions (.yml, .ini, .cfg, .conf) and the user accepted the list."
    rejected: ["[] (today's default)"]
  - id: D2
    question: Is .json one of the default config extensions?
    answer: "No"
    by: agent
    why: "JSON is often test fixtures and API payloads that a feature does verify, so ignoring it by default would risk A1. A project can still list it."
    rejected: ["include **/*.json"]
  - id: D3
    question: Does a stored policy version that omits coverage.ignore_paths pick up the new default?
    answer: "Yes. Its effective value is version 0's value, as for every omitted key; no stored version is rewritten"
    by: agent
    why: "Every omitted key already takes its version 0 value in the effective document; a special case for this one key would make the effective document depend on when a version was written."
    rejected: ["freeze the old [] default for versions written before this change"]
  - id: D4
    question: When do verdicts already stored pick up the new default?
    answer: "At each change request's next recompute. Nothing is recomputed at deploy, and stored verdicts and merge reports keep their reasons."
    by: agent
    why: "Matches how other verdict rule changes land, including ignore-goodflows-change-files D6."
    rejected: ["recompute every open change request at deploy"]
  - id: D5
    question: Does the default also hide YAML, TOML, text and config files that a feature's own globs map?
    answer: "Yes. Like any coverage.ignore_paths glob, the default leaves matching files out of the mapping before features are matched. A project whose features verify such files sets its own coverage.ignore_paths."
    by: user
    why: "Accepted recommendation: one meaning for the setting; the loss for projects with features that verify config files is an accepted risk, narrower than A1."
    rejected: ["the default hides only files that no feature matches"]
left_to_builder:
  - How the OpenAPI schema and policy page describe the default, as long as neither says it is []
  - How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test
---

## Why

A project that sets `coverage.unmapped_areas = "needs_review"` today must also list `coverage.ignore_paths` itself, or every change to a YAML, TOML, text or config file, or to non-Markdown files under `goodflows/changes/`, becomes a "No feature for changed files" review item that a person approves by hand. Markdown has the same cost when a project's own `evidence.ignore_paths` drops `**/*.md`. These files belong to no feature in almost every project.

## Context

`coverage.ignore_paths` (change `add-coverage-ignore-paths`) defaults to `[]`. Version 0 keeps `unmapped_areas` and `undriven_features` at `ignore`, so a project with no policy keeps its verdict reasons and state; with a synced feature index, its verdict's coverage view stops listing the newly ignored files. The feature mapping drops a file that matches either `evidence.ignore_paths` or `coverage.ignore_paths`.

This change lands after `ignore-goodflows-change-files`, whose acceptance scenarios assume version 0's `coverage.ignore_paths` is `[]`; building on top of it keeps those scenarios meaningful when they run.

## Approaches

1. **Widen the version 0 default** (picked; D1, D3).
2. **Leave the default at `[]` and document a suggested list.** No behavior change, but every project repeats the same list.
3. **Add the extensions to `evidence.ignore_paths` instead.** Would let these files skip CI, which the goodflows-web policy already avoids for tests that read Markdown.
