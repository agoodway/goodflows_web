---
format: goodflows-verification/1
change: summarize-pending-and-blocked-reasons
base: 07032bc4c3baec1e9cf949e16f1b6744df96a89f
deltas:
  "change-request-dashboard": d90df34ce5f9d2a87b065336827e336942310f84e02ae9493bdc9fe7a312de61
files:
  ".agents/skills/verify-goodflows/features/change-request-page.md": 760a86579792c55764a8b31b74a572114da6cafa281dc1d8b58b119f3e68656d
  "app/lib/good_flows_web/live/change_request_live/reason_text.ex": bf001cd100143fab1c5ab1ad05b795400718806445c3eca21824e356dc9de66d
  "app/lib/good_flows_web/live/change_request_live/show.ex": 52a2925d456493e083eb32b04f100b6aa634511823718bb64fa760d241cd5d82
  "app/test/good_flows_web/live/change_request_live_test.exs": 15e74b9259739a1bf82a3bb1fd4bc9ea5fa99427cc341c04583ecc550dac8892
open: []
---

# Verification: summarize-pending-and-blocked-reasons

This change was built in one thread on the branch summarize-pending-and-blocked-reasons, change request #8, without `gf-change-build` verifier subagents. The checks below are the ones that ran.

- **Build checks**: `mix precommit` passed on the final tree after merging origin/main at `07032bc`: 2016 tests, 0 failures, credo, doctor, sobelow and dialyzer clean.
- **QA scenarios**: verification run `20261130T140428Z-5d196a3` drove all 4 intent scenarios on a fresh instance at `5d196a3` and passed them, including the open list surviving a live refresh (7 sentences down to 6 after ci passed on the head).
- **ci**: `goodflows run ci` passed all 8 jobs at `5d196a3`.
- **Validate**: `goodflows change validate summarize-pending-and-blocked-reasons` passed.

## Merging main

origin/main gained, after this change was approved, a `Cleared` badge on the needs-review line and a rule that a mergeable merge folds its cleared needs-review reasons into one `Review cleared before merge` line (5bdceae). Both are kept in the new layout; the folded line names item counts in plain words instead of rule names (D10). The merge also took main's removal of `openspec/specs/change-request-dashboard/spec.md`.

## Not verified

- **No spec-to-code, drift or bars verifiers ran.**
- **The unknown-rule fallback** (a rule the page has no wording for shows its stored message) was checked by reading the code, not by a run; tbrewer approved that review item on #8.
