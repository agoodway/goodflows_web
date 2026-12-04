---
format: goodflows-verification/1
change: add-change-approved-intent-sets
base: 159c8a1e20fb743412e21cef0cb479bc5ef9ce65
deltas:
  "change-request-dashboard": 1efb3f3b016633064fe4b9b710e3344311771441a8aee51e850fa9232e700387
  "project-events": 744267ac139e6f02e679c7dfa014e3f769cee45f5a3fee2a3ebf03b5c920a9da
  "qa-scenario-sets": 11282e1ff661c4aab7ecc5af273efaf27a6e4dd197641ef5eab0df1b260df266
files:
  "app/lib/good_flows/project_events/event.ex": 7c680cd5121c22c40c23cbfd128c01a4e23f97b2378ffc2a7238baccb67725e2
  "app/lib/good_flows/scenario_sets.ex": 42256871d9c60f51648e3f7a41d51f723b9c21d3db1a99923c212cb69f257891
  "app/lib/good_flows/scenario_sets/decision.ex": 192565bd751d005b08d46d284f0899769fc202c399ec23c37cc153738b479a47
  "app/lib/good_flows/scenario_sets/document.ex": 108aabbedd4eed8ab19481080f55263e937ef1af1a7c9d3720f328f1d2db2616
  "app/lib/good_flows_web/controllers/api/v1/scenario_set_controller.ex": f5b0b16cc75dd36a7703597d65a1802f2ea88fa08fd630562126368929170ebd
  "app/lib/good_flows_web/controllers/api/v1/scenario_set_json.ex": d700c7258e79d9f63b6466543a280b2d3fbe5fdc7c37e1b0f8187c8d7136aea8
  "app/lib/good_flows_web/live/change_request_live/show.ex": 269396654ec184b2120ecfbc401a89328a866d59855e92fe16dd3356dd6b2a64
  "app/lib/good_flows_web/schemas/project_event.ex": 22cb0bb1f0307146823c5b2e2a1618c064282d00c2983b729920e526b24661b3
  "app/lib/good_flows_web/schemas/scenario_set_decision.ex": 2521282eb05352e8fb401eeaf4f2331210848388ad30bd00784b39b7a62878ee
  "app/lib/good_flows_web/schemas/scenario_set_upload_request.ex": b8bfce1eaab9585e1fa70ace3eeb142f00d9141f0b43475b422210f065e72a24
  "app/lib/good_flows_web/schemas/scenario_set_version.ex": 58edee8284ea950e9a81e883765abd018fdb4dcada99599b24a60030efbb338a
  "app/priv/repo/migrations/20261204101606_add_change_link_to_scenario_set_decisions.exs": 5a50724d1460d36b0f7f9a83de1810233c3538543126e0981956c7bd10567d96
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": 3ad3c12debc02dcb36c9ba847b1e86d60055e2a4549e091c35a32892b4e4dae6
  "app/test/good_flows_web/controllers/api/v1/scenario_set_controller_test.exs": 1504dc052e5037b570043729c51ec662d9be2bc5543802774c4144b37805d9b2
  "app/test/good_flows_web/live/change_request_live_test.exs": e656d133be2626ff7e81cf740377140fff56e92e2f021eb5686a76b0e5223294
open:
  - "A change approval follows the approved change's bytes (uploader trace) | question | .goodflows/build/add-change-approved-intent-sets/gs-review-1.md | On a duplicate upload with approval: change, no scenario_set_uploaded event is written, so nothing records which key triggered the change approval (the decision and event name only the pusher, per D3). Add the uploader's key to the change approval's scenario_set_approved event data (e.g. requested_by_key_id), a wire field? | Recommend: no for this change; the key can only approve bytes an approved change holds under the approver policy, and adding it later is additive"
---

# Verification: add-change-approved-intent-sets

## What each verifier checked

- verify-spec-1 read the code against every requirement in the qa-scenario-sets, project-events and change-request-dashboard deltas, and against the migration. It found all of them built. It raised one suggestion (spec-1): a diff upload with `approval` and section errors got no error on `approval`. The three changed test files ran 155 tests with 0 failures.
- verify-drift-1 mapped each behavior in the diff to the requirement that states it. It found that D20 and D21 are the only builder edits to the decisions, and both are `by: agent`. It raised one row (drift-1): the requirements did not state D14's limit of one `verdict_changed` per upload.
- verify-bars-1 checked each decision, goal, non-goal and anti-goal, and each left_to_builder item, against the code and tests. The full `mix test` run had 2306 tests and 0 failures. It raised three test gaps: pusher versus uploader membership (bars-1), rejection before the other checks (bars-2), and the project and change id scope of the version lookup (bars-3).
- verify-qa-1 ran the QA scenarios with the verify-goodflows skill on a freshly seeded database. The run folder is `.verify/goodflows/20261204T104219Z-159c8a1`. All 13 Must scenarios and the 1 Should scenario passed, and `goodflows cr validate` accepted the run folder.
- gs-review-1 ran a multi-specialist review. It confirmed two test gaps, the same ones as bars-1 and bars-3. It raised one spec question: a duplicate upload with approval records no trace of the uploader's key. That question is held for a person (see `open`). It also asked for two comments to be removed.
- fix-1 added tests for the pusher membership, the rejection order and the lookup scope. It made `document.ex` list the `approval` error next to section errors, and it added D22 and its sentence to the requirement. It also reshaped `upload_locked` into one recompute and removed both comments. Each new test failed on a mutation of the code it targets. The full `mix test` run had 2310 tests and 0 failures.
- verify-repair-2 checked fix-1 against its rows. The three test files ran 159 tests with 0 failures, and it found nothing that depends on the order of the upload events. It raised two rows. repair-1 is a code row: a diff upload with another front matter error got no error on `approval`. repair-2 is a wording fix in the spec, which a person is handling.
- fix-2 fixed repair-1. `validate/1` now parses the front matter once and always appends the `approval` error for a diff source. The new test failed before the fix. The full `mix test` run had 2310 tests and 0 failures.

At close, `goodflows change validate` passed with 0 errors. `goodflows run ci --env orb` passed all eight jobs: compile, test, deps, format, credo, doctor, sobelow and dialyzer.

## Not verified

No verifier reported a check as not_verified.
