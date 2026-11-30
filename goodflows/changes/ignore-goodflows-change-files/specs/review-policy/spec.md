## ADDED Requirements

### Requirement: Goodflows change files are always ignored for evidence and coverage
Refs: D1, D2, D3, D5, D6, D7, D8, G1, A1
The verdict SHALL treat `goodflows/specs/**/*.md` and `goodflows/changes/**/*.md` as part of every project's `evidence.ignore_paths`, whatever the current policy version lists, wherever `evidence.ignore_paths` applies: whether a verify run on an earlier commit counts for the head, whether a diff set names the head, and which changed files the coverage settings consider. A renamed or copied file SHALL be ignored only when its path and its old path each match an ignored glob. A policy MUST NOT be able to remove these globs; they MUST NOT count toward the limit of 100 globs; a policy that also lists them SHALL be accepted. `paths` entries SHALL still match these files. No stored policy version, verdict or merge report SHALL be rewritten. A review packet built after the deploy SHALL leave these files out of an `undriven_feature` item's paths, including for a verdict stored before. Required workflows SHALL still count only runs at the head commit.

#### Scenario: Own list without Markdown
- **WHEN** a project's policy sets `ignore_paths` to `["docs/**"]`, a final clean verify run graded the approved intent digest on `H1`, and the only commit after `H1` at head `H2` changes `goodflows/changes/add-login/change.md`
- **THEN** the run counts for the verdict at `H2`

### Requirement: Policy responses list the built-in ignored paths
Refs: D4, A2
Every policy version object SHALL carry `builtin_ignore_paths`, the globs the server always ignores, including version 0: in `data` of a single-version response and of a write's response, and in each element of `data` when versions are listed. `data.policy` and `data.effective` MUST NOT include them unless the policy itself lists them. The dashboard's review policy page SHALL list the built-in globs with the ignored paths, each marked as built in rather than set by the project.

#### Scenario: Version 0 lists the built-in paths
- **WHEN** a client reads version 0 of a project with no written policy
- **THEN** `data.builtin_ignore_paths` is `["goodflows/specs/**/*.md", "goodflows/changes/**/*.md"]` and `data.effective.evidence.ignore_paths` is `["docs/**", "**/*.md"]`

## MODIFIED Requirements

### Requirement: Policy responses show the effective settings
Refs: D4, A2
A policy version response MUST include under `data` the `version`, `previous_version`, the `policy` as written, the `effective` document with every default filled in, `note`, `written_by` (`user_id`, or null for version 0), `inserted_at`, `active_settings`: the dotted setting names that take effect in this server version, and `builtin_ignore_paths`: the globs the server ignores on top of `effective.evidence.ignore_paths`.

#### Scenario: Version response fields
- **WHEN** an `sk_` client reads version `1`
- **THEN** `data` has `version`, `previous_version`, `policy`, `effective`, `note`, `written_by`, `inserted_at`, `active_settings` and `builtin_ignore_paths`
