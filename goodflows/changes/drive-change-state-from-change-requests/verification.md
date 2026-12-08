---
format: goodflows-verification/1
change: drive-change-state-from-change-requests
base: 79ece0bf5b852ca087b5eba2f2cbd537f77b15ed
deltas:
  "change-requests": cc6f82e2525ff96b30a9d69c3eefa03ccaadafb570ebd296eee602b04a1f2bbc
  "project-events": cf921971c660e18d89781b1519dc26353e61df61a8a3177f8382d97ec9a395c3
  "stored-changes": 342178f90520f37b2aa0cf3a614e048f627c3b18ab66b8952020b132fde2dcfa
files:
  ".agents/skills/verify-goodflows/features/stored-changes-api.md": 4e5b3e21926913a6a0f9864793e1af6ca87d7bf59fa6bc39814929a6ad438989
  ".agents/skills/verify-goodflows/features/stored-changes-dashboard.md": 0c00d6d6393023efe1c8014fb878a77f09b1c8e37f135d5af1dbc735f5d37e50
  "app/lib/good_flows/change_requests.ex": cf723418fe2cdc762495130e71d866f75ec8e4e9a11f6cc9b7fee44a7c532a80
  "app/lib/good_flows/merge_leases.ex": ffe1adf468359f2c5d00d8221ede13630e5b7c3aeeee91b4b15c0f459a081945
  "app/lib/good_flows/stored_changes.ex": 51d841968d4c92cba4c4a0d8e86945f013d341449a99c92f46d5ead73da38b64
  "app/lib/good_flows/stored_changes/follow.ex": fa20b0cc3028e23401e3b2c714641dbdc5e1ba89ff19e72d40e7de90ab1d9641
  "app/lib/good_flows/stored_changes/transition.ex": 9a65c18be5f074bb7fd1294983e9f8b490079c24a3ce83eaa3bb678ab51bb9d9
  "app/lib/good_flows_web/controllers/api/v1/change_request_controller.ex": bf6da73019514c9b6e4ed10f6de9e303185341ea9da4b677c080945edf3f12b0
  "app/lib/good_flows_web/controllers/api/v1/stored_change_json.ex": 7c39b1cdc3d42c022b13768ad5529f28e6fca4e640620a15f8acc62244a0d267
  "app/lib/good_flows_web/controllers/fallback_controller.ex": a309b498e29878ef676a86ed2d29dfe4fb88e06852caf5875b89592ba90e1e54
  "app/lib/good_flows_web/mcp/tools.ex": 2de4064857ef9d0efbcb7a3ce4d739bca8f780ce07318496ace1d947a68d33ea
  "app/lib/good_flows_web/schemas/change_request_link_conflict_response.ex": 3b26f027a0f1aae93d264f0f648613a19521cd5809415026909fa7bcaf806947
  "app/lib/good_flows_web/schemas/change_request_link_error_response.ex": 9252498b5bb35567da9db9e0d17e09f5c450abd27afb5cde140560fb9eec0fe3
  "app/lib/good_flows_web/schemas/project_event.ex": 78b3c2fd266d89e5832734ab640b1f19b8818fb49b926154a0db52e0558558ae
  "app/lib/good_flows_web/schemas/stored_change_conflict_response.ex": afe9c708451e50b42d1e8664685704f1a1a75ff6c490f6c03ee439841593d17b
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
  "app/test/good_flows_web/controllers/api/v1/change_request_link_test.exs": c5f4822e4b2c9c2276d613eb8629a94e2bdcb494173bbf265e90d5fe2de366fe
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": a68d7f8f885e0ab5486d76f186d7f60505a7d77cf0ffcdc80f62f8a46bbee92a
  "app/test/good_flows_web/controllers/api/v1/scenario_set_controller_test.exs": 4cae21140de976012592dc548512df3df596c603f26b79d25c9f827290ca64af
  "app/test/good_flows_web/controllers/api/v1/stored_change_artifact_test.exs": 9b4770a464be993dde1c611b26f958a4d76564763ace6cb6e2ae4a8ee7be3120
  "app/test/good_flows_web/controllers/api/v1/stored_change_controller_test.exs": cd90e0da3b877d03770a0adb9fea636e9531ba3e96afd8442396a04483c5eb74
  "app/test/good_flows_web/controllers/api/v1/stored_change_follow_test.exs": 40b6cefc7b000f1036acb118fa2fe09e1e328ef7c17bf715b70827f0accf8919
  "app/test/good_flows_web/controllers/api/v1/stored_change_state_test.exs": 014abf495e798f5a37be11c899215950f02c882ac88ee7af45ac1601bfbd7724
  "app/test/good_flows_web/controllers/verify_run_artifact_controller_test.exs": e3e8fa8964ae1f3e8ca52ecf988e90da4c3c401ae47230aee5726cd24691b8fb
  "app/test/good_flows_web/live/change_request_live_test.exs": fe5e553514e37f9028526fc76cd04521f02a2f16cea184ce5b2b03923d6a4dbc
  "app/test/good_flows_web/live/stored_change_live_test.exs": bb3a0c38f3994eb6b8360107061427451934b4b1359865a0d068dd4e9f3087ad
  "app/test/support/fixtures/change_request_fixtures.ex": 6542ff22204297cdb261a0e65100b67436816d48deb1ee82427ef830f7888c34
  "app/test/support/fixtures/stored_change_fixtures.ex": 5eb290dc48056cae5781494c75bfc5d614efa468db38bf2523d58d17b0f46911
open:
  - "A person moves a change among the states before In progress | question | goodflows/changes/archive/2026-12-08-add-change-states/specs/stored-changes/spec.md | This delta's MODIFIED text was written before add-change-states archived, and archiving it would replace the durable text and drop D49's body rule (\"a JSON body of exactly `to`, an optional `version`, a positive integer, and an optional `note`; any other key, or a null `version` or `note`, is `422`\"). Keep D49's rule in this requirement? Also (verify-drift-1.md drift-1): the text doesn't say what a move from in_review to in_review gets; the code answers 409 state_derived, not the 200 that records nothing. | Recommend: yes to both: replace the delta's opening clause with the durable D49 wording, add D49 to its Refs, and add \"A move from `in_review` to `in_review` SHALL be `409` `state_derived`\"; the code already does both"
  - "An archived change takes no further pushes | question | .goodflows/build/drive-change-state-from-change-requests/build-1.md | The delta freezes a done change that \"has an archived version\" (also in \"An archive push stores the build's final version\" and \"A push names the version it was written against\"), but Must scenario 7 step 5 accepts an archive push in done after ordinary version 4 followed archived versions 2 and 3. Should the text say the change's latest version is archived? | Recommend: yes, reword the three places to \"its latest version was stored by an archive push\", which the code already does"
  - "scenario 3.6 | question | .goodflows/build/drive-change-state-from-change-requests/verify-qa-1.md | Step 6 expects the newest move's verdict_state to be mergeable, but answering the question first (the order the step gives) moves the change to in_review at needs_review, and the final approve records no move. Reorder the step? | Recommend: yes, answer the proof item with approve first, then the question with choose"
  - "qa-scenarios.md setup | question | .goodflows/build/drive-change-state-from-change-requests/verify-qa-1.md | The setup asks for change files that pass goodflows change validate, but CLI 0.16.0 validates only goodflows-change/1 while the server takes only goodflows-change/2, and the CLI has no flag for an intent upload with approval change. Drop the local-validate clause and name the API route for the approval upload? | Recommend: yes"
  - "test app/test/good_flows_web/controllers/api/v1/change_request_link_test.exs::a change request without a change id reopens as before | question | .goodflows/build/drive-change-state-from-change-requests/gs-review-1.md | gs-review would delete it as a duplicate of the states/transitions test in change_request_controller_test.exs. Delete it? | Recommend: yes"
  - "test app/test/good_flows_web/controllers/api/v1/stored_change_follow_test.exs::a build archives after its change request merged | question | .goodflows/build/drive-change-state-from-change-requests/gs-review-1.md | gs-review would delete it as a duplicate of \"an archive push is taken again in a build and once in Done\"; it traces QA scenario 7 step 8. Delete it? | Recommend: no, keep it as scenario 7 step 8's trace"
---

# Verification: drive-change-state-from-change-requests

## What each verifier checked

- verify-spec-1 read the code against every requirement in the change-requests, stored-changes and project-events deltas. It skipped the two wording questions held in `open`. It found every requirement built. That covers the link checks on create and reopen, the verdict rule table in `Follow`, the implied state, the hook in every transaction that changes a change request, the recorded `change_request` moves, the lock order, the start and abandon moves, and the archive push rules. The targeted tests ran 66 tests with 0 failures, and the two concurrency files ran with `--include slow` (8 tests, 0 failures). It raised no rows.
- verify-drift-1 mapped each behavior in the diff to the requirement that states it. It found that the build made no delta edits and that `change.md` matched `change-approved.md`. It raised two rows. drift-1 is the `in_review` to `in_review` move, which answers `409 state_derived` where the text could also mean `200`. That question is held for a person (see `open`). drift-2 found that the text did not say which change request a recompute of several names.
- verify-bars-1 checked each decision, goal, non-goal, anti-goal and left_to_builder item against the code and tests. It found no edited `by: user` decision. The targeted tests ran 30 tests with 0 failures, and the concurrency file ran with `--include slow` (2 tests, 0 failures). It raised one test gap (bars-1). Must scenario 4 steps 1 and 2 had no test that went through the real answer lookup.
- verify-qa-1 ran the QA scenarios with the verify-goodflows skill on a freshly seeded database. The run folder is `.verify/goodflows/20261208T215856Z-2783f5e/`. All 7 scenarios passed, and `goodflows cr validate` accepted the run folder. The run came from a dirty tree, so it predicted the verdict and was not uploaded. Scenario 3 step 6 passed only when the proof item was answered before the question. The setup's local `goodflows change validate` clause cannot be met with CLI 0.16.0, and the approval upload went through the API. Both questions are held for a person. It also raised qa-2: the stored-changes-api feature file was stale.
- gs-review-1 ran a multi-specialist review and reached "Fix first". It raised one Should fix (review-1): no test covered a merge lease acquire or release moving a linked change. It proposed deleting two tests as duplicates, and those questions are held for a person. It listed comments to reshape or delete. It confirmed no blocker. Compile, format, credo and the full `mix test` (2544 tests, 0 failures) passed.
- fix-1 fixed drift-2 with D39 and two sentences in "A move made by a change request is recorded". It fixed bars-1 with two integration tests through `Follow.linked/2`. For qa-2 it updated the stored-changes-api feature file, and `goodflows features validate` reported 14 ok. It fixed review-1 with a merge lease test and a lock-order test. Each new test failed on a mutation of the code it targets. The full `mix test` run had 2548 tests and 0 failures.
- verify-drift-2 checked fix-1 against its rows. It found that the new spec text matches `Follow.touched/2` and that the repair added no behavior without a requirement. It raised no rows.
- verify-bars-2 checked fix-1 against the bars and the spec. It found that the new tests fail on a wrong implementation and that D39 agrees with D24. Three test files ran 51 tests with 0 failures. It raised no rows.

At close, `goodflows change validate` passed with 0 errors and the two scenario count warnings on specs/change-requests. `goodflows run ci --env orb` passed all eight jobs: compile, test, deps, format, credo, doctor, sobelow and dialyzer. The known flaky test at `cache_entry_controller_test.exs:702` passed in that run.

## Not verified

No verifier reported a check as not_verified.

The change is not archived. Six questions in `open` wait for a person.
