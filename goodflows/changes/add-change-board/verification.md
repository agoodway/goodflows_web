---
format: goodflows-verification/1
change: add-change-board
base: c1f60c3444b603d1d56b7799d6837fcb8b00cc98
deltas:
  "project-events": d5d0ee6b3b2eef134d19283db3ac36a15dce15adbd694612d58fd7a69661c6d9
  "project-overview": ec81cf13e456882b575632a3d6704b1f8a48b6ccfc8990f472141ff60ca0f27e
  "qa-scenario-sets": cadda9cc7a95d3e973df0e53c0a3329530a589d03d30101a0b63bf3cf6784295
  "stored-changes-dashboard": b234742daafe99512b9147e93d477c55ec60eef13490dbe1b34ad54d33ce20f7
files:
  ".agents/skills/verify-goodflows/features/README.md": f7958a3e2e17291b5ced530a83a6e5a29b66acfd5aab71578f246a0681d24972
  ".agents/skills/verify-goodflows/features/stored-changes-dashboard.md": 77e6138b89e5dec6ccd2675a5eeb3d3253e6ba59742890f4e671c6322dd6a88d
  "app/assets/css/app.css": 38d94c112f54989243efa4b2379ba3c4d830f3f4bbc4dd1c8ab45349ea523051
  "app/lib/good_flows/change_tags.ex": db3455f5e8a654224f6e86cc277ffccf985fbacd4ca56f8f28bb1f16eba37815
  "app/lib/good_flows/review.ex": 3df540b3bc2aab1498abcc6d41fe1a33c0404904126f8c1f1425f05229f9c501
  "app/lib/good_flows/scenario_sets.ex": 2dc1ac0a9072d19993faeb7246789c0ba4f63cd55fb505415896f10a2a61e843
  "app/lib/good_flows/stored_changes.ex": 355c68bee2c533902795db067bd4e288621e8319768dfef5de49d3459561b6ce
  "app/lib/good_flows/stored_changes/change.ex": 3926ddf05d7e7255b33227db529999a93dde15db0e968950047e0c8a2fbc965b
  "app/lib/good_flows_web/components/stored_change_components.ex": c816fe9d8924d4010560367929cd03d3b8e07f4884f34887c067c879f21ea854
  "app/lib/good_flows_web/live/change_tag_live/index.ex": 1ec0fb09f447491e42d95a1d572bc42e6a544ee9dfc03858233d7b95f4a9ea63
  "app/lib/good_flows_web/live/project_live/show.ex": 0bdea648fc2b7be2d7d5ef2ce8d2d084a5486f77360a975b3cb2bc6f7d39c876
  "app/lib/good_flows_web/live/stored_change_live/actions.ex": 8ab204eff80dcdbdc4d332ff33f16583f1756f24639224546b35b871f7c90777
  "app/lib/good_flows_web/live/stored_change_live/index.ex": c422de247bb8264de3a8478918ae2934c48e67a3d03dcb21420c10874edbab05
  "app/lib/good_flows_web/live/stored_change_live/show.ex": a4bd573211b0edee653bf87dc106fa2c750588c3fbc8ce0d9c27e9dd83e1e444
  "app/lib/good_flows_web/router.ex": 0592c2f5a2aa5102750d8d5fdbca1787b2a5f2306996e7c00bdea63bc92b5c00
  "app/priv/repo/migrations/20261209120000_add_done_at_to_stored_changes.exs": 880d55e15bfa0cd96995d0d6d5de1a8ef5950851b516d08ebe1a3af4253ab9d4
  "app/test/good_flows/migrations/add_done_at_to_stored_changes_migration_test.exs": 7fd63f1af926ef2f8de96b68b02acc7826d11be35cd73c14313b14437d75fbea
  "app/test/good_flows/migrations/add_states_to_stored_changes_migration_test.exs": 8d48da61be380f7cda494cd01416f434de76005d34bc985645432801d1031bd4
  "app/test/good_flows/migrations/create_projects_migration_test.exs": cb09e85ee4a05fd02a6d604262aa4abfdb008c18384f5ca361810a5b28080d4e
  "app/test/good_flows/stored_change_list_speed_test.exs": 550504a4c688fa285bfde29a41aade3de2695b2eed1a7e231100d7ba7fca502a
  "app/test/good_flows/stored_changes/done_list_test.exs": 28e285c6a744f3b1284fa6fb44b528bea3fb932cb79fede057e3a4506664a900
  "app/test/good_flows_web/controllers/api/v1/scenario_set_controller_test.exs": f7160013764854caa09164bba2fcf062bdaab7faf89eb052ee3d1cef1db5cc2a
  "app/test/good_flows_web/controllers/api/v1/stored_change_state_test.exs": ac89c42a3593b8cb84e9b418d3835252b827d1324ead9f7f4190b8536c8bda97
  "app/test/good_flows_web/live/change_tag_live_test.exs": efa3c1045b9b31163fcb217404c6c7495eb6c4451d8c67d635b723a53258e328
  "app/test/good_flows_web/live/project_live/show_test.exs": 1dde4eae7cca5a2a3b24c3e3ecb57eea2dab9ec431c7787cb4de74cd8c98111b
  "app/test/good_flows_web/live/stored_change_board_gate_live_test.exs": 50390eb79456ca89c46f984346e46556186fca2ec14cf127a86d000351cb1f84
  "app/test/good_flows_web/live/stored_change_board_live_test.exs": f3a1e7c1b16d445bead5a66ec9ff486951eb77abf2e71c19513c44fbc44dec48
  "app/test/good_flows_web/live/stored_change_live_test.exs": 3534d14838c0011005ef23d66423a92e53f9377e3dee23657a50d574aef7e45a
  "app/test/good_flows_web/live/stored_change_work_fields_live_test.exs": c6d67958ee924fea86d57e7247bee59a53cf1ffdfbeb3a37d135e4791c683b02
open:
  - "Stored change pushes and deletes are recorded in the project feed | question | .goodflows/build/add-change-board/merge-check-1.md | The delta's scenario \"Push stores a version\" drops \"valid\": true that add-server-change-validation (#47) added to main's durable text; archiving as written would remove it. Restore it? | Recommend: yes, rebase the scenario onto main's text: THEN data {\"change_id\": \"add-login\", \"version\": 1, \"archived\": false, \"valid\": true}; the requirement paragraph stays as the delta has it"
  - "A change approval follows the approved change's bytes | question | .goodflows/build/add-change-board/merge-check-1.md | The delta says other_member allows the mover when it differs from \"the membership that pushed the approved version\"; main (add-change-states, 8eea033) says \"the version the approving move named\". For an archived change they differ. Keep main's rule? | Recommend: yes, keep main's \"the version the approving move named\" and add only D4's dashboard parts (key optional, no key credited, scenario_set_approved actor sentence)"
  - "test app/test/good_flows_web/live/stored_change_board_live_test.exs::an unknown change redirects to the board with a not-found flash | question | .goodflows/build/add-change-board/verify-review-1.md | gs-review would delete this test as a duplicate of stored_change_live_test.exs \"a change of another project, or an unknown version, redirects to the board\". Delete it? | Recommend: yes, delete it; the other test asserts the same redirect and flash"
  - "Members move changes from the board and the detail page | question | .goodflows/build/add-change-board/verify-bars-4.md | Still in a code row after three fix rounds (fix-1.md, fix-2.md, fix-3.md): after a member closes a pending move's dialog, refusals other than version_conflict (approver_forbidden, change_invalid, validation_unfinished) are flashed without naming the change. Prefix the change id? | Recommend: yes, prefix \"<id> was not moved: \" in the no-dialog refused/3 clause and assert it in the gate test \"a move refused after its dialog was closed is reported by flash\""
---

# Verification of add-change-board

Four verify rounds checked the branch: the full branch in round 1, then the repairs fix-1, fix-2 and fix-3 in rounds 2 to 4. Round 4 reported one suggestion and nothing else. That suggestion is held as a question in the open list, with the three other questions the build could not settle alone.

## What each verifier checked

- verify-spec read the four deltas requirement by requirement against the code: the board, the list view, the move and approve dialogs, ordering, the tag picker and the tags page. Round 4 found every requirement the fix-3 repair touched built as written. Its last test run was 391 LiveView and stored-change tests, 0 failures.
- verify-drift walked the code back to the spec. In round 4 every behavior the repair added is stated by a requirement. The one builder edit to the spec, D34 (closing the dialog of a move already sent does not cancel it), is by: agent and has a "Found while building:" reason.
- verify-bars checked that no by: user decision was edited (only D30 to D34, all by: agent, were added) and that goals G1 to G3, non-goals N1 to N4 and anti-goals A1 to A3 hold. It also checked that the test bar catches a break in the moves, conflicts and failures paths. Round 4 left one message-bar suggestion: after a dialog is closed, three refusal messages do not name the change. The open list holds it.
- verify-review turned gs-review findings into rows. In round 4 gs-review raised 6 candidates on the fix-3 repair and refuted all 6. The second opinion came from the host session because no cross-vendor reviewer was installed.
- verify-qa drove the Must scenarios of qa-scenarios.md through verify-goodflows in the browser and over the API. Round 1 ran Must 1 to 10 on the full branch: 9 passed, and scenario 5 failed because the picker dropped a deleted tag without a message. fix-1 repaired that, and rounds 2 and 3 re-ran it as passed. Rounds 2 to 4 re-drove the scenarios each repair touched, and round 4 added a check of a closed pending dialog using a held row lock. Every Must scenario passed in its latest run. Should scenarios 11 and 12 are driven by hand per the set and were not run.

## Not verified

No verifier reported a check as not_verified. The QA runs used an uncommitted tree, so they predict the verdict and were not uploaded.

## Check gate

`goodflows run ci --env orb` passed all 8 jobs on its second run. The first run failed one test, stored_change_live_test.exs "picking a filter puts it in the URL as ?state= (QA 16)". That is the known assert_patch timing flake (line 442 at the base), and it passed on the rerun.
