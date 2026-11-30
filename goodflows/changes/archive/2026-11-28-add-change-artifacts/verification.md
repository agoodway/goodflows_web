---
format: goodflows-verification/1
change: add-change-artifacts
base: 3aee6c4c7a2cf731b314b27c4cda07f8ec41cc5e
deltas:
  "change-artifacts": 58b94f4e938c4872268101be6d1f13ab163bef6bef1fb55387c4025de8fb4ec6
  "stored-changes": 465c3cddf2fae3f650f98e163f4c99395599e665b3ce038a688cc698214e25e4
files:
  "app/config/config.exs": f12a6cf5948b930fb85ebbd7868ea3f84e8eec92078cd2c1e4d4990cb2814b60
  "app/config/runtime.exs": 572f4cc82694b8356271fd8b63ea0f4efe99831925c9adaa1059b6a5188e406f
  "app/lib/good_flows/caches/object_store.ex": 88d20e16e2191a35638b6b5b7c511ba0912c07194f74565aea277c3ec7632438
  "app/lib/good_flows/caches/sweep_job.ex": 834e772d1b326e43b1ed936df26bd344a3886acccdd1d7eb94e3d4608705d3a1
  "app/lib/good_flows/stored_changes.ex": 57760566f65993ae182684c38ae3a93574497b837294e30b2d4cb1d930533d8a
  "app/lib/good_flows/stored_changes/artifacts.ex": c987ed6b9b2e331720e0ab81e30af088cbbaa8d7db3ee49563ae1478ac24b7d2
  "app/lib/good_flows/stored_changes/object.ex": 1bccb7504ebb700cbd5645ebafef40d892bd29202701e0d9298d69907cc4202d
  "app/lib/good_flows/stored_changes/pending_push.ex": fdd17d42afb6c99ee334982b79abfeac9ec8f8c41d45bd82b628ad40f524bc5f
  "app/lib/good_flows/stored_changes/push.ex": 133a4a281f0d1942e4aaf16c88aee31847eb1be9f99af3d2b6797f56e47fdb72
  "app/lib/good_flows/stored_changes/sweep.ex": 5146270f0b0d725eb6abf584dfec1b1ca4024fa648dbb00d5f44e9307c54be18
  "app/lib/good_flows/stored_changes/version.ex": b00018244ae6510c12c70ef11cbf31d1bbbeab1aa4687c71e7bb4523368325e1
  "app/lib/good_flows/stored_changes/version_artifact.ex": 4fcfb27fcec79217b966a925fd9fb97cb057b9633b38651813b69d60f1c8edd3
  "app/lib/good_flows/verify_runs.ex": 894a352b228aef26d9af31e913b7f089d509ee4b7d030e8241c83d3163640a47
  "app/lib/good_flows_web/api_spec.ex": 890cbc091a3cb5c3943ced79a76accb9c20ce848baf32d334a0fbd5310e12fe4
  "app/lib/good_flows_web/controllers/api/v1/stored_change_controller.ex": bb7062e81f666284f856657eea1cb1a885204aee3c804ec78911fe6d74d632b5
  "app/lib/good_flows_web/controllers/api/v1/stored_change_json.ex": 0bb252aa0a3ad4b7e99056668a557f28fdc529bc90f3eb5d5cc5fd28ca11c3dc
  "app/lib/good_flows_web/controllers/fallback_controller.ex": 88648d16ed6b135802be88bb9a838aa6ec236f1ac0123a38696b362cadc175ee
  "app/lib/good_flows_web/plugs/body_parsers.ex": 930474a466fcaf668fe66b90568b34a1de47db3e071c2a13c9f6b0ba223fc9b4
  "app/lib/good_flows_web/plugs/json_body.ex": 7da38ab75638964ad1b871a7f03f1f559458ba9aba1947d3caae345d5531acd6
  "app/lib/good_flows_web/router.ex": c2d1b836843bba38644eb83b63c81d7c4df68ba8617e8d71c596252314a4d124
  "app/lib/good_flows_web/schemas/stored_change_artifact.ex": a3dc910c2a74ca57715986eadadae9d04a2be6c2ef0e8224498bf0c50b461007
  "app/lib/good_flows_web/schemas/stored_change_artifact_size_mismatch_response.ex": a9132dd7dabfc3025b9b0e16d7dfc1e4b5942053329c72846a532db4f8c95503
  "app/lib/good_flows_web/schemas/stored_change_pending_push_response.ex": 38e2326afb69105c16b17d9249b32958c482a8471c6356dddec6ee47f550df4b
  "app/lib/good_flows_web/schemas/stored_change_push_request.ex": a8b0347182bde05b91ed453d6211a14c91f0a50521b83cfde39ba2f1a7b43b2f
  "app/lib/good_flows_web/schemas/stored_change_response.ex": 00250c31948b4b49f23b08c0a1918f078d4ed9a96d80d032929e711b7c5c53ff
  "app/lib/good_flows_web/schemas/stored_change_uploads_missing_response.ex": 394eaff9a735eb7f30ec9cff664c850f394619bf4f1ebb43f09a330563205adb
  "app/lib/good_flows_web/schemas/stored_change_version_response.ex": 4fcaf91061b90ed0e62f3184daedaeb8400bd36a4079de8f46c139a0d380f7ca
  "app/priv/repo/migrations/20261128095019_create_stored_change_artifacts.exs": f8ec08959f977a8b9bfd7a840618b684cd47e0ec30233d07128507d6e1df6a96
  "app/test/good_flows/migrations/create_projects_migration_test.exs": 6ec8304f4840a375f47db5b87f0e6b3bf7d7fcd89f0adbd4f4b2f07ea3f3da9f
  "app/test/good_flows/stored_changes_concurrency_test.exs": 79bd2680004fa4cfd2cf6ffe55b55797a3050b747fffc0b016e29d750a2c48aa
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": c1392bbb343be3c3482ab44423e9f5937b65648d32d011efbbcbc2bf712ed551
  "app/test/good_flows_web/controllers/api/v1/stored_change_artifact_test.exs": 19982a94376ce11a3cef573da62c970908700431db596f9d059d77ecaa70efcc
  "app/test/good_flows_web/stored_change_artifact_hygiene_test.exs": 10d56b90e8e9eb98c3b4eee474705f092e3a861e0671bf948c51a994b7e44b09
  "app/test/support/object_store_fake.ex": 39928e0d31aba1b40626bfdca4fe57daeec389fc98fd91f64938d9d226a9c4d7
open: []
---

# Verification: add-change-artifacts

Four verifiers checked the build over four rounds. Round 1 covered the whole branch (`git diff 3aee6c4` plus untracked files); rounds 2 to 4 checked each fix round's repair. The latest reports are `verify-spec-4`, `verify-drift-4`, `verify-bars-4` and `verify-qa-4` under `.goodflows/build/add-change-artifacts/`.

- **Spec to code (verify-spec-1..4).** Round 1 traced every requirement in both deltas (`change-artifacts`, `stored-changes`) into the code. Round 4 traced the fix-4 repair: a resend with nothing missing that stores (201) or matches (200 duplicate) a version marks the same key's unexpired pending push with the same body as committed, so a later commit answers as the resend did and stores nothing new. It also checked the reworded push OpenAPI description, the other-key and other-body cases, archived changes and pushes without artifacts. No open rows.
- **Code to spec (verify-drift-1..4).** Round 1 checked every behavior of the branch against a requirement; later rounds checked the code each fix changed. Round 4 found that no requirement said a resend commits the pending push (drift-1); tbrewer decided it as D30 and the delta now says so.
- **Decisions and bars (verify-bars-1..4).** Checked D1 to D30, the anti-goals A1 and A2, non-goals N1 to N3, the wire contracts (D11, D14, D15, D17, D18, D20 to D22, D24, D25), the error-text bar, and that breaking each Must scenario fails an automated test. `goodflows change validate` passed. No open rows.
- **QA in the running app (verify-qa-1..4).** Run folder `.verify/goodflows/20261128T114837Z-a297da8/` (store-less instance for scenario 10 in `.verify/goodflows/20261128T115342Z-a297da8/`, copied into `scenario-10/`). Round 4 drove all 12 Must scenarios against versitygw 1.11.0 as the S3 object store: 102 checks on the main instance and 7 on the store-less one, all passed, plus the fix-2, fix-3 and fix-4 probes. `goodflows cr validate` on the run folder passed.
- **Check gate.** `goodflows run ci --env orb` passed all 8 jobs (compile, test, deps, format, credo, doctor, sobelow, dialyzer) on the final tree.

Person decisions D26 to D30 were added during the build from tbrewer's answers (D26 to D29 after round 2, D30 after round 4).

## Not verified

- Break checks for the fix rounds (that each new test fails without its fix) were reported by the fixers and not rerun by the verifiers, because the verify tasks were read-only (verify-drift-2, verify-bars-3, verify-bars-4, verify-spec-4). verify-bars-4 judged each test against wrong implementations by reading it instead.
- verify-spec-4 wrote no new automated tests for the other-key and other-body resend cases (read-only task); it checked them by reading the code, and verify-qa-4 probes B and C drove them in the running app.
- Some rounds ran only targeted tests, not the full suite or the slow concurrency test, because other verifiers shared the test database (verify-drift-1, verify-spec-2, verify-bars-2). The full gate above covers that.
- verify-qa-1 could not use MinIO (its download URL answered 410); later rounds used versitygw.
- verify-spec-3's row (a commit after a resend could store the same content again) was found by reading the code and not run; fix-4 added tests that cover it, and verify-qa-4 probes A and C drove it.
