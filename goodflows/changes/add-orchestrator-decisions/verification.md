---
format: goodflows-verification/1
change: add-orchestrator-decisions
base: 7eca3ffec3b2024d5cc9de7a3ad12426c286eaac
deltas:
  "change-request-dashboard": 4dfb66bb7fac124d47d04f5d2b437922e3595d749ec47270e032112d25ba344d
  "change-request-review": bbaf2a677a0f77885d5acdf4be835024e75ce46aa165f883bde6253f7f1e4b48
  "orchestrator-decisions": 3d175e5a3ae04b98d69e983bd58e6fd296ba16cc8600dabfaa19cf4ac24f5f44
  "project-events": bfc3c6a721ddd0eb5f8377e73e44ea810c8484e8fceba8f7ccb7d5d3cf85b669
  "qa-scenario-sets": 471f4a2a8d7a50c77b3626ec154526ea5cc2e93dc3f2681e879b33d3f4348747
  "review-policy": 88fc37c04d36de68d15617a77a6e572af558d270bbd372bee8427dec41215678
  "stored-changes": 87bd57d7aba39b6847e476f5e6a90c57055dcfe11452cd0066467e33afa801a2
  "stored-changes-dashboard": 3914f23f75d639e4910e355cdf9a0bd300a1c5cee842b537f600d18aa6fb6775
files:
  ".agents/README.md": e3e56d40df5d6b87bda7acf758a5f30d6d5c92afaac5c81481b2c4ca24bf8479
  ".agents/skills/verify-goodflows/SKILL.md": 55b559a27c943563d359c871c0f2ca0abe4825d650707c3e3c29cd35c476f912
  ".agents/skills/verify-goodflows/features/README.md": ba92426f6a61f53388b282e19b0bd30b7b29dac23ec462266db1ecf3f63646f6
  ".agents/skills/verify-goodflows/scripts/control-goodflows": fe0b31bac308aff993d0b258ede9d70b2bac1c784da396e911956933735d5feb
  ".agents/tests/control-goodflows.test.sh": 6d95033e7198e3ff7c4989ef57b91c84ae85a052c0014b1d0b966e2da2b719bc
  "app/lib/good_flows/orchestrator_decisions.ex": 1e34622f1a4489b1ea673b470cc7731ae8eb98302c4f3963840e0acf96f6eb76
  "app/lib/good_flows/orchestrator_decisions/merge_approval.ex": 28c69ce3ed2fc2bfc4fb35832cd617749c015028971ea53b991b4209db0d01fe
  "app/lib/good_flows/orchestrator_decisions/question.ex": db8230802535cf3e3c9af7e2f2c63ac15940ae8fd01e886bf593d74942d0cb91
  "app/lib/good_flows/project_events.ex": f4abb718f7be809a774c48d89490c2f663f9fc516a6c1480e2e9b153bb95dcd6
  "app/lib/good_flows/review.ex": 4e3d6d1b77755bd71ef4901571326445616271f0ea7421a3094e71a13a5381e1
  "app/lib/good_flows/review/items.ex": 1ff3c82821ef4989caaa56867f7bf2cbaba94913175363fc1cc08833b7ce8306
  "app/lib/good_flows/review_policies.ex": db78687defadd51c89703db27687d4a19714428913a38c4282927519211b35b5
  "app/lib/good_flows/review_policies/document.ex": 50ba809e764cc34d3fbb235e18f1e2d2aaffc148b5755c64b3eb851ceee88c82
  "app/lib/good_flows/review_policies/orchestrator.ex": 71e54198f6e0ce1af5826f969dd9f024c2effe2f90d5dd4e3cb27848e4eda108
  "app/lib/good_flows/scenario_sets.ex": eccfd446ba11f6bc19fef5498e7ac9cc5517ba573686189613c5bc9ea7b7bad4
  "app/lib/good_flows/stored_changes.ex": afb42b323e7c52dd6626ba2ecb7270863aeae2987e3aefd8113e329a81a1ff1f
  "app/lib/good_flows_web/api_spec.ex": 3699a3a0387bba94206057a57f17544b3f457fe33c05b8d8cf9d19a7a4d0d3c5
  "app/lib/good_flows_web/api_version.ex": 00a7a05c1367df1dce62902ecbbaebd865a4c84e77fb47118b8e793d9e9b4c75
  "app/lib/good_flows_web/controllers/api/v1/merge_approval_controller.ex": fdbd81a4162d1d7c207ca7c01799a5710662a890bf08b95cad274021ad325e80
  "app/lib/good_flows_web/controllers/api/v1/merge_approval_json.ex": 407c24fc81c123ac78e9a85755825a28086e3f0fefdf8b35f8ed09e4b79418c0
  "app/lib/good_flows_web/controllers/api/v1/orchestrator_decision_operations.ex": d9c26fff606c765ff087ce741044677d16a57ad859e3924fbf93eb6579dd6832
  "app/lib/good_flows_web/controllers/api/v1/question_controller.ex": da7fccc50e82bb63e56e645d16aeebc2a98c4fd64bd688f0209b1db26e01f186
  "app/lib/good_flows_web/controllers/api/v1/question_json.ex": 32679bbbef82d5f953acd9bf898c710edb2cb7165418acb9d8fdcf036e0c80fc
  "app/lib/good_flows_web/controllers/api/v1/review_controller.ex": 85dfd1c432bb41d04eedbd3a4926aed8c882c750e733a8a83853dda954241877
  "app/lib/good_flows_web/controllers/api/v1/review_policy_controller.ex": 1bf3ea6a03ea3ceaf561542f7dc0a3c7ac667e071da2c641f7d1329621828a35
  "app/lib/good_flows_web/controllers/api/v1/review_policy_json.ex": 34f10302b6634e3c428527d8f2563ae85760ad4a2e3bfe7a3942e50c4d3176b0
  "app/lib/good_flows_web/controllers/api/v1/scenario_set_controller.ex": 7c1ce5d52efa4b2f5d713707da8dca35b6d7b50064d54bbba8e34f0e07875981
  "app/lib/good_flows_web/controllers/api/v1/stored_change_controller.ex": 66c923638f932b4cf6e1e8f470d1643ca38e2ff35880288bbcafa2f557d3703a
  "app/lib/good_flows_web/controllers/fallback_controller.ex": e68aa2311d75bfd759eecdc116f8582b5871ded3a35e149c3652a777370ff052
  "app/lib/good_flows_web/live/change_request_live/show.ex": 6112d8adc9669ad0d5907e2e74d795bb1d8426eef25cda776e4847f8a1dafda0
  "app/lib/good_flows_web/live/review_policy_live/show.ex": 800809aae6d233b4a73d24192f9e7df5a6de9bf10860503f947717d808d98653
  "app/lib/good_flows_web/live/stored_change_live/actions.ex": 7895139aa288da4bb850391833f356a0c55cf392c003ec5ed9304ec1fd2ff0df
  "app/lib/good_flows_web/mcp/tools.ex": 333e240f52b5d386b0862327fba592bd27122381589dbf72efdc4d818a760b11
  "app/lib/good_flows_web/plugs/body_parsers.ex": ee1ed3841b0a1c32a1c21e4660bcf7a9d57071a53373b04859ef8debe239ae44
  "app/lib/good_flows_web/router.ex": 28eae0d584aa70758c5b9f88aeca1165cba5bee205cc701820b281d2c9805dd9
  "app/lib/good_flows_web/schemas/decision_conflict_response.ex": d7c9d1966fdedddc699cfd1e597e747f286f079861df19b2d1472a2db1f8379d
  "app/lib/good_flows_web/schemas/decision_forbidden_response.ex": 610aed746757387cc83b1a435bd13a7b754cfbe32f5f9c7f01a2c15385d501a4
  "app/lib/good_flows_web/schemas/decision_maker.ex": dd9dfc862f64fc44ee6918665b7b17ae239f270188000d6b2e5eaf4214255592
  "app/lib/good_flows_web/schemas/merge_approval_request.ex": 810d669f3ccf90d7698b55b61d2d0d899a4de94591fc184c78f3b5dc3c10db50
  "app/lib/good_flows_web/schemas/merge_approval_response.ex": d33708b4916a61b797154a4487afa541de12ee23ff99187a9de7a8c5cacd0041
  "app/lib/good_flows_web/schemas/project_event.ex": f3e1b37b75e17a7b3d6ed9fee6157f9be18517cf6f436b1773d7e26d60ccb056
  "app/lib/good_flows_web/schemas/question.ex": c9a514d7ff5ad58973367705079cae0e20001f16fa384b4989d9dcdea8bab833
  "app/lib/good_flows_web/schemas/question_answer_request.ex": 42f22ee939c516fad419e900344ac78ceabb406fa3f83113091688eb87ed69fc
  "app/lib/good_flows_web/schemas/question_list_response.ex": b302772ee3068739401efe1143e044be87668fca7babb85fb1b6f020d06bfe9d
  "app/lib/good_flows_web/schemas/question_request.ex": b7d1042508051a8a51f5c91586ea18a78ac62ba0c17180b323622785c49bc11a
  "app/lib/good_flows_web/schemas/question_response.ex": dea8f2fe7bf0de760fa1774f210e7f74ebf4244745f721f50683effcbf70ca76
  "app/lib/good_flows_web/schemas/review_policy_document.ex": 1e9b59ab9a80ea8c9b88b33019fcaab70460f7e67ff5524cc2dcb42f4abb0576
  "app/lib/good_flows_web/schemas/review_policy_version.ex": e72addcbd2027bfe81b1cee24d25df2d09cf7103aa4fef37ab6d2f818c87965f
  "app/priv/repo/migrations/20261229230000_create_orchestrator_decisions.exs": c86fbd1f5fdd9497c3df745ee9761dcfbec337cfe1b1bde4b3eafd71609a67f6
  "app/priv/repo/seeds.exs": 3c6dfb97f4b8105e811abe406108f259bd4e30e2109b86987b5e167fed6b1c08
  "app/test/good_flows/mcp/mcp_tools_test.exs": cddacfa3bb1ad2a08816135bdcd7de44f87213471e8825d37d0d780c5e326e91
  "app/test/good_flows/migrations/create_projects_migration_test.exs": 716b21f358e0cfbe585b6243e3cb9ba5ba1f3028a1092aa4229074fce3208bb6
  "app/test/good_flows/orchestrator_decisions_concurrency_test.exs": c7536ac3038be4ed781d0638980aa2022cbb711b2c33bf824396d438b929a927
  "app/test/good_flows/review/items_test.exs": f4aceb7dbde79f818049c2fc2c5052a2f0e6374404b891aec119b5d081014677
  "app/test/good_flows/review_policies/document_test.exs": d2d8124e2e38099691aa1121167e00103544677eae1d5dc662bdc50f59f0004c
  "app/test/good_flows/review_policies/orchestrator_test.exs": f9e51df5f1ab47ab69cf698512bf0c0582af9ecd6f43dfab8e7463949403e0a3
  "app/test/good_flows/stored_changes_concurrency_test.exs": d1a541903b73a5021cba0e3f1dfb2081d9b9fb5c53a19f9d9143c25324c7f90a
  "app/test/good_flows_web/controllers/api/v1/merge_resolution_test.exs": be4f28dd4474ba298e0d44d2dcac642ef6f0c850441e13214cb64038eb76e2fb
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": 02de46acda2da28cab8add17fc089d4d661f536095e0761bbbb3728aa6e04b68
  "app/test/good_flows_web/controllers/api/v1/orchestrator_decision_events_test.exs": 9379c6f6601e74fa28678e7bec6702312a5f8a8efca9846e9136f23c254900c1
  "app/test/good_flows_web/controllers/api/v1/orchestrator_decisions_test.exs": 36bf237f3526ffb67976eed99507b7d82041814bbaa36566b163c77a06a8cc38
  "app/test/good_flows_web/controllers/api/v1/orchestrator_review_answers_test.exs": bdab515383ed074cdd7b6151e5c1f4c56f8cffd7319ee8496daf41b2475a4929
  "app/test/good_flows_web/controllers/api/v1/review_policy_controller_test.exs": a76dc4e5838f86c8d83c5702ab958faded536f8ea152bb4e66139ef267b872ef
  "app/test/good_flows_web/controllers/api/v1/scenario_set_controller_test.exs": 5410e8779a12fb403510e84705dfadfbe52743ec52e5dbbf572678ef43d9a24c
  "app/test/good_flows_web/controllers/api/v1/stored_change_state_test.exs": ee53f0c4d3c1af58366defde45390604176a2d28073ec57a9748994b0c93ed87
  "app/test/good_flows_web/controllers/api/v1/version_controller_test.exs": fdb4bfdbf29f03331f8199838a3fd293ec253e3333dab9d1e12eac701efca983
  "app/test/good_flows_web/controllers/fallback_controller_test.exs": d5652c89111699db0ee5ea48d21a704e3d2279bd0021d5ac9866a3ffbe4a8706
  "app/test/good_flows_web/live/change_request_orchestrator_live_test.exs": 5449f9f1dd9aa07899a18471825d54162138cd16bc0a15ff4899c791bbf846ec
  "app/test/good_flows_web/live/review_policy_live_test.exs": 89440b10ae6c89ddbee7e0039396e9552ab2f05d2ea0ccc61094fc6ec8eeaf16
  "app/test/good_flows_web/live/stored_change_board_gate_live_test.exs": f48040a2a0b3a848eee9ac85c238152e4de13546a7ab377fa4ead156db1f32eb
  "app/test/good_flows_web/live/stored_change_orchestrator_live_test.exs": d4ae3de3d0481f1e0fecf73f577b66d0bda0b87fa91dbda9f2eb96e90daf5cc3
open:
  - "Questions and their answers can be read | question | .goodflows/build/add-orchestrator-decisions/verify-drift-1.md | user_id and key_id read null once the member or key is deleted, which no requirement states. Leave the approved text as it is? | Recommend: yes, leave it; events already read null the same way, and a test now covers it"
  - "test app/test/good_flows/review_policies/orchestrator_test.exs::a refusal names the setting that refused and its value | question | .goodflows/build/add-orchestrator-decisions/gs-review-1.md | Delete this test, whose behavior two other tests already cover? | Recommend: yes, delete it"
---

Two rounds of verifiers checked the change. Round 1 covered the whole branch. Round 2 covered the five repairs made after it. No report gave a check the result `not_verified`. The last section lists what nobody checked.

**Full gate.** `goodflows run ci` passed all 10 jobs on the final code, slow tests, dialyzer and the minimum-CLI check included. It ran before the commit, so its run record is marked dirty.

**Spec to code.** Round 1 read all 20 requirements against the code and found each one built. It searched every caller of the functions that record a limited decision and found none that skips the check. Round 2 traced every dashboard event that stores an answer and found the limit applied to each.

**Code to spec.** Round 1 found that the change request page refused Unapprove and Withdraw choice to the orchestrator, although an existing requirement lets any member withdraw. The page now allows both, and the requirement "Dashboard answers follow the API's rules" and decision D17 say so. Round 1 also found that `user_id` and `key_id` read null once the member or key is deleted, which no requirement states. That question waits for a person and is in the open list.

**Decisions and tests.** The code follows every decision a person made, and no non-goal was built. Round 1 read the tests for the 13 Must scenarios and judged that each would fail if its behavior broke. It asked for blank-text cases beyond ASCII and for a next step in two errors of the verify script, and both are done. Round 2 broke the repaired code in seven ways, and at least one test failed each time.

**QA scenarios.** All 13 Must scenarios passed in the running app in round 1. Scenarios 1, 2, 4, 12 and 13, which the repairs touch, passed again in round 2. Scenarios 3 and 5 to 11 were last driven before the repairs.

**Production-risk review.** Round 1 found that the `orchestrator.user_id` row of the policy page overlapped at phone width, and that no test covered decisions outliving the member and key that wrote them. Both are repaired, and round 2 found nothing. Round 1 also proposed deleting one duplicate test, which waits for a person and is in the open list. The review had no cross-vendor second opinion in either round, because no other vendor's CLI was available.

**Known failure outside the gate.** `bash .agents/tests/control-goodflows.test.sh`, which the separate `tooling` workflow runs, exits 1 in this orb. 28 of its checks pass. The one that fails is "server exit: the server's leftover child is killed". The repair step and the round 2 verifier reported that it also fails on the committed version from before this change. Nobody looked for the cause.

**Not checked.**

- No automated test covers the policy page's layout. It was checked in Chromium at 390 px and desktop widths, not on a real phone.
- The verify script's two reworded errors were not triggered against a running app. The script's own test covers them.
- The verify skill's feature files do not cover builders' questions, merge approvals or the orchestrator's limits.
