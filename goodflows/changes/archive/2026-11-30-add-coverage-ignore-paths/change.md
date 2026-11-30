---
format: goodflows-change/1
id: add-coverage-ignore-paths
status: archived
size: small
door: one_way
capabilities: [review-policy]
depends_on: []
goals:
  - {id: G1, text: "A project can keep files that belong to no feature, such as app config, out of the 'No feature for changed files' review items without turning coverage off"}
non_goals:
  - {id: N1, text: "Changing the goodflows CLI's review-policy/1 schema help; it lives in the CLI repository"}
  - {id: N2, text: "Changing which files evidence.ignore_paths leaves out of evidence or coverage"}
anti_goals:
  - {id: A1, text: "A file hidden from coverage also escaping CI evidence, so a commit that changes only that file passes without a fresh run"}
decisions:
  - id: D1
    question: What is the setting called?
    answer: "coverage.ignore_paths in the review-policy/1 document"
    by: user
    why: "Accepted recommendation: the user asked for 'a coverage.ignore_paths setting'. It sits beside unmapped_areas and undriven_features and mirrors evidence.ignore_paths."
    rejected: [coverage.unmapped_ignore_paths]
  - id: D2
    question: Does coverage.ignore_paths change run counting or evidence?
    answer: "No. Only the feature mapping reads it; run counting and diff set revision matching keep using evidence.ignore_paths alone, and paths and size still count the files"
    by: user
    why: "Accepted recommendation; a single list would allow A1."
    rejected: [one ignore list for both]
  - id: D3
    question: How does coverage.ignore_paths combine with evidence.ignore_paths in the mapping?
    answer: "Additively. A file is left out of the mapping when its path and, for a rename or copy, its old_path each match a glob in either list"
    by: agent
    why: "Files left out of evidence are already left out of coverage today; keeping that means a project only lists the extra files. The rename rule is the existing one, applied to the union."
    rejected: [coverage.ignore_paths replaces evidence.ignore_paths for mapping]
  - id: D4
    question: What are the default and the limits?
    answer: "Default []; at most 100 globs under the same glob rules as evidence.ignore_paths; an invalid value is refused with 422 on that key"
    by: agent
    why: "An empty default leaves every existing policy grading as before; the limits match the sibling list so one rule covers both."
    rejected: []
  - id: D5
    question: Does an undriven_feature review item still list a left-out file among the feature's changed paths?
    answer: "No. The paths an undriven_feature item shows leave out every file the mapping leaves out, under the same rule"
    by: agent
    why: "Otherwise the item tells the reviewer a file makes the feature undriven while the verdict says that file maps to nothing. Today the item rebuilds its paths from every diff file, so evidence.ignore_paths already has this mismatch; fixing both lists together keeps one rule."
    rejected: [leave the item's paths as every matching diff file]
left_to_builder:
  - How the policy page and the OpenAPI schema describe the setting, as long as both say it leaves files out of coverage only
  - The wording of validation errors, with the bar that each names the key at fault and what is wrong with it
  - How the openspec review-policy and feature-index specs are brought in line, as long as neither contradicts this change's requirements
  - How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test
---

## Why

The change request page lists `app/config/config.exs` and `app/config/runtime.exs` under "No feature for changed files" on every change that touches them. No feature should own config files, so each change request needs a person to approve them. The only way to hide them today is `evidence.ignore_paths`, which also lets a commit that changes only those files reuse an older CI run. For files that change runtime behavior that is the wrong trade. The user wants a way to leave files out of coverage alone.

## Context

`FeatureIndex.map_files/3` drops files matching `evidence.ignore_paths` before mapping files to features, and `Grading.counts?` uses the same globs to decide whether a run on an earlier commit still counts at the head. The policy compiles those globs once (`ReviewPolicies.compile/2`) and the verdict rules pass them to both.

The durable review-policy and feature-index specs still live in `openspec/specs/`, and `goodflows/specs/` has no `review-policy` capability yet. This change adds its requirements to a new `review-policy` capability under `goodflows/specs/`.

## Approaches

1. **Add `coverage.ignore_paths`** (picked; D1, D2).
2. **Set `coverage.unmapped_areas = "ignore"`.** Turns off unmapped-file review for every file, so new code that no feature covers would go unnoticed.
3. **Map config to an existing feature.** Keeps the policy unchanged, but no feature verifies config, so the mapping would claim coverage that doesn't exist.
