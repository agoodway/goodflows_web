---
format: goodflows-verification/1
change: ignore-goodflows-change-files
base: 180c7842ba7a896c6af35ca557df53d999b0050a
deltas:
  "review-policy": 910cd7053800d4decbe459e3df517812d6ed476a00d358176d1ee34e59c29ec4
files:
  "app/lib/good_flows/change_requests/grading.ex": 7fd42641f7c7b7350f6202d6f6a967f45cd32d0da09e7026351db8dbad5f0800
  "app/lib/good_flows/change_requests/rules.ex": d8afeed67d13beb2804e35ef91f829bd35e827a9ef6a285ad6221401defe8535
  "app/lib/good_flows/feature_index.ex": 51f4ab878b85aec787fb3fb95f55295b8480772905b7ba9726a5795ab39c90b0
  "app/lib/good_flows/review/packet.ex": b1bb2261efdfb64a3314521f263bd0df268ab8fa6767ebd24d3ebf9424c1f9fd
  "app/lib/good_flows/review_policies.ex": c0ededc618c0a7536996dd29d2f5a1df60bf6e91940bf06dd6bca685a4fa4159
  "app/lib/good_flows/review_policies/document.ex": fee3ce89b782988ec7c48257f43b812aedd9f80323e6a9232b3574f8a2da1826
  "app/lib/good_flows_web/api_spec.ex": c9bc5d6f1e1a91ab8b141f0dd44de0804170d3d0628a4df36c30b710ea5c417a
  "app/lib/good_flows_web/controllers/api/v1/review_policy_json.ex": 1fa44ad37d5d43600e6286aa22b882b088ed17d9ccd3428770a83dcf6959ae2c
  "app/lib/good_flows_web/live/review_policy_live/show.ex": 73843b3b7035d62f7d128790e3122afa60ec73891e869d175ad803d6b1a81fb2
  "app/lib/good_flows_web/schemas/review_policy_version.ex": bba6825102a2169e9c42285651b49a38f20b3cca6f77c6c398fd452d72a2b3ff
  "app/test/good_flows_web/controllers/api/v1/change_request_grading_flow_test.exs": 05037900015eefae9e44bedd6d0493fa4ca8537128e9c5b8bc0e81a02e066470
  "app/test/good_flows_web/controllers/api/v1/review_controller_test.exs": 0f8886fa6cba4ecbb6af58d33400c39ad262d4826bf29c114bb10cd70372844b
  "app/test/good_flows_web/controllers/api/v1/review_policy_controller_test.exs": f9c37bfbae2e2229fdc83bc97f6aacfd007cac8c58a73d9f76bf00c73d493d53
  "app/test/good_flows_web/live/review_policy_live_test.exs": 588027fb18656e6e59056b8bb52e3d372526f6793ef8780d8cce37e9755af914
open:
  - "other capability specs name only evidence.ignore_paths | question | .goodflows/build/ignore-goodflows-change-files/verify-bars-1.md | verify-runs:239, change-requests:773 and feature-index:69 describe ignoring as matching evidence.ignore_paths only; MODIFY them to say 'evidence.ignore_paths or the built-in ignored paths'? | Recommend: no; the review-policy requirement says the built-ins are treated as part of evidence.ignore_paths, which keeps them consistent"
---

# Verification: ignore-goodflows-change-files

- **Spec and drift (verify-specdrift-1):** checked each requirement in the review-policy delta against the code. The built-in globs `goodflows/specs/**/*.md` and `goodflows/changes/**/*.md` reach earlier-run counting, diff-set head naming, coverage mapping and the undriven_feature packet paths. Renames need both paths to match. `paths` matching, the 100-glob limit, stored versions and head-only required workflows are unchanged. `builtin_ignore_paths` is on every policy version object, in the OpenAPI schema and on the dashboard. Found one drift: packet item data for verdicts stored before the deploy (drift-1). Targeted tests: 64 passed.
- **Bars (verify-bars-1):** checked decisions D1–D7, the goals, non-goals and anti-goals, the left_to_builder constraints, and that each Must QA scenario has a test that would catch a wrong implementation. Found test gaps for diff-set head naming (bars-1) and for required workflows staying head-only (bars-2), plus stale module docs (bars-4). Raised one question for a person: other capability specs name only `evidence.ignore_paths` (bars-3, held).
- **QA (verify-qa-1):** ran all four Must scenarios against an isolated running server with a fresh database, through the API and the dashboard, and all four passed. The run folder `.verify/goodflows/20261130T221233Z-180c784/` validated with `goodflows cr validate`.
- **Repair (verify-repair-2):** confirmed that fix round 1 resolved drift-1 (spec sentence and D8), bars-1 and bars-2 (new tests, each proven by a break check) and bars-4 (docs). The repair adds no unstated behavior. Targeted tests: 71 passed. Format and credo were clean.
- **Close:** `goodflows change validate` passed. `goodflows run ci` passed all 8 jobs (compile, test, deps, format, credo, doctor, sobelow, dialyzer).

Not verified: no verifier reported a check as not_verified.
