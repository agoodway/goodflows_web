---
format: goodflows-verification/1
change: carry-answers-across-doc-only-commits
base: 159c8a1e20fb743412e21cef0cb479bc5ef9ce65
deltas:
  "change-request-review": a003a4ddc0a798b1dbdf5abe3425505139e8eadb4c4375efceeead82296bff62
  "review-policy": a2ef125899bfaa90ae5f05f6f609a028ecf3adaf41dbde7ff7542c40274c4158
files:
  "app/lib/good_flows/change_requests.ex": c1a85283a9514339c1fc41ee2d1b174b332156768613efbb368a612361eb556b
  "app/lib/good_flows/review.ex": 05c7a8cf3f0459fcf707d43d2faa19458f0e5ff87062755c49315ce4df044850
  "app/lib/good_flows_web/schemas/project_event.ex": 395d6853d6aded85f0c17045626d70037af8161bba2af286ea7ff0dc81fba407
  "app/lib/good_flows_web/schemas/review_answer.ex": fd7e067efe04a1503c96e17ca3043e085dfeef5678f6b2776bea8b429bb7bc4b
  "app/lib/good_flows_web/schemas/review_policy_document.ex": d995ce2e619114ba526afd023946559841fabf3333a02945ad85eb6c71889224
  "app/lib/good_flows_web/schemas/review_policy_version.ex": 4f93c7d4f2ba5775ff88a43dc029bbaa25da88654e8de0b954e794fab32ed1b3
  "app/test/good_flows_web/controllers/api/v1/review_carry_test.exs": 160b22c7790c8874abc599b02635f47a15925df4910d62fbaf95c48f13e538d8
  "app/test/good_flows_web/controllers/api/v1/review_policy_controller_test.exs": 66301bfb50142ce3862a2e9903de171c9fcc7b285e95f34d665495d9247c9bf2
  "app/test/good_flows_web/controllers/api/v1/review_reapply_test.exs": 6f85b4a20490c22ff99ca922a2a6eab4407f3898e5c632b8a1fe3bda77fbf423
  "app/test/good_flows_web/live/change_request_live_test.exs": 6902de01863fb96f81d4286d497dddbb75b9a5d6c4fd6331419875b9895d2ebb
open: []
---

Spec to code (verify-spec-1). Each clause of the ADDED requirement and the three MODIFIED requirements in `change-request-review` matches the code in `review.ex` and `change_requests.ex`. `recompute/3` passes the same policy to the carry check that it computes the verdict with. The carry, reapply and LiveView tests passed (163 tests), and so did every test that mentions review or carry (1017 tests).

Code to spec (verify-drift-1). Every behavior in the diff has a requirement, with two exceptions. The requirement did not say that a carry needs `previous_head` in `commits` with at least one commit after it (DRIFT-1). Fix round 1 changed the requirement text and added decision D5; the code already refused that case. The review-policy spec did not say that `evidence.ignore_paths` now also decides whether answers carry (DRIFT-2). That requirement was outside the delta, so close round 1 held it as an open question.

Decisions and bars (verify-bars-1). The approved change.md was unchanged at that point, and the code follows D1 through D4. A mutation test of nine variants found three that no test caught: checking only the head commit's files, checking only the first commit's parents, and ignoring `old_path` for review-gated globs. Fix round 1 added five tests to `review_carry_test.exs`, and each mutation now fails at least one of them.

QA (verify-qa-1). The verify-goodflows skill drove all seven scenarios against an isolated instance (run `.verify/goodflows/20261204T095138Z-b09c6cb/`), and all passed. Scenarios 1, 4 and 6 carried with channel `carried` and `carried_from.head` H1. Scenarios 2, 3, 5 and 7 carried nothing.

Review (gs-review-1). Reviewers raised two findings. One is the `evidence.ignore_paths` question. The other is the missing multi-commit tests, which fix round 1 added. Fix round 1 also removed the two comments the review flagged.

The open question (DRIFT-2). tbrewer answered review item Q1 on change request 31 and accepted the recommendation: keep the route and document it. Decision D6 records that answer. A new `review-policy` delta requirement says that `evidence.ignore_paths` and the built-in ignore paths also decide whether review answers carry. The OpenAPI descriptions of `evidence.ignore_paths` in `ReviewPolicyDocument` and `builtin_ignore_paths` in `ReviewPolicyVersion` now say the same. A new test in `review_policy_controller_test.exs` reads both descriptions from `/api/v1/openapi`. It fails without the description change and passes with it. Nothing is open.

Close round 1 ran `goodflows run ci --env orb` on a dirty tree, and all eight jobs passed. Close round 2 ran it again with the D6 changes in the working tree, and all eight jobs passed (test 2m36s, dialyzer 38.7s). That tree was also uncommitted, so neither run counts for a change request.

Not verified:
- The CLI-side wording for D2 lives in another repository, and verify-bars-1 did not check it.
- No second reviewer model checked the gs-review findings, because no second-opinion provider was available. Generic subagents did the review.
- The QA run used a dirty tree at b09c6cb, before D6, so it predicts the verdict but does not count toward it. No QA scenario was rerun for the D6 documentation change.
