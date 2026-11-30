---
format: goodflows-change/1
id: ignore-goodflows-change-files
status: approved
size: small
door: two_way
capabilities: [review-policy]
depends_on: []
goals:
  - {id: G1, text: "Writing, revising or archiving a goodflows change never makes earlier verify runs stop counting or raises unmapped-file review items, in every project, without the project setting anything in its review policy"}
non_goals:
  - {id: N5, text: "Letting a required workflow run on an earlier commit count for the head; required workflows still count only on the head commit"}
  - {id: N1, text: "Changing how a project's own evidence.ignore_paths replaces the default list"}
  - {id: N2, text: "Changing the default policy (version 0) or any stored policy version"}
  - {id: N4, text: "Changing the goodflows CLI or the gf-setup skill; the released CLI passes the new field through in JSON and leaves it out of its TOML output, a follow-up in agoodway/goodflows"}
  - {id: N3, text: "Ignoring goodflows files other than Markdown under goodflows/specs and goodflows/changes, such as goodflows.toml or goodflows/review-policy.toml"}
anti_goals:
  - {id: A1, text: "A run counting for a head whose later commits changed code a test could read"}
  - {id: A2, text: "A reviewer unable to tell why a commit did not make earlier runs stale"}
decisions:
  - id: D1
    question: Which paths does the server always ignore?
    answer: "goodflows/specs/**/*.md and goodflows/changes/**/*.md, which covers change.md, the spec deltas, qa-scenarios.md, verification.md and the archive. A renamed or copied file is ignored only when both its path and its old path match, as for policy globs today."
    by: agent
    why: "The goodflows CLI writes changes and durable specs only at these fixed paths, all Markdown. Narrowing to .md keeps any fixture a test might keep under goodflows/ counted (A1), the reason this project's policy narrowed openspec/** to .md and .yaml."
    rejected: ["goodflows/**", "also goodflows/review-policy.toml and goodflows.toml"]
  - id: D2
    question: Where do the built-in paths apply?
    answer: "Everywhere a policy's evidence.ignore_paths applies today: whether a verify run on an earlier commit counts for the head, whether a diff set names the head, and which changed files coverage.unmapped_areas and coverage.undriven_features look at."
    by: agent
    why: "One list with one meaning is easier to reason about than a second rule with its own reach; spec files raising unmapped-file review items is the same cost as stale runs."
    rejected: ["evidence only, leaving coverage to count them"]
  - id: D3
    question: Can a project turn the built-in paths off?
    answer: "No. A policy cannot remove them, they do not count toward the 100-glob limit of evidence.ignore_paths, and a policy that also lists them is accepted."
    by: agent
    why: "No known project's tests read these files, and an opt-out adds a policy key every client must learn. It can be added later as an additive key if a project needs one."
    rejected: ["a new evidence key to opt out", "count them toward the 100-glob limit"]
  - id: D4
    question: How do API clients and the dashboard see the built-in paths?
    answer: "Each policy version response gains data.builtin_ignore_paths, the built-in globs. data.policy and data.effective stay exactly as today. The dashboard's policy page lists the built-in globs next to the ignored paths, marked as built in."
    by: agent
    why: "Putting them into effective would make effective differ from 'the policy with every default filled in' and could make a client write them back into a policy. A separate field is additive (A2)."
    rejected: ["merge them into data.effective.evidence.ignore_paths", "show them nowhere"]
  - id: D5
    question: Do sensitive path rules still apply to these files?
    answer: "Yes. The built-in paths only affect evidence and coverage; a paths entry whose glob matches goodflows files still raises its outcome."
    by: agent
    why: "A project that marks goodflows/** as needing a person meant it; ignore_paths has never affected paths matches."
    rejected: []
  - id: D6
    question: What happens to verdicts and policy versions already stored?
    answer: "Nothing is rewritten and no policy version is created. Each verdict computed after the deploy applies the built-in paths; verdicts and merge reports stored before keep their reasons."
    by: agent
    why: "Matches how other verdict rule changes land: they take effect at the next recompute."
    rejected: ["recompute every open change request at deploy"]
  - id: D7
    question: Should a required workflow run (such as ci) on an earlier commit also count when every later commit changes only ignored files?
    answer: "No. This change covers verify runs and coverage only; required workflows keep counting only on the head commit."
    by: user
    why: "Accepted recommendation: counting earlier CI runs reverses an existing rule and would reach every project's whole ignore list, not just goodflows files; it can be planned as its own change."
    rejected: ["also count earlier required-workflow runs in this change"]
  - id: D8
    question: Does a review packet for a verdict stored before the deploy apply the built-in paths to an undriven_feature item's paths?
    answer: "Yes. Packets are built when read, so a packet built after the deploy leaves goodflows change and spec Markdown files out of an undriven_feature item's paths, including for a verdict stored before. The stored verdict and its reasons are not rewritten."
    by: agent
    why: "Found while building: the packet reads the verdict's stored policy version and adds the current built-in globs, the same list the verdict now uses, and no requirement said what an older verdict's packet shows. Keeping the stored policy's own list out of the built-ins would need a second ignore list for packets only."
    rejected: ["keep goodflows Markdown files in packets of verdicts stored before the deploy"]
left_to_builder:
  - "Where the built-in globs are defined and how they join the compiled ignore list, as long as policy versions, data.policy and data.effective do not change."
  - "Layout and wording of the built-in globs on the policy page, as long as each is shown and marked as built in rather than set by the project."
  - "Wording of errors a person reads, with the bar that each error names the input or state at fault and what to do next."
  - "How each requirement is tested, with the bar that breaking the behavior of any Must scenario fails an automated test."
---

## Why

A commit that changes only files matching `evidence.ignore_paths` leaves earlier CI and verify runs counting for a change request. The default list, `docs/**` and `**/*.md`, covers every file a goodflows change writes. But a project's own `ignore_paths` replaces the default list, and a project that drops `**/*.md` (as goodflows-web did, because a test reads a Markdown fixture) then has earlier verify runs go stale each time a change is written, revised or archived, and each spec edit can raise unmapped-file review items. Required workflows such as ci count only on the head commit, so this change does not remove a CI rerun. tbrewer wants this fixed once in the server, so no project has to add globs to its policy.

## Context

`GoodFlows.ReviewPolicies.compile/2` compiles `effective["evidence"]["ignore_paths"]` into the `ignore` regexes. `GoodFlows.ChangeRequests.Grading` uses them to decide whether a run on an earlier commit counts and whether a diff set names the head, and `GoodFlows.ChangeRequests.Rules` passes them to `GoodFlows.FeatureIndex.map_files/3` for coverage. A renamed or copied file is ignored only when its path and old path both match. The default document's list is `["docs/**", "**/*.md"]`, and a written list replaces it. Policy version responses carry `policy` as written and `effective` with defaults filled in; the dashboard's policy page lists the ignored paths as "Paths left out of evidence and coverage". In this repository, no test reads files under `goodflows/`; the only code naming those paths is the stored-changes feature, which handles them as strings.

## Approaches

1. The server adds fixed goodflows globs to every project's ignore list. Picked: one change in one place, no project acts, and the written policy keeps its meaning.
2. Add the globs to the default list. Rejected: projects that set their own list never see the default.
3. Make a project's list add to the default instead of replacing it. Rejected: it silently changes verdicts for every project that dropped a default glob on purpose.
