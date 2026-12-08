---
format: goodflows-verification/1
change: add-server-change-validation
base: 79ece0bf5b852ca087b5eba2f2cbd537f77b15ed
deltas:
  "project-events": 7fb1d536f26337bfc64b8e2924e37d60c799e0576de1275f633b9aec16b500f4
  "specs-snapshots": f76f955044100416a8580145db13ed7b18fc7d40542dc65463f932989fc66312
  "stored-changes": a5993ed3c40d2eb3a1c3ad58b12ef6adbf36c8f7ad5e8aa719e0c7b41928b2d9
  "stored-changes-dashboard": ff85e2842d08cb587c13d3cfd195229f620bcf173cbd2bc4743e5cd7fd673637
files:
  "app/lib/good_flows/application.ex": 6e3ab79550641eaba5ea8d16bf34ea91245acdd87b74176730f8519bbdfd0962
  "app/lib/good_flows/caches/sweep_job.ex": 0a96e4ccdf9a76662a2d1b31c58f8ef5458928bd547f82fefb849a314ab7ca3c
  "app/lib/good_flows/project_events.ex": b1153974cf876ff48208d735f01d09402cb517bebbd49319bb3da5c0f030e8b3
  "app/lib/good_flows/specs_snapshots.ex": 379fe2ceba1439a40b2ee92ef27d3e97d43ef38b00d1f692d59c44199a264425
  "app/lib/good_flows/specs_snapshots/snapshot.ex": 762b1346a6a207890abc92f3b1341cfe82a9b624a90b2107072be78f5f4eee63
  "app/lib/good_flows/stored_changes.ex": fe58f82cc145c01542bfd9af6c00f1413ac27ccfc81b50043009e95de6ccd7c2
  "app/lib/good_flows/stored_changes/change.ex": 3d5f18dcf1bf8df97e12335731d50f6f4df51594428ecaf1cfe78fe5aab34f67
  "app/lib/good_flows/stored_changes/validation.ex": 5905acc394d34d9b6a803f79c12c5a8bc1db2c5b62dc709e9345c9513328ad71
  "app/lib/good_flows/stored_changes/validation_slots.ex": 2e23ad4619d4f7b8e0201e45cfe51fc52e7b0db40703a6c6b0d8f0b50eff1627
  "app/lib/good_flows/stored_changes/validator.ex": 77c49cc396f8b9fe187aeb225b6ee18f3b7a03da1e4305beebc8da4b76fa1317
  "app/lib/good_flows/stored_changes/version.ex": bdacac3588bde302abaedc4a49a34add626f03ccfdffec923a92a7a02e6120a3
  "app/lib/good_flows_web/components/stored_change_components.ex": 5b9b79c2b3491586233a7873203fa07df28ca987a0a71947b4f11b25769cbc1b
  "app/lib/good_flows_web/controllers/api/v1/specs_snapshot_controller.ex": 6d33fb374ac144376aa3b9edcc25a8cc955f2ed702b2ff4ace8e3cafb6a6f713
  "app/lib/good_flows_web/controllers/api/v1/specs_snapshot_json.ex": 5fb379afa207d35bcb993785d42e21d6be8cecd8bc4dc9bbaceba6536a648b98
  "app/lib/good_flows_web/controllers/api/v1/stored_change_controller.ex": f83a15fd11814b15e7f3323de666776fad629ff5f1ed20928bf89208cfed9d2b
  "app/lib/good_flows_web/controllers/api/v1/stored_change_json.ex": 02dfbf62716d5492baf2689d42dd2eab3a3c148e858e65a33d6f21ff88f3ba8b
  "app/lib/good_flows_web/controllers/fallback_controller.ex": 723aaf19dbdb8ca837593ff5625eb0e89ce3799c06f77f5b760e098d0e96cd66
  "app/lib/good_flows_web/live/stored_change_live/index.ex": 3dae62bb9b94ceda726510a890de75b7b8b9c13b8f41e3a30b5d6294ce4c58ec
  "app/lib/good_flows_web/live/stored_change_live/show.ex": b5cc6d9309b9ad502457803e708cb601c38181cf15697c4a2c2cf919523aa111
  "app/lib/good_flows_web/plugs/body_parsers.ex": b4b0cd0bcabf1910f08512d4061951168c80948d306694d2f8cc105637d9c392
  "app/lib/good_flows_web/router.ex": dcab7777c78111f269f67d7084bc88599314336d70796eb50083d54a89418b0c
  "app/lib/good_flows_web/schemas/project_event.ex": 0a1fd677eb38acc90b456ba2343eb4766fc90d8119fe2f38a3b3e10c46b64e6c
  "app/lib/good_flows_web/schemas/specs_snapshot_request.ex": c0c89ad58ffdb145225541fcc56c5ba02d013ad89a1df675699b25c0e40ebcc7
  "app/lib/good_flows_web/schemas/specs_snapshot_response.ex": 4b90c3a8b0471d288eaf13be6fed9f6f27ccdc06e0ed0e6a0bd434a8039c01fb
  "app/lib/good_flows_web/schemas/specs_snapshot_upload_response.ex": 813da66c0f2eb57daeb4b2be57e8f492191e6af677bb55ff88c58f04ea89b803
  "app/lib/good_flows_web/schemas/stored_change_conflict_response.ex": b9287ae4c3ad09ecb21b167998af86028f53867015e8a55685875396a0e177d0
  "app/lib/good_flows_web/schemas/stored_change_list_response.ex": 9e159eccc846cf887178a1fe0d68fd6aa0d53434cd582e5219681cf4f8726a76
  "app/lib/good_flows_web/schemas/stored_change_validate_request.ex": ed5e948aac8f7e4d225b7b0f82e2a5cf0208b42e07c71fd0b9b915bad7cbb80e
  "app/lib/good_flows_web/schemas/stored_change_validation.ex": 4ce8cc63d9c7b1382f253e8f60e190c85ad8babcbf4b9d44fd056ebc527ce30a
  "app/lib/good_flows_web/schemas/stored_change_validation_response.ex": b1e28d6e34341c7a72b9672b95df17a3e8c93ea915d6d566017c0565cf881454
  "app/lib/good_flows_web/schemas/stored_change_version.ex": 6d76ae856d106a44167f25cdf412a865a15ace80b382c5b2326af4ed91afadc2
  "app/lib/good_flows_web/schemas/stored_change_version_list_response.ex": 69e52a8b97e800fe437ba6d5d0fa8f20a9bd477602452d19a26e1c42207fffa5
  "app/priv/repo/migrations/20261208170000_create_specs_snapshots.exs": 7ae8c27c7d8598ea5f0b2a0bd24b8a0a4318e367cdd40ae841338ad26f7c63fe
  "app/priv/repo/migrations/20261208180000_add_validation_to_stored_changes.exs": 01daab14974e3bd4c5c29ff232843d85f7743a0025d867ffb6bf663415d0eeac
  "app/test/good_flows/migrations/create_projects_migration_test.exs": ff1aef40f52004938217bef0695f5f2449d4c67d295800b0efc0b620ea4356c5
  "app/test/good_flows/specs_snapshots_test.exs": 0c34ba3ac48bc28d3a8556167b5c2fcb6c8f7f3c9482dfbe16c54f3c73b5efa8
  "app/test/good_flows/stored_changes/validator_test.exs": 8b585ecfaa70533abc5258973648da0e84ee1989c3f06e272c8924a06abf559c
  "app/test/good_flows/stored_changes_concurrency_test.exs": 22e10c74864943e8fc7f1d8bcfec16c1bd73b50a490b4cd0c60dc43514ff5fea
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": b300bb13581d6463c1950ac53660986361ed32295ffe76ed6fc5c1e5bc882f8a
  "app/test/good_flows_web/controllers/api/v1/scenario_set_controller_test.exs": 0432173b4eb991a206bce0092ac0eafce0a6308f4ad25e34d6c194d1264439a0
  "app/test/good_flows_web/controllers/api/v1/specs_snapshot_controller_test.exs": 3b684bd713b1ad6fd3cd1c1654699cd38e4f2ab170083a4e9adea3a3575d4538
  "app/test/good_flows_web/controllers/api/v1/stored_change_artifact_test.exs": acdda6f93ca8c56bdc0538a9d96fa4d96d0a23f40a2c81a113a6beb9e0331582
  "app/test/good_flows_web/controllers/api/v1/stored_change_controller_test.exs": 11dd5f776a1cb80f4a392e86b03349cb22057363f0db73853298c74da5a1c7b1
  "app/test/good_flows_web/controllers/api/v1/stored_change_state_test.exs": cb59777bd7a9cdfad61b4b2ac1e8a1079eef3f1585ea808dfc8ed47b54277040
  "app/test/good_flows_web/controllers/api/v1/stored_change_validation_failure_test.exs": 824074a585b0135e8753ad8fb70b7878a263353a818638bcafd0e442d693b22b
  "app/test/good_flows_web/controllers/api/v1/stored_change_validation_speed_test.exs": 0c1669051ce0f16121b35a31be9a63278eda32ed8209a46b9c7ccac444bc3beb
  "app/test/good_flows_web/controllers/api/v1/stored_change_validation_test.exs": 7ab64adf4599cdf77f99bb7acb8cabd8354ab2c77631fc6e4dc848b905cae3b7
  "app/test/good_flows_web/live/change_request_live_test.exs": c94806c17292a76af7801e9af0d7a731cd5d861174c9ce6a3d585b76d9e039f0
  "app/test/good_flows_web/live/stored_change_live_test.exs": 107636a5992b8e79552a9a98886d75dc655d0c1ac9575afac78a0bbfdcc16c71
  "app/test/support/change_validation_fixture.ex": cfe15fd5cf5ee7e7e1583ce67b431fe691bae9441ac5b885497ef61b88de7567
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
  "app/test/support/fixtures/stored_change_fixtures.ex": 35e7cae6e6e745ad64e3066e52020ca2eefff09a66ffeceec18e5bf0ff06233e
open:
  - "Events have a fixed shape | question | .goodflows/build/add-server-change-validation/preflight-1.md | Merging origin/main brought in add-releases-and-deployments, which added `release_published` and `deployment_status_changed` to this durable requirement's type list (THEN) and to the null-actor list (WHEN). This change's MODIFIED copy of the requirement (Refs: D18, a by:user decision) predates that and lists neither, so archiving it would drop both types from goodflows/specs/project-events/spec.md although main's code still emits them. Should the delta be updated to keep both types, adding `specs_uploaded` alongside them? | Recommend: yes, THEN lists `... change_deleted, release_published, deployment_status_changed and specs_uploaded`, and WHEN lists `change_created, change_pushed, change_state_changed, change_deleted, release_published, deployment_status_changed or specs_uploaded`; nothing D18 answered changes"
  - "A project's specs snapshot is uploaded and read | question | .goodflows/build/add-server-change-validation/build-1.md | \"An upload SHALL NOT wait on or block pushes and moves\" conflicts with writing specs_uploaded in the upload's transaction, which takes the project event feed's commit-order lock that pushes and moves also take; is that brief wait on the feed lock acceptable? | Recommend: yes, add \"apart from the project event feed's commit-order lock, which every recorded event takes\" to the requirement"
  - "Gates validate the latest version again | question | .goodflows/build/add-server-change-validation/verify-review-1.md | A change approved before this deploy has no approval snapshot, so if it has spec deltas its archive push is refused with 409 change_invalid until someone uploads the project's specs with PUT /specs; no CLI uploads specs yet (N1), and D5, D9 and D19 (by: user) require this behavior. Keep it and make \"upload each project's specs with PUT /specs at deploy\" a rollout step, or exempt pre-deploy approvals from the archive gate? | Recommend: keep the behavior (exempting would let a gate pass a change it could not check, anti-goal A3) and upload every project's specs with PUT /specs right after deploy, before any archive push"
  - "test app/test/good_flows_web/controllers/api/v1/specs_snapshot_controller_test.exs::the snapshot current when a validation starts is the last committed upload | question | .goodflows/build/add-server-change-validation/verify-review-1.md | gs-review rates this test a duplicate of the \"404 before any upload, 201, byte-exact read, 200 unchanged, same commit replaces\" test, which already checks through GET that the last upload is current. Delete it? | Recommend: yes, delete it"
  - "Every stored version is validated with the server's change rules | question | .goodflows/build/add-server-change-validation/fix-1.md | The validation slot pool is node-wide with no per-account limit, so one account flooding POST /changes/validate can make other accounts' pushes store \"could not finish\" and their gated moves and archive pushes answer 503. A per-account cap adds a 503 that D30 (by: user) does not describe. Add one? | Recommend: yes, add to D30 and the requirement: \"One account SHALL hold at most half of the node's validation slots (at least 1); a validation that cannot start because its account holds that many counts as could not finish\""
  - "Gates validate the latest version again | question | .goodflows/build/add-server-change-validation/verify-bars-2.md | The fix round added D37 (by: agent) to this requirement: \"An archive push it passes only against the approval snapshot SHALL store the result against that snapshot, with that snapshot's `specs_commit`.\" The code already does this, but it sets stored data and a response value, and the change's door is one_way, so a person confirms it. Keep D37 as written? | Recommend: yes, keep it as written"
  - "archive push re-check cap | question | .goodflows/build/add-server-change-validation/verify-drift-3.md | Fix round 2 made an archive push validate again when the change's approval snapshot changes before the gate takes the locks, against the change and snapshot current at that moment, at most 3 runs, then 503 validation_unfinished with retry-after. No requirement states this 503 cause (\"could not finish\" is over 5 s or a failure, D15/D30, by: user), and the door is one_way. Add it to \"Gates validate the latest version again\"? | Recommend: yes, append \"When the change's approval snapshot changes between an archive push's validation and the gate taking effect, the push SHALL be validated again against the change and the specs snapshot current then, at most 3 runs in all; an archive push still not settled after that SHALL count as a gate whose validation cannot finish.\" and add a test that drives the cap"
  - "validator message wording | question | .goodflows/build/add-server-change-validation/verify-bars-4.md | Three fix rounds (fix-1 F6, fix-2 G4, fix-3 H1) added next steps to validator messages, and each verify round found more. Seven remain without one: front matter \"is not valid YAML\" and \"has a duplicate key\" (doesn't name the key), and links \"threads[0] is invalid\", \"tickets[0] has invalid format\", \"can't be blank\", \"is too long\", \"has an unknown field\" (doesn't name the field). The left_to_builder bar says every error names what to do next. Fix these seven in validator.ex (keeping the shared FrontMatter/Shape modules unchanged), or accept them as they are? | Recommend: fix them in the next run, with full-text assertions in validator_test.exs"
---

# Verification: add-server-change-validation

Fifteen verifier reports checked the branch (git diff 79ece0bf plus untracked files) over four rounds, before and after fix rounds 1 to 3. Eight subjects wait on a person and are listed under `open`. The change is not archived.

## What each verifier checked

- **Bars (verify-bars-1 to 4).** Each round diffed change-approved.md against change.md and found only the added `by: agent` decisions D35 to D37. The code follows every `by: user` decision traced, non-goals N1 and N2 were not built, and anti-goals A1 to A3 hold. Round 1 measured "Validation stays fast" on an isolated server: a median push of 113.7 ms against the 200 ms bar, and a 100-file push against a 500-file snapshot in 540 ms against the 2 s bar. Rounds 2 to 4 confirmed the fixes for findings F1 to F7, G1 to G4 and H1. Round 4 read every validator message and found seven that still give no next step, which is now an open question.
- **Drift (verify-drift-1 to 3).** Each round walked the behaviors the code has and matched each one to a requirement in the four deltas. Round 1 measured the speed bars again (median 124.2 ms, limits case 578.3 ms). Rounds 2 and 3 ran the validation, failure, validator and concurrency tests on their own database (52 and 54 tests, 0 failures). Round 3 found that the archive push's 3-run re-check cap has no requirement, which is now an open question.
- **QA (verify-qa-1 to 4).** Each round drove all 13 Must scenarios in qa-scenarios.md on a fresh isolated server through the verify-goodflows skill, and all 13 passed every round. `goodflows cr validate` accepted each run folder. Scenario 12 measured a median push of 115.9 ms and a limits-case push of 0.444 s in round 3.
- **Review (verify-review-1).** It turned gs-review's five Should-fix findings into rows after re-reading the code: the 500 on a body that is not an object, the node-wide slot pool, two missing gate tests, and archive pushes for changes approved before deploy. It also flagged one duplicate test. Fix round 1 fixed the code findings, and the rest are open questions.
- **Spec (verify-spec-1 to 3).** Each round checked every delta requirement against the code. Round 1 ran 236 tests on the change's test files and the slow speed tests (0 failures) and measured the speed bars (median 120 ms, limits case 576 ms). Rounds 2 and 3 confirmed that the F and G fixes match the requirement text.

## Not verified

- QA scenario 14 was `not_run` in all four QA rounds. It is a Should scenario that needs the upgrade launch, and no round drove it.
- The QA rounds did not run `mix test`, because other verifiers shared the checkout's build. The full gate (`goodflows run ci --env orb`) ran at close and passed all 8 jobs.
- verify-qa-3 could not reach an archive push through the API, because only the change request flow moves a change to `in_progress`. The G2 race is covered only by fix-2's concurrency test.
- verify-bars-2, verify-bars-3 and verify-spec-3 did not repeat the builder's mutation checks, because their tasks allowed no edits. They judged from the assertions whether each test would fail on a wrong implementation.
