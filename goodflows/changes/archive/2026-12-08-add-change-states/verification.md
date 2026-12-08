---
format: goodflows-verification/1
change: add-change-states
base: 045702229ec8faf6785771cc7d8fb3d394adbd3d
deltas:
  "change-artifacts": 07cccbde69d65a3299c8101c83f8d926f62f6ea7e0f29490366144de4a355b63
  "change-request-dashboard": a5c0da3136f058c3785f57adfd6073032fc65bc33881dcb2ee068e3bef07a67b
  "project-events": 9c9eab0331f592e5f6d55112046e9181fad8f1b1e79afad88836561b8b33c6f2
  "qa-scenario-sets": 2110ce438a5acc5dc3c22b48a950bbe943e00c1773fc83aad939f9d1ee42cbf4
  "stored-changes": 40c1999fecba530f36fc18264aef003d85ad876de7fd533f0c2e5cf45e8fbc0c
  "stored-changes-dashboard": 4b398d44e10b9d2607e308c19744404fd19bc00ef0335cbda6395da289a99f0c
files:
  ".agents/skills/verify-goodflows/SKILL.md": a86b4f979ca0c2d9b0cc1ae0b812d94d6df0f4925fb9cfafbb1b569a84006dd3
  ".agents/skills/verify-goodflows/features/stored-changes-api.md": 19a893d44d88317cd20338ddcf0720775447c111c71792827089f2fc06a8793a
  ".agents/skills/verify-goodflows/features/stored-changes-dashboard.md": 4f4d9e489b884ce359de5b255ef51d4cce8fb7fa0de508c987a8eea22dd19e3e
  ".agents/skills/verify-goodflows/features/verify-runs-api.md": 05cd9140235aeff4a0cb213eaaed15064ce1d053808e3c54d43a23da5d97952f
  ".agents/skills/verify-goodflows/scripts/control-goodflows": f88b99fc5231e306733c4ed7cc607bc66b0050317bfff87693a14dc906182395
  ".agents/skills/verify-goodflows/scripts/object-store": 729f71abe1bea0a49f570d7b8e8cd27c189fdc462d9d113c525dcc0871c7ec7a
  "app/lib/good_flows/project_events.ex": cdbb517dc1ee149b00165769907542326fec9df8d8e04ef4982e66bad1f0d628
  "app/lib/good_flows/scenario_sets.ex": 822a3a655cd6515477561bc863dfe696c0e790fc2a987df340c4efceb42b7f11
  "app/lib/good_flows/scenario_sets/decision.ex": faf92d4eed86b807abe63c00d0fc4b64519f72665fc1bb37d4550e0dff6604eb
  "app/lib/good_flows/stored_changes.ex": 17382399c91ee64f72aaf1ed74db41e8405fbf772695a4cac3df45994444c68e
  "app/lib/good_flows/stored_changes/change.ex": 9f7a374de4694aa4eb9547b14d598044d6cd222ef262bba2d9ae33f2903a5045
  "app/lib/good_flows/stored_changes/push.ex": 2d815f7b59471bb9789719a7296932f6ef8b014cd5e971a38b5d3530e4975285
  "app/lib/good_flows/stored_changes/transition.ex": 367a1fd378c98b84b0f0a374014ea92413ea89a81f0bed87ce3ce484b6aaa881
  "app/lib/good_flows/stored_changes/version.ex": 590b5cabdfeba9810d7382eb2da9db3f6f383806090539012f6a8e3970b4c6c0
  "app/lib/good_flows_web/components/stored_change_components.ex": e04f0247d26ef4c5d56d29f903cafa46fe8a1af778ba857fdf87103b6f6d347d
  "app/lib/good_flows_web/controllers/api/v1/scenario_set_controller.ex": a447c5c01dff7c3511d4e5c5954ede33c124b97c733fcc58f9f45d9554d0e9df
  "app/lib/good_flows_web/controllers/api/v1/stored_change_controller.ex": e53db89894478a50837d2837a44fd8c38f728da22c4baa73a15c3c8cdcc219c4
  "app/lib/good_flows_web/controllers/api/v1/stored_change_json.ex": 7e348b3f40c99b037847d055ab3f538ee9dbe8c976faf48c45530e17c8aaa338
  "app/lib/good_flows_web/controllers/fallback_controller.ex": 5af4cf01761382b9224c83d79a60e73960f82492f04da628c237d17e9824120d
  "app/lib/good_flows_web/live/change_request_live/show.ex": 6060ef4efb149a108fe4cf9a8da57c03c17fe7c3990b8a6b64516dc132ba849d
  "app/lib/good_flows_web/live/project_live/show.ex": 0588cf3816a2ae5ceea4b6ae83694a489decf1ddb636cd28540ee92591c72716
  "app/lib/good_flows_web/live/stored_change_live/index.ex": 0e9cc3669bb07480d6c36d57c18978c17280f9932013d59bede07a00cc35f2e8
  "app/lib/good_flows_web/live/stored_change_live/show.ex": f29e3e86c98c692d10593c40258fb890a95fde1997844adff3a7a8dac5a6357a
  "app/lib/good_flows_web/plugs/body_parsers.ex": dc2675873e82e17b0dc37a469493027afafdf9dab6b43c4f46234786a13f1524
  "app/lib/good_flows_web/router.ex": 6277a280f023133276e6e8b9d8f4d161432891c3976530a31be9af18c3ca2b81
  "app/lib/good_flows_web/schemas/project_event.ex": 4e6e135fd86ab1532b90bc1131314c06c323eb0aa39762c3bd94b9a1c306fbe5
  "app/lib/good_flows_web/schemas/scenario_set_upload_request.ex": db51ed4301735d05ca5580c443b228e6ad2e9c69e8fc3cdd0728a248984a98f5
  "app/lib/good_flows_web/schemas/scenario_set_version.ex": 663ba6660065e00fd4c642823e3bbde50d0c15ba0ab0b362a92c3b89304f4c2c
  "app/lib/good_flows_web/schemas/stored_change_archived_response.ex": null
  "app/lib/good_flows_web/schemas/stored_change_conflict_response.ex": dc38f3a6d05c0af2431656ae4dfe86b1c145c75fd53d75565a479bb7cc93e333
  "app/lib/good_flows_web/schemas/stored_change_create_request.ex": 8033c50a82daaaf18de4eca1b2597b27306e7cfd7e3cd29f3e75ae9b2c055b0d
  "app/lib/good_flows_web/schemas/stored_change_list_response.ex": 6779e019e27a4dd1a30de42fe02f3c4a90dcf19a337b82c4eec8642c8559112f
  "app/lib/good_flows_web/schemas/stored_change_move_request.ex": 31b4556bf72359ce53e38d8b943171c5f6f6375a31f8e986b3a23f4197e62548
  "app/lib/good_flows_web/schemas/stored_change_push_request.ex": c12deb955b98f37efa3bc4803c8713787a5131e8000ad5b6c76d9e1a0bbe4ca7
  "app/lib/good_flows_web/schemas/stored_change_push_response.ex": 8e54556c3daceef1a2aa32230eeaf446c45905169b3e63cece3db6dc94252192
  "app/lib/good_flows_web/schemas/stored_change_response.ex": 5b0cbedba73f864c2124e71180f1a227a7f87198fb0667be00da4ead3d93d222
  "app/lib/good_flows_web/schemas/stored_change_state.ex": 3492211a5bec3c3a87387b2f3f7c7c8c4748d6adb8e0009e8b9f6037df982356
  "app/lib/good_flows_web/schemas/stored_change_state_response.ex": 129a3cad6eab21f5608c382b55f78828002e5875af421c3db0c6a93ad721f184
  "app/lib/good_flows_web/schemas/stored_change_transition_list_response.ex": 90b87a0d00bd85a4ee020e9eae5014f75621ae25f5530b73e77b8b2b539dae7c
  "app/lib/good_flows_web/schemas/stored_change_version.ex": f6a3eef443c069d7abc55b245a2e8af6875b8edf18a439d185954b74cca81a2a
  "app/lib/good_flows_web/schemas/stored_change_version_list_response.ex": a624b034fb58197b2eace03eb436e7764848e25f83304df825b62a38959527b6
  "app/lib/good_flows_web/schemas/stored_change_version_response.ex": 687d6a0b9115dbe316cd388420d35e46cf746970ad747397c5824b84406df7d1
  "app/priv/repo/migrations/20261208100000_add_states_to_stored_changes.exs": ade13e2c0ab5544c4c713cb0275dd29c61e53f26c87dad6ef4c74d428ed4d2c8
  "app/test/good_flows/migrations/add_states_to_stored_changes_migration_test.exs": 0a7697285afdaaceb7ea6de110caf8e6a060bcdfad19761d9905f29db23f4309
  "app/test/good_flows/migrations/create_projects_migration_test.exs": 646e981afb75b48452143f9691b07392536bfab34394cb4e8baa0b5f612535d3
  "app/test/good_flows/stored_changes_concurrency_test.exs": 3584eb8476644d3fc96469932ba67b74dd29927503ebaf9348b8499468acc577
  "app/test/good_flows_web/account_dashboard_routing_test.exs": c22a3eef7e6b07b87abcd5b5efeae56c423dd1e1a33fc73b7f9f69f962dfd68f
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": 6bf8a8ba2c523a227d5dca4b8207eaa2ef98ba01277ffb0cb0a57674dc67a7de
  "app/test/good_flows_web/controllers/api/v1/scenario_set_controller_test.exs": 041e5f6125b7cb05eddbb6bbbbae73c31077304ed70cce0d7dfa39f88ea749e2
  "app/test/good_flows_web/controllers/api/v1/stored_change_artifact_test.exs": b23eb5c2a0b287bdca02d9f41d50c2af032cac793b2035425241cb2a7bd26363
  "app/test/good_flows_web/controllers/api/v1/stored_change_controller_test.exs": df67427a9cdd4619f17fbbb4d21b974f55adf165a5fff21352874242f717ebf4
  "app/test/good_flows_web/controllers/api/v1/stored_change_state_test.exs": b300a41985306b688797c736c909ccb39801e631ecdf13ab3afa5ef656445b46
  "app/test/good_flows_web/live/change_request_live_test.exs": 32d9dd5d34d565498c5a8c8df70ffa7cb1a2d31a98e9ec81e9dc31cea234ccbf
  "app/test/good_flows_web/live/project_live/show_test.exs": a0c586f32e4f10a01889a6a46f9a26ed22bf8766c8cb7ecf5ef6075307ee6226
  "app/test/good_flows_web/live/stored_change_live_test.exs": 52657dbfdfbf2b7319a1773c9d06a3da1340740536905832d1d51f4659a25108
  "app/test/good_flows_web/stored_change_artifact_hygiene_test.exs": 6368e95a4b728ec0b19c04cbdaf0ebd9ec08f37486152bc20b21d7bc8d6d053f
  "app/test/support/fixtures/stored_change_fixtures.ex": f256e211c3424656d338e27fa6c8af032bdae38aaff6185cf8ef118c6ec0e4e7
open: []
---

# Verification of add-change-states

The full check gate, `goodflows run ci --env orb`, passed all eight jobs (compile, test, deps, format, credo, doctor, sobelow and dialyzer) on the working tree before this record was written, both at the first close and again after the review answers were built. `goodflows change validate add-change-states` reported the change ok, with two size warnings and no errors.

The spec check (verify-spec-1) read the whole branch against the five spec deltas and found every added and modified requirement built as written: creating a change in Backlog, pushes that name their base version, moves among the states before In progress, the approving move and approver policy, the push that sends a Ready for agent change back, the locks and the archive push, the transitions read, the migration of changes stored before states, the state-filtered list (measured at about 40 to 50 ms at 10,000 changes), the commit-time recheck of pending pushes, and an intent set approved from the change. It raised no rows.

The drift check (verify-drift-1) read the code against the change and the durable specs. It found that the create answer always listed no change requests, that the move body was stricter than the requirement said, and that a repeated commit reports the change's current state rather than the first commit's answer. The first two were fixed (the create answer now lists linked change requests, and the move requirement now states the exact body under D49); the third is held for a person.

The decisions and bars check (verify-bars-1) confirmed the build edited no decision a person made, added only agent decisions recorded as found while building, and kept every goal and anti-goal. It asked for stronger tests of refused moves out of In progress, In review and Done and of the clearing of an approval on a move to Abandoned, and for error details whose next step is one the API accepts. All four were fixed.

The QA run (verify-qa-1) drove all eighteen scenarios in qa-scenarios.md against an isolated server with the verify-goodflows skill, including the 10,000-change list and the changes stored before states, and every one passed. It reported that the verify skill's stored-changes recipes still described the old API and dashboard; both recipes were rewritten.

The production-risk review (gs-review-1) ran its specialist roles over the diff. It confirmed that the migration drops the old status columns in the same release, which is held for a person to decide, and that the verify recipes were stale, which was fixed. It also proposed deleting a duplicate OpenAPI test, which is held for a person.

The repair checks (verify-repair-2, verify-repair-3 and verify-repair-4) confirmed each fix against its finding and the tests that pin it. They found that the version-conflict detail for a change with no version first named version 0, which the API refuses, and then named a push that an abandoned change refuses; the final wording names only steps the API accepts in every state that reaches it, and a test follows each step. They also flagged that D49 narrows a wire contract on a one-way change, which is held for a person to confirm.

The second QA run (verify-qa-2) drove scenarios 4, 5 and 8 again after the repairs and drove the rewritten stored-changes API and dashboard recipes live, which settles the earlier not_verified row about those recipes. All passed; its two suggestions about message wording and the recipe's push precondition were fixed.

No check is outstanding as not_verified. The production-risk review's second opinion ran on a generic subagent, because no other model's CLI was installed in the orb.

The five questions held for a person were answered by tbrewer and recorded as D49 to D52, after which the change was approved again. D49 confirms the move body as written. D50 keeps the old status columns nullable and unused instead of dropping them. D51 labels a change approval on the change request page with the member who made the approving move. D52 has a repeated commit answer with the first commit's version and the change's current state. The duplicate OpenAPI test was deleted.

The answers check (verify-answers-5) read everything since the first close against the re-approved change. It found D50, D51 and D52 built as their requirements read, the re-approved change.md identical to the approved copy, and the new tests failing on the wrong implementations they target. It asked for a migration test that runs down over rows the new release wrote, which was added and seen to fail with down broken on purpose. Its other two suggestions need no change in this change: new rows carry a null status, and the stored-changes wording on repeated commits can be tightened at the next spec edit.

The third QA run (verify-qa-5) drove scenarios 13, 19 and 20 on isolated servers. Scenario 13 upgraded a database the previous release had filled and showed the old status values kept in nullable columns beside the new states. Scenario 19 showed the change request page naming the mover, not the pusher. Scenario 20 showed a repeated commit answering with the first commit's version and the change's current state. All three passed. Its rollback probe found that the previous release cannot read rows the new release writes, such as a change created without a version. The migration's moduledoc now states that limit: a rollback reads the rows the migration converted, not rows the new release wrote.

No question is open and no check is outstanding as not_verified.
