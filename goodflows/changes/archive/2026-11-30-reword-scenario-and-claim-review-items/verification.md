---
format: goodflows-verification/1
change: reword-scenario-and-claim-review-items
base: df722042915b698b7d41ef17cd2bc2072d0e75e6
deltas:
  "change-request-dashboard": e41b7ed1f012d43cb53c2c38a0bfa3e42d48f8284f684cf552fe930a660e8187
  "change-request-review": 7b988d0e43f35acffe63f63153e7372dfad94253c5c5e1f39df7858f74da7da4
  "change-requests": 65ed659267e91db8048e63e53ce8eb027b6499216a29336d7f7e863cc1e39e9e
files:
  "app/lib/good_flows/change_requests/rules.ex": f3b25d5afb38d8845e889e254716a3c988c4f33d0db12938909c3ff49c3e1a2b
  "app/lib/good_flows/review.ex": c40e27d8942630b3f83975ab365071dac6c005b30494042912ce1878f6aac0e7
  "app/lib/good_flows/review/packet.ex": 3ce1039222144ad258b081076c4f3727c0350da342fcc358abd9a973e237a4cb
  "app/lib/good_flows_web/live/change_request_live/show.ex": 517a3460a5765a2e33d7d04d1fe385a201c7c23acfc6eb90ec81160a8722b8c5
  "app/lib/good_flows_web/schemas/review_item.ex": 97942a1f155d1e12a197d5b924730d7e20578ae9f1842417a5196dbdb40c8e43
  "app/test/good_flows/change_requests/grading_rules_test.exs": afd16e60427b79da940c7541e10b36563ab40ea3fc34077ed625d5da404270c2
  "app/test/good_flows/change_requests/rules_test.exs": 4a53ce80900e2edd2c39c3d0aab4719ba5f7619822c4ff9e59d907a20c4ca241
  "app/test/good_flows_web/controllers/api/v1/review_controller_test.exs": 406e249cd27ef638d8b0bbf2c5e27e900f7fb7f8ef99c222a22bd41142af713e
  "app/test/good_flows_web/live/change_request_live_test.exs": dc10131c10f09f0c6585c4fbb56c6088be63c5a2e6b07ef818b7e18a3f3d7b03
open: []
---

## What was verified

- **Spec to code (verify-spec-1).** Every ADDED and MODIFIED requirement in the three deltas (change-requests, change-request-dashboard, change-request-review) was traced to code: the reworded `diff_only_set` and `proof_below_minimum` reasons with rule, outcome, subject and item ids unchanged; "Needs an answer" for every unanswered item; the new titles, explanations and answer labels for the diff-only and unproven-claim items; the diff-only subject (version, digest, counts, results only when graded); per-claim proof and legend; the changed-files list read only while open; `version` and `graded` in the item data; and diff-only answers superseded on a new diff version. No rows.
- **Code to spec (verify-drift-1).** Every behavior in the diff maps to a requirement, except one: superseded `diff_only_set` answers also make their open tasks stale (drift-1).
- **Decisions and bars (verify-bars-1).** change.md matched the approved copy; D1–D15 and the goals, non-goals and anti-goals were followed; each Must scenario maps to a test that fails on a wrong build. One gap: the changed-files test seeded only a renamed file, not a copied one (bars-1).
- **QA (verify-qa-1).** All 11 Must scenarios in qa-scenarios.md passed against a running instance through verify-goodflows (run `.verify/goodflows/20261130T105535Z-df72204/`, dirty tree, not uploaded). The run predates fixes 1–3, which changed only tests and requirement text, not app code.
- **Fix 1.** drift-1: the requirement "A new diff set version clears diff-only answers" now says the open tasks of superseded answers become stale, recorded as D16 (by: agent, "Found while building:"). bars-1: the live test now seeds a copied file and asserts its old path; a renamed-only mutation failed it.
- **Re-verify after fix 1 (verify-spec-2, verify-drift-2, verify-bars-2).** Both touched requirements match the code and D16 is recorded correctly. verify-bars-2 found no test for the stale-task clause (bars-2-1).
- **Fix 2.** Added an API test: a `request_change` answer on the diff-only item, then a new diff version, makes its task stale and drops it from the open list; a mutation that skips staling failed it.
- **Re-verify after fix 2 (verify-bars-3).** Mutations confirmed both halves of the requirement are pinned, but a build staling every open task of the change request still passed (bars-3-1).
- **Fix 3.** Extended that test to also answer the unproven-claim item with `request_change` and assert its task stays open; the blanket-stale mutation failed it.
- **Close.** `goodflows change validate` ok (one existing warning: "Item data per kind" has 14 scenarios); `goodflows run ci` passed all 8 jobs (compile, test, deps, format, credo, doctor, sobelow, dialyzer).
