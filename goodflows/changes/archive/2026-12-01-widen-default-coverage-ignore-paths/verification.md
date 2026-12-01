---
format: goodflows-verification/1
change: widen-default-coverage-ignore-paths
base: dae51340666ace3e8bec2d636ba695a42be4846a
deltas:
  "review-policy": b6688db0caaa688d3209a7627987adf3265dd19b8bcd065a6d81d9b797f45314
files:
  "app/lib/good_flows/review_policies/document.ex": e4306d52443d91a3c74af0f0ec749169a21ba5a571dd800584794bbea60d525d
  "app/lib/good_flows_web/schemas/review_policy_document.ex": c8c952969a2166af895f006b62e655fd5678eaf05238bc7d7bf9a70eff5a3bb1
  "app/test/good_flows_web/controllers/api/v1/change_request_grading_flow_test.exs": 4918ec5645e3c27ec96fd31f772814de3ba046a858d5803d25e658a45a35b16f
  "app/test/good_flows_web/controllers/api/v1/review_policy_controller_test.exs": 9f898954b265ff68afe3260c24e3cd121a32b66db1a62fba308372a321035629
open: []
---

Verified against the branch on top of main dae5134.

- Spec to code, drift and bars (verify-1): both MODIFIED requirements are built; the version 0 default is exactly D1's nine globs, an omitted key takes it, an explicit list replaces it, and nothing is recomputed at deploy (D4). Mutations (a glob dropped, explicit list merged, omitted key giving []) each fail a test. Drift: the verify-goodflows review-policy feature file still expected [] at version 0; it is updated through gs-maintain-verification-skill when the change ships. Suggestion not taken: no end-to-end test of D5 (a feature-mapped config file still left out).
- QA (verify-qa-1): all three scenarios passed against a local server on the uncommitted tree; the run was not uploaded.
- Close: goodflows run ci passed all 8 jobs. No check was reported not_verified.
