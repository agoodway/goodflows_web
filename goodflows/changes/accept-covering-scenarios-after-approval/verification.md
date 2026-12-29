---
format: goodflows-verification/1
change: accept-covering-scenarios-after-approval
base: 19d846923e9f26950b77e5dca955803dcc18f914
deltas:
  "change-request-dashboard": 34691d5317de3c2509b192ef99e2eed23d55ca98c9b39e7f4f8dca46a97e87bf
  "qa-scenario-sets": beb96c8deeb53d51b1f36cab61c899cb8f15bdc016e5600bbff6ebb70bc96e3b
  "stored-changes": 1b5e8e61b979577635243645a8508a6ed82453dcc984bb530150bc95f5a3f640
files:
  "app/lib/good_flows/scenario_sets.ex": 10a22570acd09fa3d5b32393248b7eee925346e1beacb4cfb7076e5ec0af8ecc
  "app/lib/good_flows/scenario_sets/decision.ex": 05cde0e8c9bba58e7eb11ef488e74bcd41ab37b2a250f55914f4010767e6a334
  "app/lib/good_flows/scenario_sets/only_adds.ex": f5efc11c7764e4f0ffae9bd0d40b1977e8da3ebf276eb7d0989b87fdba714667
  "app/lib/good_flows/scenario_sets/sections.ex": 7f8d22913474bedd70d369d7f0848384b13e2796ca3f13e258883bf190bf6e35
  "app/lib/good_flows/stored_changes.ex": c5c60dce839615699e39d5ddc6ecfb3b89fb3ffc7bcec249500cfc18cbb89e30
  "app/lib/good_flows/stored_changes/validator.ex": 16a34137d2765b86af935393473b394794dc068ba9bd3ee38dd1fc00d4ed1c29
  "app/lib/good_flows_web/api_version.ex": 45276ad36af8b148a6d7b0a803863a678147c320f8ca70bd00dbb857e041f175
  "app/lib/good_flows_web/controllers/api/v1/scenario_set_controller.ex": e0e40691002666f7482e77fd43dac2e26404cb6d2dbca0fca66d547d57f46536
  "app/lib/good_flows_web/controllers/api/v1/scenario_set_json.ex": efb832c86ac49a0e88b04d51c0eec4afe66d4fbd010acd537e67de74d0d57016
  "app/lib/good_flows_web/controllers/api/v1/stored_change_controller.ex": c7fad6c72ec1a8112b5ca3fe7d062b3b3777c0161b45781050a03f170f5881ec
  "app/lib/good_flows_web/live/change_request_live/show.ex": 10c137c3dd882b94d734bf3599d1a86963941f4504de1e051685028ff8a1eb02
  "app/lib/good_flows_web/schemas/scenario_set_decision.ex": a962e2e610c0b570fd126877cfb60c22dc9b1e3628915d9690f6e5dd9fc71878
  "app/lib/good_flows_web/schemas/scenario_set_upload_request.ex": 46601f7cc4df778224279b23187b3f9825cc337acd9c57ec46ef60668d03b803
  "app/lib/good_flows_web/schemas/scenario_set_version.ex": c7672d083ab92afd835c268d7ef80fa75787946178fa24f4b130f669d27ccf2a
  "app/priv/repo/migrations/20261229203700_add_added_scenarios_to_scenario_set_decisions.exs": 6e339dca37e1ade9c5641bd9a940f1af30cc17a0d6e53da1d117d4aa36c34249
  "app/test/good_flows/scenario_sets/only_adds_test.exs": 2865153ef5e00dc404c9c07f940b86b7c91a0a28fb12306473161630cac59c1a
  "app/test/good_flows_web/controllers/api/v1/scenario_set_additions_test.exs": e329edc254db91170f4d9425bc10372ea81d851593dfc0b4db8c858d1f29df10
  "app/test/good_flows_web/controllers/api/v1/scenario_set_controller_test.exs": 962ca102294429d1649082ddedaaed0eb83de559d2952b186230040f28352a4b
  "app/test/good_flows_web/controllers/api/v1/version_controller_test.exs": 40bd9c296f7084788e5df1ccf8b2589aa4e2159b3312a27a074b61c2ca3dea8e
  "app/test/good_flows_web/live/change_request_live_test.exs": aa8da5a7fde5c4976ee70833a6e11ea67eb521eb1c6e4f61c55c0457eb33b57c
open:
  - "A push names the version it was written against | question | .goodflows/build/accept-covering-scenarios-after-approval/build-2.md | Its decision-order clause still says an archive push's qa-scenarios.md that differs from the approved version's is refused (422), while the code now refuses only one that does not only add scenarios. Add this durable stored-changes requirement to the change as MODIFIED? | Recommend: modify the clause to \"a qa-scenarios.md that does not only add scenarios to the approved version's, as *An archive push stores the build's final version* requires (422)\""
  - "A set only adds scenarios when everything approved stays the same | question | .goodflows/build/accept-covering-scenarios-after-approval/verify-drift-1.md | The build added D16 (agent): scenario ids compare in string form, so 1 and \"1\" are the same id, and a section nested inside another scenario's section counts as part of that section. On a one-way change, confirm D16 as written? | Recommend: yes, keep D16 and the delta text as they are"
  - "test app/test/good_flows/scenario_sets/only_adds_test.exs::only adds scenarios, with none added | question | .goodflows/build/accept-covering-scenarios-after-approval/verify-review-1.md | gs-review marks this unit test a duplicate of the exact-file archive pushes in stored_change_state_test.exs. Delete it? | Recommend: no, keep it; the duplicate was not confirmed and the unit test pins the reason the API never shows"
  - "test app/test/good_flows/scenario_sets/only_adds_test.exs::spec scenario: a scenario appended after the last approved one | question | .goodflows/build/accept-covering-scenarios-after-approval/verify-review-1.md | gs-review marks this unit test a duplicate of API scenario 1. Delete it? | Recommend: no, keep it; it pins the spec scenario directly and is cheap"
  - "test app/test/good_flows/scenario_sets/only_adds_test.exs::scenario 7: a second addition is listed in the set's order | question | .goodflows/build/accept-covering-scenarios-after-approval/verify-review-1.md | gs-review marks this unit test a duplicate of API scenario 7. Delete it? | Recommend: yes, delete it; the API test asserts the same result"
---

# Verification

Every verifier ran on the whole branch against base 19d8469, or on the fix it was given. The full check gate (`goodflows run ci --env orb`) passed all ten jobs on the final tree.

- **verify-spec-1** read each ADDED, MODIFIED and RENAMED requirement in the three deltas against the code and found each one built. It raised spec-1: the server checked section digests on a credit that adds no scenario. fix-1 fixed it.
- **verify-drift-1** walked each behavior in the diff back to the requirement that states it. It raised drift-1, the same digest finding as spec-1, and held D16 (string ids, nested sections) for a person.
- **verify-bars-1** checked decisions D1 to D16, the goals, non-goals and anti-goals, and the test bars. It raised four rows: 422 messages without a next step, no `admin` approver test, no test with a wrong digest on an added scenario, and no test of the reference taken from the version the move named. fix-1 fixed all four.
- **verify-qa-1** drove all 13 scenarios through verify-goodflows on an isolated server. All 11 Must and both Should scenarios passed.
- **gs-review-1** ran eight specialist roles and a second opinion. Its verdict was Ship. It raised one finding and refuted it, and it marked three unit tests in only_adds_test.exs as possible duplicates.
- **verify-review-1** checked the gs-review rows. No finding survived, and the three tests to remove went to held.md for a person to decide.
- **verify-spec-2** checked the fix-1 repair against D7, D8, D10, D13, D14 and D16 and the deltas. It found the repair built as the text says.
- **verify-bars-2** checked the fix-1 messages and tests. It reproduced with `OnlyAdds.check/2` that `:approved_sections_moved` names the wrong condition, and found that two messages gave a next step nobody could take in those states. fix-2 fixed both.
- **verify-qa-2** drove all 13 scenarios again after fix-1, and all of them passed.
- **verify-bars-3** checked the fix-2 wording against the left_to_builder bar and the archive-push requirement and found both rows fixed.

## Not verified

- gs-review-1's second opinion was a generic subagent on the same model, not a cross-vendor pass. No Grok or Claude CLI was installed, and the run was told not to start other threads.
- verify-drift-1 confirmed drift-1 by reading the code only, because that check may not edit files. verify-spec-2 later confirmed the fix, and a test now covers it.
- Neither QA run was uploaded. Both ran on a dirty tree at c574e2d, so they predict the verdict rather than count toward it.
