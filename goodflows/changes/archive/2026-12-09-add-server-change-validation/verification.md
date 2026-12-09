---
format: goodflows-verification/1
change: add-server-change-validation
base: 1c097a2514e16dd7f3e9ce32536ade0a2a0fec2c
deltas:
  "project-events": 26fb4b2289c6b73fd9af4deda5bb97dfc6d9fb9085cca191f34a03cbc1a2cdb0
  "specs-snapshots": 2fdc8e55f3506b947fcde52e48f57394b98438128cafab8466a270338fc80de7
  "stored-changes": 5aa7f3ee925ac15e757c22350d1b4fd01a8d228315bb469a6c38111d949f94b9
  "stored-changes-dashboard": 25e3fce1b443c06cb9aa8fcbc6d892ad6d664c8443efe069cbced5e28d7af197
files:
  "app/lib/good_flows/application.ex": 6e3ab79550641eaba5ea8d16bf34ea91245acdd87b74176730f8519bbdfd0962
  "app/lib/good_flows/caches/sweep_job.ex": 0a96e4ccdf9a76662a2d1b31c58f8ef5458928bd547f82fefb849a314ab7ca3c
  "app/lib/good_flows/project_events.ex": ec66e8eaa54b6569865a2e4e8e2d366e3dc68f4dbe6672088d4a275207f5e598
  "app/lib/good_flows/specs_snapshots.ex": 7341867ae7c318391e4141c8c3cc838a5f0030474972786702fbcf91d57143fe
  "app/lib/good_flows/specs_snapshots/snapshot.ex": 762b1346a6a207890abc92f3b1341cfe82a9b624a90b2107072be78f5f4eee63
  "app/lib/good_flows/stored_changes.ex": 524ef9e1c2595e488c1dcc4566d0057ef4b491ae76a698a1dc6125a1d7eaf3a9
  "app/lib/good_flows/stored_changes/change.ex": f02b7a82430b072fdc6de972e992322f2b65c92f00be17520722b5a20e3f1f8e
  "app/lib/good_flows/stored_changes/validation.ex": 02257a77a1e31fbe6d861de18eca2dbab2146de97f4ebe6508734764dd4052f3
  "app/lib/good_flows/stored_changes/validation_slots.ex": 6ef44429f48524ee1ae5feb29cf055cb53648bf195282536a8c39fdc736465d8
  "app/lib/good_flows/stored_changes/validator.ex": 615c57919bb67aecd02556bd9ebbe36da92892f579a00f88927279bc5e3aabd7
  "app/lib/good_flows/stored_changes/version.ex": bdacac3588bde302abaedc4a49a34add626f03ccfdffec923a92a7a02e6120a3
  "app/lib/good_flows_web/components/stored_change_components.ex": eb4e8d1e98a56e1e85f7c6f1280e1a007fb9c77ebd64ba9cde6b05b33fc4fe47
  "app/lib/good_flows_web/controllers/api/v1/specs_snapshot_controller.ex": 6d33fb374ac144376aa3b9edcc25a8cc955f2ed702b2ff4ace8e3cafb6a6f713
  "app/lib/good_flows_web/controllers/api/v1/specs_snapshot_json.ex": 5fb379afa207d35bcb993785d42e21d6be8cecd8bc4dc9bbaceba6536a648b98
  "app/lib/good_flows_web/controllers/api/v1/stored_change_controller.ex": f5ad434b3eb541543e32903e13c1bcc493a905ee30122cc01d1a9ea12d660d97
  "app/lib/good_flows_web/controllers/api/v1/stored_change_json.ex": b1982cac50fc87e24f6562730b8c3010a217cfdd4b47bd69c294a204bb680bf6
  "app/lib/good_flows_web/controllers/fallback_controller.ex": 5497f26974247f652550043adc88192b91c6592dd64b5e65243568638172648e
  "app/lib/good_flows_web/live/stored_change_live/index.ex": f16f5c7a622fabb6095c1ac08b5a846540b733d0b515a020408705906ce7d6b0
  "app/lib/good_flows_web/live/stored_change_live/show.ex": 11ec37f85db84526df52bd2da8a87f43f893d37ced2c3cbbb6041186554a9038
  "app/lib/good_flows_web/plugs/body_parsers.ex": 81a895bc552d30264f9c3d3e599a486c4ce33f34f8ec9b8f012fde6eb1b2e089
  "app/lib/good_flows_web/router.ex": 0c96a20649c81da22e844fd8d51b3b68d3ff4be28d15bbbd646aeff174d74eb4
  "app/lib/good_flows_web/schemas/project_event.ex": 53b55e53a591605bcd6ffbe96e36742fad0d7e48f24572d1538b9c88255abfc7
  "app/lib/good_flows_web/schemas/specs_snapshot_request.ex": c0c89ad58ffdb145225541fcc56c5ba02d013ad89a1df675699b25c0e40ebcc7
  "app/lib/good_flows_web/schemas/specs_snapshot_response.ex": 4b90c3a8b0471d288eaf13be6fed9f6f27ccdc06e0ed0e6a0bd434a8039c01fb
  "app/lib/good_flows_web/schemas/specs_snapshot_upload_response.ex": 813da66c0f2eb57daeb4b2be57e8f492191e6af677bb55ff88c58f04ea89b803
  "app/lib/good_flows_web/schemas/stored_change_conflict_response.ex": 85eb339b9962e4c0ced5bd818300b74927ed11450068e0377175468e08521c12
  "app/lib/good_flows_web/schemas/stored_change_list_response.ex": 90295f2aace4a5f22a28334f64ed672443102c4fb919e8906dbdd729b2bf653a
  "app/lib/good_flows_web/schemas/stored_change_validate_request.ex": ed5e948aac8f7e4d225b7b0f82e2a5cf0208b42e07c71fd0b9b915bad7cbb80e
  "app/lib/good_flows_web/schemas/stored_change_validation.ex": 4ce8cc63d9c7b1382f253e8f60e190c85ad8babcbf4b9d44fd056ebc527ce30a
  "app/lib/good_flows_web/schemas/stored_change_validation_response.ex": b1e28d6e34341c7a72b9672b95df17a3e8c93ea915d6d566017c0565cf881454
  "app/lib/good_flows_web/schemas/stored_change_version.ex": 6d76ae856d106a44167f25cdf412a865a15ace80b382c5b2326af4ed91afadc2
  "app/lib/good_flows_web/schemas/stored_change_version_list_response.ex": 69e52a8b97e800fe437ba6d5d0fa8f20a9bd477602452d19a26e1c42207fffa5
  "app/priv/repo/migrations/20261208170000_create_specs_snapshots.exs": 7ae8c27c7d8598ea5f0b2a0bd24b8a0a4318e367cdd40ae841338ad26f7c63fe
  "app/priv/repo/migrations/20261208180000_add_validation_to_stored_changes.exs": 01daab14974e3bd4c5c29ff232843d85f7743a0025d867ffb6bf663415d0eeac
  "app/test/good_flows/migrations/create_projects_migration_test.exs": a1372fc1573d0c45fcf79b4be467502bcfbc768a2114834ffdbd64eff6183322
  "app/test/good_flows/specs_snapshots_test.exs": 0c34ba3ac48bc28d3a8556167b5c2fcb6c8f7f3c9482dfbe16c54f3c73b5efa8
  "app/test/good_flows/stored_changes/validation_slots_test.exs": cf246edda25f2469d845b2fa785dd358af7c2dd3668744077fc86c4e966c1eb0
  "app/test/good_flows/stored_changes/validator_test.exs": 7149fac22827549c47cad5327365e6d3f445de0c88b84f8b9259480bc6274270
  "app/test/good_flows/stored_changes_concurrency_test.exs": 003a4d2765c444a66d2dc71e8c80e6347a19a400b5e7e4f37e06541a60698433
  "app/test/good_flows_web/controllers/api/v1/change_request_link_test.exs": 7a035eee67f4044a552f12d77a8d946719eafdfa88e61db9d53755d6ff639efb
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": 97ed224a806f775989e428ff2910f8c4a2be0c50c9be76ae4a88589006483750
  "app/test/good_flows_web/controllers/api/v1/scenario_set_controller_test.exs": 71482e12d046c5e3f422c5661e2c500e20e2147502a0f6520de1f69f2992f733
  "app/test/good_flows_web/controllers/api/v1/specs_snapshot_controller_test.exs": 0b259290b126243021b120f4dac9006be3c31a956320bd253c476cd46bfd40d1
  "app/test/good_flows_web/controllers/api/v1/stored_change_artifact_test.exs": 1de75916482b5c06dc3de40a56b49217b517d4b25bc54fe9b4fd406964579c53
  "app/test/good_flows_web/controllers/api/v1/stored_change_controller_test.exs": c097e847db98c85d2f37fd1493a5f0761cbcf647a7c3230dc63d9199ba1e3f33
  "app/test/good_flows_web/controllers/api/v1/stored_change_follow_test.exs": f1a2951341583d08205d663310af86726959fdd426fcfbdda55db3816a1ddf98
  "app/test/good_flows_web/controllers/api/v1/stored_change_state_test.exs": 609acd8a60e2d4ba0a89f42a8e952b64a45a2b9485e5bcf8f85f1f57654470bb
  "app/test/good_flows_web/controllers/api/v1/stored_change_validation_failure_test.exs": 3eab7fac780de9ba837879f78939fc7bf2864fa4987e9c025dd240542190205c
  "app/test/good_flows_web/controllers/api/v1/stored_change_validation_speed_test.exs": 0c1669051ce0f16121b35a31be9a63278eda32ed8209a46b9c7ccac444bc3beb
  "app/test/good_flows_web/controllers/api/v1/stored_change_validation_test.exs": 3f3f0b6eb13484d093f8374e8fcbff112c2c1b27a442dbfd8e02fd16dc81e8b6
  "app/test/good_flows_web/controllers/api/v1/stored_change_work_fields_test.exs": e9b0aef19f2b3f580509c55ebf4b4fd00cd1ed571268a271182a95417ec7d002
  "app/test/good_flows_web/live/change_request_live_test.exs": 625237aac0b99ffdd82c2374a65fd22a6662a4fce374920c35c95a2300525e5e
  "app/test/good_flows_web/live/stored_change_live_test.exs": 37cbcd2ba6e06598dedb485fd09a5ab65b61200bad5266d1c51580688288ebe9
  "app/test/support/change_validation_fixture.ex": cfe15fd5cf5ee7e7e1583ce67b431fe691bae9441ac5b885497ef61b88de7567
  "app/test/support/fixtures/change_request_fixtures.ex": 7c2f5538f9db3646994e6db06b8b23b3f75699850cfc426e175199ca594e8383
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/changes/add-change-states/change.md": b9cec2a217b95842c5b2d9d88d1c6b0e3e76b02e4d1c0fb7f4fd9a321123a9af
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/changes/add-change-states/qa-scenarios.md": ca10c3c2032e1f20acfde938c06118f71c67941b1d4833b8ae02214126c20af2
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/changes/add-change-states/specs/change-artifacts/spec.md": 7586b571e24a1ab3210185ed162fdb73b721baabc19e47ff60736d674756638d
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/changes/add-change-states/specs/project-events/spec.md": 9c9eab0331f592e5f6d55112046e9181fad8f1b1e79afad88836561b8b33c6f2
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/changes/add-change-states/specs/qa-scenario-sets/spec.md": aa17001c307246b60cc9a92053424650f2d9f49548a1b4cbd2e0c375bd6afe60
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/changes/add-change-states/specs/stored-changes-dashboard/spec.md": 4b398d44e10b9d2607e308c19744404fd19bc00ef0335cbda6395da289a99f0c
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/changes/add-change-states/specs/stored-changes/spec.md": ea8903689a53e17bcf4a96803464fe7fef05f8d29961caa120c7f9faa5ba149c
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/account-dashboard-routing/spec.md": f037c97252bbfff2ef91b95f745489e8725ca314d11795f1911983164830a709
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/cache-storage/spec.md": c11b9b17a9d8f98f5b37847f1143aeb40e88d7fedf8870bc418c072a4ff9b821
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/change-artifacts/spec.md": eeab0fff70dedf62ad244824462d7087a5f42285fc67773073915b2cec7745f3
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/change-request-dashboard/spec.md": 2dd8673a25e54fd31cd0a031c77a0371ef5517108bd872d5b3f6b3519051696e
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/change-request-review/spec.md": 06794f3ea1c37ad70fe4db60a37799bd684332218ab99d6337282a1f5826021a
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/change-requests/spec.md": 0f1e863c28f4a8f83acd86491ff411f78969b52a8610714dfa052d7dc21edd21
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/feature-index/spec.md": bb2d3b9ccd3debeaf5c8d3fdad22d5972c7b2410197ebfc884e34812ab4b7055
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/merge-coordination/spec.md": ebf8bfa6d28f64983ad8496f9a768821bd07a728eb93f187436add85ce7046a2
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/project-event-webhooks/spec.md": 92487f345ee1a9fe95f909502c284bdd0d024de0fc3dd8436a42491262680c42
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/project-events/spec.md": f921289d6852af5cc4c65a5a7e7b3f6c9dd3c6f05ecea1c9cead9c8972d6a847
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/project-overview/spec.md": 0a70ca0d21146617ca6e62bc7bc8f1d7ae60eab3adb35426bf3848c28bb9a797
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/projects/spec.md": cf37c6854ff4f97fb7b3b0c560d4d2214fed6abf184b09013058d78a87e3efe7
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/qa-scenario-sets/spec.md": 41480b937fa2f308f78009138fa40904c6e4eb18d254c42276891f729e31fa8e
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/review-calibration/spec.md": 294424f3223450b9a2f70e102d2660aad305ab9228ac4c8c02e340970434761e
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/review-policy/spec.md": 51c0eb59f64229c2ed26c585de0ac7bb2946cc5d845913d112e81dcd858b47e2
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/run-history-dashboard/spec.md": 73701442e9a0ded3c24e79345eaa12c436fe7e26912b5b1c19091fab59e2932b
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/sprites-credential/spec.md": ba55ea0df67588c074e58a65349b48e8468bb52af391338d2b694d1428ab1b31
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/spry-recipes/spec.md": 7e6e14d417b4ff377e40dc4f821cfefc23d46b7843b02c368da5f62838fc6c6c
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/spry-runs/spec.md": 57cc55dcc4214c3cc7ff44d1803e801b92ba0ce717465472c45bae2c371e9016
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/spry-templates/spec.md": 44e40cd5a672bc84005b236a3761632489bb8884dc2229b0f77e80efba091c4e
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/stored-changes-dashboard/spec.md": 8799510c9883c6d33ed02aff41e04ea7cc4228149ab1d9dcd0b595a1ce09bb28
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/stored-changes/spec.md": 113ab382ce21f042e1383d7f580cc8d281ee4ae90872e90f2f751f69e47f1460
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/test-report-storage/spec.md": 6a1a3ad523e6898ac8ade0c2624da7742b63839398c81f8fecfc533b12772754
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/test-timing-contract/spec.md": d4294f7974da92afbe55342f6bd154a18ae296346c1d2f3c385b3bbe64b6ff45
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/verify-runs/spec.md": 85ae7575a6c6c8888c765ddfbf505c0ed4f64ffa2c0da2005657d1f69fa3a5f5
  "app/test/support/fixtures/change_validation/5b5e2a6/goodflows/specs/workflow-run-storage/spec.md": 31a67b9ef3ecd28aaed374a7f09294dca76eb24cb05b0c683f30b5aea59196b1
  "app/test/support/fixtures/stored_change_fixtures.ex": 41e7d6ed35add4ba79393d6202cfed100d54c7a5f9ff8fc84d1a981c94d4046a
open: []
---

# Verification: add-server-change-validation

Thirty-one verifier reports checked the branch over ten rounds. Rounds 1 to 3 checked `git diff 79ece0bf` plus untracked files, before and after fix rounds 1 to 3. Rounds 5 to 8 checked the work since close 5550d88: the person's answers, fix rounds 4 to 7, the per-account validation cap, and merge f043252 of origin/main (drive-change-state-from-change-requests, #45). Rounds 9 and 10 checked the work since close 55f738d: the person's answers (D30 reworded, D33 widened, D42 and D43 added), the D33 snapshot sweep, merge 0c42e87 of origin/main 1c097a2 (add-change-work-fields), and fix round 9. held.md is empty, so nothing waits on a person.

## What each verifier checked

- **Bars (verify-bars-1 to 7, 9 and 10).** Each round diffed change-approved.md against change.md. The build added only `by: agent` decisions (D35 to D37, then D41) and edited no `by: user` decision. Round 1 measured "Validation stays fast" on an isolated server: a median push of 113.7 ms against the 200 ms bar, and a 100-file push against a 500-file snapshot in 540 ms against the 2 s bar. Later rounds confirmed the fixes for F1 to F7, G1 to G4, H1, A4, A7, A8, and I1, J1 and K1 on the per-account cap. Round 9 confirmed D30, D33, D42 and D43 in the code and the deltas, ran 264 targeted tests with 0 failures, and asked for a test that a refused gate leaves `updated_at` and the feed alone (L1). Round 10 checked fix round 9's test for L1, which a mutation showed fails when a refused gate bumps `updated_at`; the test file ran 22 tests with 0 failures.
- **Drift (verify-drift-1, 2, 3, 5, 6 and 9).** Each round matched the behaviors in the code to a requirement in the four deltas. Round 1 measured the speed bars again (median 124.2 ms, limits case 578.3 ms). Rounds 2 and 3 ran the validation, failure, validator and concurrency tests on their own database (52 and 54 tests, 0 failures). Round 9 compared the 8 rebased requirements with add-change-work-fields' durable text and found only this change's additions. It checked how gates, PATCH field edits, `updated_at`, list rows, events and the dashboard interact, and ran 252 tests with 0 failures. It suggested rewording D30, because the per-account waiting bound also applies to an account below its share; findings-9 did not carry that suggestion.
- **QA (verify-qa-1 to 6 and 9).** Each round drove all 13 Must scenarios in qa-scenarios.md on a fresh isolated server through the verify-goodflows skill, and all 13 passed every round. `goodflows cr validate` accepted each run folder. Round 5 found that the snapshot sweep could delete an approval snapshot a change in `done` or `ready_for_agent` still needs; D33 was widened and the sweep fixed. Round 9 ran on the merged branch, measured a median push of 133.2 ms and a limits-case push of 0.44 s, and probed the interaction with add-change-work-fields (refused gates leave `updated_at` alone, PATCH keeps the stored validation, filtered and sorted lists carry `valid`).
- **Review (verify-review-1).** It turned gs-review's five Should-fix findings into rows after re-reading the code: the 500 on a body that is not an object, the node-wide slot pool, two missing gate tests, and archive pushes for changes approved before deploy. It also flagged one duplicate test. Fix round 1 fixed the code findings, and the person answered the rest.
- **Spec (verify-spec-1, 2, 3, 5 to 9).** Each round checked every ADDED and MODIFIED delta requirement against the code. Round 1 ran 236 tests plus the slow speed tests (0 failures) and measured the speed bars (median 120 ms, limits case 576 ms). Round 7 found an arrival-order race in two `validation_slots_test.exs` tests, which fix-7 repaired; round 8 ran that file 31 times with 0 failures. Round 9 checked the D42 and D43 rebase, the D33 sweep and the D30 wording, and ran 310 tests plus 43 slow tests with 0 failures.

The full gate (`goodflows run ci --env orb`) passed all 8 jobs at close.

## Not verified

- QA scenario 14 was `not_run` in every QA round. It is a Should scenario that needs the upgrade launch, and no round drove it.
- No Must scenario drives the D33 snapshot sweep. Only its tests in stored_change_validation_test.exs check it.
- verify-qa-3 could not reach an archive push through the API, because only the change request flow moves a change to `in_progress`. Fix-2's concurrency test is the only check of the G2 race.
- verify-bars-2, verify-bars-3, verify-spec-3 and verify-spec-6 did not repeat the builder's mutation checks. They judged from the assertions whether each test would fail on a wrong implementation.
- verify-bars-10 checked only fix round 9's test change, by instruction.
