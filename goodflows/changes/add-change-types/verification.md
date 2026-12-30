---
format: goodflows-verification/1
change: add-change-types
base: a730a61c700293a4f2d0035a78357760cc25e9f4
deltas:
  "change-requests": fbde277beee4b61de52f17a2bc910a805006a96a9d75adc3f49c6fd07327c3ad
  "review-policy": 65bf96675d8a1832262170a1648a70a4f28ad6cafcd2d122d0e0c817af4b2993
  "stored-changes": e2db5f1549024f1028f72209d6e55d22a664eae05cf1f81443a9e828b3e44afb
  "stored-changes-dashboard": a7bf06c7971015a5f36ab5d42e46039882a36796f5dd56d81ae14fd3bf65c100
files:
  "app/lib/good_flows/change_requests.ex": d9ef657d463ea03b09b2071dda4b2ea9f8e5c241aa731603016b50bd84de1820
  "app/lib/good_flows/change_requests/rules.ex": e954b572d3ed0fc775cdc9d64886b922aea6218e6e26b09ac2b7e2d121c663ce
  "app/lib/good_flows/stored_changes.ex": e39b2afdac546bd4465b7e049788a8a2b9dd6e8bcd16d258b62f6bdd160e526d
  "app/lib/good_flows/stored_changes/change.ex": 6e1d0b856d681975b431f338bdaf8d85e9424232c775a083a83783a8064bae47
  "app/lib/good_flows/stored_changes/push.ex": f0d0f727cf1f37d1672581d0f4745ca1eb1146716c15400c5ee9de8278b7ba92
  "app/lib/good_flows/stored_changes/validation.ex": eba0834a416e27d019c17898e6deddc28b99d405d1f51aaf9f7083ab810f3800
  "app/lib/good_flows/stored_changes/validator.ex": e1b1b6e0f727db7602ca8ac347446b3ecd37c769ae07d98f1cbb02bf7d1a3926
  "app/lib/good_flows/stored_changes/version.ex": 16a3dc07494dc391a386b66e88ab9915eda5393633898795d29377aeb633acba
  "app/lib/good_flows_web/api_version.ex": b971c51c9aecd844c7a9a191f5712d5ceb0e095c53113da3950079bc35c31ce8
  "app/lib/good_flows_web/components/stored_change_components.ex": f3c7db19d900b51db9013108753c62a90fcb2e5e1c9c51bf5b61711a68c63a25
  "app/lib/good_flows_web/controllers/api/v1/stored_change_controller.ex": 92d6e7305121d57e689d5a5e1edd30711e0ca35e924a9e3d6e20a504d1b1718c
  "app/lib/good_flows_web/controllers/api/v1/stored_change_json.ex": 713969f7c199566a001c3a9e0be11e8a00d72624c09eafc877edb3a55d66eabb
  "app/lib/good_flows_web/controllers/fallback_controller.ex": f1c9f2ec765d72f9edbd327a4e7347812651d86b4a1ae22fbe406f996d2db1bd
  "app/lib/good_flows_web/live/review_policy_live/show.ex": 48ae149d4f6e24986f80bf9df53cbaed09ed7382b290875d42ef337f7f557c9d
  "app/lib/good_flows_web/live/stored_change_live/actions.ex": 2a4f216b5ca07af39925e8b05dd83f4efc301f822d4fbc92a3ad28f02886beeb
  "app/lib/good_flows_web/live/stored_change_live/editor.ex": 39fb88414983635234a67405026abd0df6db0a3cb1935a51e33d19933d236eeb
  "app/lib/good_flows_web/live/stored_change_live/index.ex": 2fc877d792165fe48a7dbdb9e621e6edafc2fec4c63da335eb503abf2105884f
  "app/lib/good_flows_web/live/stored_change_live/show.ex": ef83284047c25e3c92e2f0e0a06a8ec7b2d62f4cb02169b957f740cf91c3ac72
  "app/lib/good_flows_web/schemas/stored_change_conflict_response.ex": 1f24eab07176ebc57caad6d7a70eedf000e18fb3da90d66bafed4368061d16db
  "app/lib/good_flows_web/schemas/stored_change_create_request.ex": ca8ce8d591d53b9861ae7b5a2079b19b02a91a5ac9d9e054f1d2ebcaf4f86e51
  "app/lib/good_flows_web/schemas/stored_change_list_response.ex": 61e6d8e743722aadba8ff2ef514e16aa4ed916afa8fb48e4581ced8efded6585
  "app/lib/good_flows_web/schemas/stored_change_push_request.ex": d0b689f7eeab41067ba80f9e4a9e1d303eb3ea7d5b276c1908f0003e0dc04281
  "app/lib/good_flows_web/schemas/stored_change_response.ex": 05eba28f4527ffe4aae3a58da96e8316fd123e65249ea8e63801f7b02d009618
  "app/lib/good_flows_web/schemas/stored_change_validation.ex": 2fbbd60dbe54137330fa842a1dd2a004353708639460711d0ba62e5a1c6d2ccd
  "app/lib/good_flows_web/schemas/stored_change_version.ex": 33506328943068e0609dc5d2db3128681dd0bc728ea6917f6099b46bd1f99f3a
  "app/lib/good_flows_web/schemas/stored_change_version_list_response.ex": d36de66f2238432e0f77616ac432c24a630d63fc86e5d414f6b542a331240f06
  "app/priv/repo/migrations/20261230120000_add_type_to_stored_changes.exs": 08fdd44762549d5df036069c80c6ccdc7f96ec10d399f12ee407a4d01f439dc6
  "app/test/good_flows/change_requests/grading_rules_test.exs": 9f217a72e91d8456328b0599c224d216c32b2f8be30cbeeabaefe938ee76f948
  "app/test/good_flows/migrations/add_states_to_stored_changes_migration_test.exs": c9aa39b7c808e803d80758242b03edd5e2954de27f437466b6344f608eee9266
  "app/test/good_flows/migrations/add_type_to_stored_changes_migration_test.exs": 48c7b47993d952ebdeca2cc99518d43e6764e4618918cf46e8cae5cc7ebec1ad
  "app/test/good_flows/migrations/create_projects_migration_test.exs": 409326221f1f332c86c9c51807b7a43277c0ff8f015f2bd90a5a441a7a5258d2
  "app/test/good_flows/stored_changes/change_types_test.exs": 62623c13ec53c0ac68a2032862456a477617e0cc16f054029a5b179cdf6627b2
  "app/test/good_flows/stored_changes/validator_test.exs": 52256b8829a3a8c9da5a95be56228aa3535fe151dd88b947c9bc5f58428308d3
  "app/test/good_flows_web/controllers/api/v1/change_request_change_type_test.exs": a4d97e599faf1be83dfbc80527ca9e41601317c3581befd01dae7424939959a7
  "app/test/good_flows_web/controllers/api/v1/stored_change_type_test.exs": 6bc5cc2cd70cb264a10b6b83752c671cd9a754d452c35672f2610e2513d1f635
  "app/test/good_flows_web/controllers/api/v1/stored_change_validation_failure_test.exs": 34362624812c58115912d32a49b225b4d4d83465fba79f9f7b072c5e4b95a970
  "app/test/good_flows_web/controllers/api/v1/version_controller_test.exs": e546417b24a472dba0ca345f8496d24cbd60c1adb4ac97720689316afb187b27
  "app/test/good_flows_web/live/stored_change_types_live_test.exs": d2bbc25fb13dab554b0be66d70cdfb5d97a5916eece32e5477f6b56c9a3252f3
  "app/test/support/fixtures/change_types/README.md": 728a28065cf09a5791cca4cb4d050fdf6e791a6e88150771104d4f3cb627aa1b
  "app/test/support/fixtures/change_types/cases/T01.json": d7a4bedb30badeb53728c25f5b9890b190bce6ae79ea45d623f00a3e7467ff84
  "app/test/support/fixtures/change_types/cases/T02.json": d334a3646de763b56a360549f3054a20fb40a5e421f3296702b3d5115abbd52c
  "app/test/support/fixtures/change_types/cases/T03.json": 5701b54616603c9e97b7860d9b93e5ee90639b74162448fa970c866ab91a2464
  "app/test/support/fixtures/change_types/cases/T04.json": e4f7ca400de2c95c0aeb419cf0b3335fd5373d32dea6346c22b6ff0664e2e01f
  "app/test/support/fixtures/change_types/cases/T05.json": e8f1f26096085b7c4440e680a7199da5d4e01fc35db925246abb89ae804cb896
  "app/test/support/fixtures/change_types/cases/T06.json": 6fc8b730411fb8ca23e62da520835fb30aa997ff4f4b19d3752112b337c0c9e7
  "app/test/support/fixtures/change_types/cases/T07.json": 00402a3363911985f453d922e7ce80f14e9feff0bf2769c234c6a0e78db9a224
  "app/test/support/fixtures/change_types/cases/T08.json": 8e4155151344155f58839f9170ebdb8406ecbde3e698ca8dfac3f8a3e978bd78
  "app/test/support/fixtures/change_types/cases/T09.json": dd1bc7248055cf2205e72dd56621466d4c2f681f861853273bad8a2f649730b3
  "app/test/support/fixtures/change_types/cases/T10.json": 96d0ae39bbe6602c4a6eb51580ac841b222040401d6c23174335a93d6e2e2875
  "app/test/support/fixtures/change_types/cases/T11.json": 88c89701731c6ca3232521b14ee0f182dc946e3e67da5d9d547f803b9bf73f61
  "app/test/support/fixtures/change_types/cases/T12.json": 2515b6f9b20eca3c652de34dc2061f65729b23083cacbe9f04894a20dc5d06d1
  "app/test/support/fixtures/change_types/cases/T13.json": b991896b7d42cb3ccaeaea05d9c3d831ecd89f035be71fac1484be8fae10b286
  "app/test/support/fixtures/change_types/cases/T14.json": 8f925291e019ed33e5f938c8ed1773ca1f2043f09224e856cce6cb087f17281d
  "app/test/support/fixtures/change_types/cases/T15.json": 8119749d8c59dc8f88a10b3305ce8ea9e18f836aee312927bde46ce2d5a03e16
  "app/test/support/fixtures/change_types/cases/T16.json": 19d0953f778defa89a4da996f56c691c2adca323a217f6e02f7f3bb481934bec
  "app/test/support/fixtures/change_types/cases/T17.json": 4d24543b1db8263537a64e1afc5b8f01e26625d7fafc77591164b8331501a7ba
  "app/test/support/fixtures/change_types/cases/T18.json": 163bf41caa3b81d141a6c1e3ec24fe26f370dd00f163f25c3aed5c0d5f9df657
  "app/test/support/fixtures/change_types/cases/T19.json": b51c69739f2e5f078f5fbec86f60f47beea094016aeeff52d223befc67222cf3
  "app/test/support/fixtures/change_types/cases/T20.json": dff077053ae08ef0146a54e352a5bb30df41c7f37c8ddc40f394d366607a354d
  "app/test/support/fixtures/change_types/cases/T21.json": 471c1413b05b3e8bc19ec57aa120ba8a9411000f1f91f70b2b80b94cc80dce64
  "app/test/support/fixtures/change_types/cases/T22.json": 5fdb45c32998884eb107ab779c672cf6f1d4dee8000b284fe8d7348c451f9f7e
  "app/test/support/fixtures/change_types/cases/T23.json": 6511b46a1ed6efc4a9e82e8eedeee736a8d8258c2bd51feae02fa849b4cc30b7
  "app/test/support/fixtures/change_types/cases/T24.json": b2eb1e1ed4d6e6007315b42758d4b0894a48aeaf1ebe88cf5c90a861eb79e0d9
  "app/test/support/fixtures/change_types/cases/T25.json": 1d5f8183e153e1b59d07a427a4b480e2aa059369d8aac7f29db3edcdcb527037
  "app/test/support/fixtures/change_types/manifest.json": a6b03744e523b8df570729b103bf7e5c02dbc27308889a44a321a6988053c746
open:
  - "Pending and blocked reasons are context only | question | .goodflows/build/add-change-types/build-3.md | Three durable scenarios and the review packet's OpenAPI description (change-request-review) still say a linked change's missing or unapproved intent set always shows in the packet, which is now false for a chore. Should this change add that capability and correct them? | Recommend: yes, text only, with the wording in the report; or a later change if approving again costs too much now"
---

# Verification: add-change-types

The build had three full verify rounds, each followed by a fix round. A fourth report, verify-all-4, then checked the last fix without a QA run. Every finding row from the three rounds is fixed, and the fourth report has none. One question for a person is open, listed above, so the change is not archived.

## Spec to code (verify-spec-1 to 3, verify-all-4)

The verifier traced all 13 requirements in the four deltas to the code. Round 1 found that a chore lost the requirement-count warning. Round 3 found that the new sentence about replaced changes claimed too much for the detail page. Both are fixed. verify-all-4 reported no rows.

## Code to spec (verify-drift-1 to 3, verify-all-4)

The verifier looked for behavior that no requirement states. Round 1 found the same lost warning, and a push's 409 `version_conflict` without `type`. Round 2 found the refusal of a move whose change was deleted and created again under its id. The dashboard delta now states that refusal, and D9 records it as a decision the build made. Round 3 narrowed that text. verify-all-4 reported no rows.

## Decisions and bars (verify-bars-1 to 3, verify-all-4)

D1, the only decision by the user, is unchanged and followed. `change.md` differs from the approved copy only by D9, and `qa-scenarios.md` is unchanged. The goals, the non-goals and the anti-goal hold. Each of the 7 Must scenarios has a test that fails when its behavior breaks, which the verifier judged by reading. The rounds asked for clearer errors, one shared validator case and one more test, and all of them were added.

## QA runs (verify-qa-1 to 3)

Each run drove all 7 Must scenarios against an isolated server and all passed. Scenario 7 started the base commit, stored a change, and then started this branch on the same database. The last run is `.verify/goodflows/20261230T194352Z-2e68ac3`. The runs used a dirty tree and were not uploaded.

The last QA run came before fix round 3. That round removed the constraint name from the archive trigger's error, changed two test files, and corrected one spec sentence with the matching answer in D9. No QA scenario was driven after it.

## Review (gs-review-1 to 3, verify-review-1 to 3, verify-all-4)

The review confirmed 8 findings in round 1, 3 in round 2 and 1 in round 3, and all 12 are fixed. The two critical ones let a move approve a different change that had been created again under the same id, first from the dashboard and then over the API. The review also suggested comment deletions and 6 test rewrites, which were not turned into findings.

verify-all-4 ran the base commit's code against the new migration. The trigger refused an archive of another type with a 500 whose error has the message, the approved type and the hint, and it stored nothing.

## Not verified

No verifier marked a check `not_verified`. The reports name these limits:

- No QA scenario reaches the refusal of a replaced change, a push's `version_conflict` with `type`, or the archive trigger. Automated tests cover them.
- The verifiers read the detail page's redirect for a replaced change in the code and did not drive it in a browser.
- The base commit's run against the archive trigger did not cover a pending push with artifacts. The verifier read that path.
- No automated test covers the migration's lock order. fix-1 reproduced the old deadlock on a scratch database and showed that the new order avoids it. No verifier repeated that run.
- fix-1 checked keyboard focus in the file editor in Chromium. No verifier repeated that check.
- The refutation pass of review round 3 ran on the host model, not on a second model.

## Close

`goodflows change validate` reported no errors and one warning, that "An approved intent set is required" has 5 spec scenarios. `goodflows run ci --env orb` passed all 10 jobs on the first run, with 3503 tests and 0 failures.
