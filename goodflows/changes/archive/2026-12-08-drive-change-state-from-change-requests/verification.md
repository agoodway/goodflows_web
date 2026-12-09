---
format: goodflows-verification/1
change: drive-change-state-from-change-requests
base: 79ece0bf5b852ca087b5eba2f2cbd537f77b15ed
deltas:
  "change-requests": cc6f82e2525ff96b30a9d69c3eefa03ccaadafb570ebd296eee602b04a1f2bbc
  "project-events": cf921971c660e18d89781b1519dc26353e61df61a8a3177f8382d97ec9a395c3
  "stored-changes": 1823d329ad73621153e640e42f9e742128cc09216ce035025063d031ad5aaa6b
files:
  ".agents/skills/verify-goodflows/features/stored-changes-api.md": 4e5b3e21926913a6a0f9864793e1af6ca87d7bf59fa6bc39814929a6ad438989
  ".agents/skills/verify-goodflows/features/stored-changes-dashboard.md": 0c00d6d6393023efe1c8014fb878a77f09b1c8e37f135d5af1dbc735f5d37e50
  "app/lib/good_flows/change_requests.ex": cf723418fe2cdc762495130e71d866f75ec8e4e9a11f6cc9b7fee44a7c532a80
  "app/lib/good_flows/merge_leases.ex": ffe1adf468359f2c5d00d8221ede13630e5b7c3aeeee91b4b15c0f459a081945
  "app/lib/good_flows/stored_changes.ex": 51d841968d4c92cba4c4a0d8e86945f013d341449a99c92f46d5ead73da38b64
  "app/lib/good_flows/stored_changes/follow.ex": fa20b0cc3028e23401e3b2c714641dbdc5e1ba89ff19e72d40e7de90ab1d9641
  "app/lib/good_flows/stored_changes/transition.ex": 9a65c18be5f074bb7fd1294983e9f8b490079c24a3ce83eaa3bb678ab51bb9d9
  "app/lib/good_flows_web/controllers/api/v1/change_request_controller.ex": bf6da73019514c9b6e4ed10f6de9e303185341ea9da4b677c080945edf3f12b0
  "app/lib/good_flows_web/controllers/api/v1/stored_change_controller.ex": ac98fce70a322ca4d3ef4869a1a3d793fe83b951fc80baa2521b70f78e90db0b
  "app/lib/good_flows_web/controllers/api/v1/stored_change_json.ex": 7c39b1cdc3d42c022b13768ad5529f28e6fca4e640620a15f8acc62244a0d267
  "app/lib/good_flows_web/controllers/fallback_controller.ex": 76ba3525f2568575bf66f7cffcb5a1268af80cee70a2bd8962454f5fb55b7018
  "app/lib/good_flows_web/mcp/tools.ex": 2de4064857ef9d0efbcb7a3ce4d739bca8f780ce07318496ace1d947a68d33ea
  "app/lib/good_flows_web/schemas/change_request_link_conflict_response.ex": 3b26f027a0f1aae93d264f0f648613a19521cd5809415026909fa7bcaf806947
  "app/lib/good_flows_web/schemas/change_request_link_error_response.ex": 9252498b5bb35567da9db9e0d17e09f5c450abd27afb5cde140560fb9eec0fe3
  "app/lib/good_flows_web/schemas/project_event.ex": 78b3c2fd266d89e5832734ab640b1f19b8818fb49b926154a0db52e0558558ae
  "app/lib/good_flows_web/schemas/stored_change_conflict_response.ex": 73e9a7faee26e5c49925f47d0d4501f2d83197e224a57669ba4459b611ba2cc4
  "app/lib/good_flows_web/schemas/stored_change_push_request.ex": 5f5ac8581d1b53cbfa57118dd0073ce2727fc10e075f2a6195086bfe57259dc9
  "app/lib/good_flows_web/schemas/stored_change_transition_list_response.ex": 3c6b3f5c90a586efd714b887366de9b3db27111956bf693b2875d0e0ec765385
  "app/priv/repo/migrations/20261208210719_add_change_request_cause_to_stored_change_transitions.exs": c212113b418cae1a3ae3fc5bd09cfdb97565a6808c52425c9b918f07ee8c85cd
  "app/test/good_flows/change_requests/events_test.exs": c14c58fb815e25fa03779cbb8e9dba5e81522d4e72ec013b2ec2b67ec3bb0916
  "app/test/good_flows/change_requests/grading_test.exs": 637d512e8caeaad20c636f48a79bbf9c6d941a3bccc0992bc147e50195537429
  "app/test/good_flows/change_requests/iteration_history_test.exs": ce0ce6c38dba5c2a2d9a384e54acee9ffc26a03ca0dcb4fc0db7205a0c9eee95
  "app/test/good_flows/change_requests_test.exs": 6a7c5fbc7b0aa24cbcb42894c4ddbd313213db20eb25b7fe17bbf0fd01091156
  "app/test/good_flows/mcp/mcp_tools_test.exs": b5a9e66cb45b15807cd2dcc1e15d8f035d574069b605735995bf9ea20a5c60b5
  "app/test/good_flows/merge_leases_concurrency_test.exs": 1884a54925a10b097f6fbc90fdd68a4bac65c7489fe098df9887392572ed093f
  "app/test/good_flows/projects_test.exs": 4568cfde53e78d72c76a7b97012ce34ac3893db0aef62b1d52b61773bccc2260
  "app/test/good_flows/scenario_sets_test.exs": da798e001e41712e89d9a36e76cbb1d93fcadd279968ded5f85eb5b06d1ec5f4
  "app/test/good_flows/stored_changes/follow_test.exs": c98ba334df2b1ceab403d264e86a370bf2be6c02a64d39b099f36d45a86b9d59
  "app/test/good_flows/stored_changes_concurrency_test.exs": 90e07cc799f644838629e2bfbcf7b295670d3b9f94301c5eb628219f89208cf5
  "app/test/good_flows/stored_changes_follow_concurrency_test.exs": badc4b9c83bf0b2329a304692348ad17f628ebc3f1101036bee377bc8470e46c
  "app/test/good_flows/verify_runs/sweep_test.exs": 5d4468904c9e33575ba0dbd5633dfc2e0224997ac216c5269b1274072cc0a22e
  "app/test/good_flows/verify_runs_concurrency_test.exs": d11e1c33b6036b57c5e11803c5bfb7508e5f730c2c53b59e3cd4904d3e88166f
  "app/test/good_flows/verify_runs_test.exs": e1d14f85550e0ad7cc8e2fbdd8b5453ff3c872374b99c1b7a58342d38a6d7122
  "app/test/good_flows_web/account_dashboard_routing_test.exs": 87865fbea7aa17e3cca2502853c5bc3d58de821f6cb303e4da95bb45dcc2fa50
  "app/test/good_flows_web/controllers/api/v1/change_request_controller_test.exs": b99c07173677820c53a1c97db88e22cf5cabb9b9175b44c2322d6508b6e2052d
  "app/test/good_flows_web/controllers/api/v1/change_request_link_test.exs": ec31f9169a60f8c043e049fbe42c69fed6703c9020d9a42e89d79b2ee7a7b92f
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": a68d7f8f885e0ab5486d76f186d7f60505a7d77cf0ffcdc80f62f8a46bbee92a
  "app/test/good_flows_web/controllers/api/v1/scenario_set_controller_test.exs": 4cae21140de976012592dc548512df3df596c603f26b79d25c9f827290ca64af
  "app/test/good_flows_web/controllers/api/v1/stored_change_artifact_test.exs": 9b4770a464be993dde1c611b26f958a4d76564763ace6cb6e2ae4a8ee7be3120
  "app/test/good_flows_web/controllers/api/v1/stored_change_controller_test.exs": aa9280c2ec79580123a262cdec2e5aca416c1e28062f75dd0789657aef79e0bf
  "app/test/good_flows_web/controllers/api/v1/stored_change_follow_test.exs": 86008a10a19d8026959a890368b0250b6f653850fe9fa8a56379da269c2b0f71
  "app/test/good_flows_web/controllers/api/v1/stored_change_state_test.exs": 648a67a001278e855b82519927d4ea3754fcbc47cd8aa6201b012ef722eee251
  "app/test/good_flows_web/controllers/verify_run_artifact_controller_test.exs": e3e8fa8964ae1f3e8ca52ecf988e90da4c3c401ae47230aee5726cd24691b8fb
  "app/test/good_flows_web/live/change_request_live_test.exs": fe5e553514e37f9028526fc76cd04521f02a2f16cea184ce5b2b03923d6a4dbc
  "app/test/good_flows_web/live/stored_change_live_test.exs": bb3a0c38f3994eb6b8360107061427451934b4b1359865a0d068dd4e9f3087ad
  "app/test/support/fixtures/change_request_fixtures.ex": 6542ff22204297cdb261a0e65100b67436816d48deb1ee82427ef830f7888c34
  "app/test/support/fixtures/stored_change_fixtures.ex": 5eb290dc48056cae5781494c75bfc5d614efa468db38bf2523d58d17b0f46911
open: []
---

# Verification: drive-change-state-from-change-requests

## What each verifier checked

Round 1 covered the whole branch against base 79ece0b.

- verify-spec-1 read the code against every requirement in the change-requests, stored-changes and project-events deltas and found each one built. Its targeted tests ran 66 tests with 0 failures, and the two concurrency files ran with `--include slow` (8 tests, 0 failures). It raised no rows.
- verify-drift-1 mapped each behavior in the diff to a requirement. It raised drift-1, the `in_review` to `in_review` move, which went to a person, and drift-2, which recompute names the change request. fix-1 fixed drift-2 with D39.
- verify-bars-1 checked each decision, goal, non-goal, anti-goal and left_to_builder item against the code and tests. It raised one test gap for Must scenario 4 steps 1 and 2, which fix-1 closed with two tests through `Follow.linked/2`.
- verify-qa-1 ran the QA scenarios on a freshly seeded instance (`.verify/goodflows/20261208T215856Z-2783f5e/`). All 7 passed. It sent two questions about the scenario set to a person and raised a stale feature file, which fix-1 updated.
- gs-review-1 reached "Fix first" with one Should fix: no test covered a merge lease moving a linked change. fix-1 added a lease test and a lock-order test. Each failed on a mutation of the code it targets.
- verify-drift-2 and verify-bars-2 checked fix-1 and raised no rows. The three affected test files ran 51 tests with 0 failures.

tbrewer then answered the six held questions. D40 keeps D49's move body rule and makes `in_review` to `in_review` a `409 state_derived`. D41 freezes only a done change whose latest version is archived. Scenario 3 step 6 now answers the proof item first, the setup names the scenario-sets upload route, and one duplicate test was deleted.

- verify-spec-3 checked D40 and D41 against `decide_move/5`, `decide_push/3` and `check_lock/2` and found the code matches. It raised drift-1: the OpenAPI descriptions still stated the old move and archive rules.
- verify-qa-3 ran the re-approved scenario set on a fresh instance (`.verify/goodflows/20261208T231447Z-d422e10/`). All 7 scenarios passed, and `goodflows cr validate` accepted the run folder. The tree was dirty, so the run was not uploaded.
- gs-review-3 reviewed fix-1's tests and the deleted duplicate and reached "Ship". It found that review-1 no longer holds. Its second opinion came from a generic subagent on the host, because no Codex, Grok or Claude CLI was reachable.
- fix-3 rewrote the move, push and 409 descriptions, the two schema descriptions and the `archive_not_allowed` detail to match D40 and D41. It added an OpenAPI test that fails on the old text. verify-drift-4 found the descriptions correct and raised bars-1: the `archive_not_allowed` detail told an abandoned change to "push without archive", which fails there.
- fix-4 made the detail name the next step for each state. verify-drift-5 confirmed bars-1 is resolved, and `stored_change_state_test.exs` ran 27 tests with 0 failures.

At close, `goodflows change validate` passed with two scenario count warnings on specs/change-requests. The first `goodflows run ci --env orb` passed compile, deps, format, credo, doctor, sobelow and dialyzer and failed test on two timing failures. One was the known flake at `cache_entry_controller_test.exs:702`. The other was `stored_change_live_test.exs:442`, an `assert_patch` that the branch does not touch. Both passed alone, and a rerun of the test job passed.

## Not verified

No verifier reported a check as not_verified.
