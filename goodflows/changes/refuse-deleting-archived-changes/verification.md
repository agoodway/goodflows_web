---
format: goodflows-verification/1
change: refuse-deleting-archived-changes
base: 4041f293454f7182399f95c828dcaf60ec83b114
deltas:
  "stored-changes": 2bb57e7da40ceda73976680270e35601a619004876eef8d1577989b245750f8b
files:
  "app/lib/good_flows/stored_changes.ex": 5bd35a9b8403101ac289d12eed69f094a219d9ac62bdf16d1414267984fba133
  "app/lib/good_flows_web/controllers/api/v1/stored_change_controller.ex": 66298b8e8315d3bf57188e955aef525f1b2820ab024628471da48d3c46e4aef2
  "app/lib/good_flows_web/controllers/fallback_controller.ex": 2c0af09c45f11a88912355836ad4802465c83d631ac8203859981a055790a1d3
  "app/lib/good_flows_web/schemas/stored_change_archived_delete_response.ex": 3794b574b0ea27d7e019ccf8adfef9f4330d2d9677602bb8f34baf813aef6aaf
  "app/lib/good_flows_web/schemas/stored_change_delete_conflict_response.ex": f397e6ebb28afa878001a34b811b324d340c8170564b2a5f378f5c1932e84d62
  "app/test/good_flows_web/controllers/api/v1/stored_change_controller_test.exs": dd0344d16bbee24795ea2c45fd39b0069a2541d04fa264c05f9ae06b94d92ab4
  "app/test/good_flows_web/controllers/api/v1/stored_change_state_test.exs": 00d6dd5d29aaf854a9bfb02734a4cf2403a92cc9b659ba9142566901fb4576d0
open:
  - "test app/test/good_flows_web/controllers/api/v1/stored_change_state_test.exs::a change with no archived version and no change request is still deleted | question | .goodflows/build/refuse-deleting-archived-changes/verify-review-1.md | gs-review calls this test a duplicate of two older delete tests; delete it? | Recommend: keep it, since it is the one test written for Must scenario 3 and sits beside the other guard tests"
  - "scenario 1 | question | .goodflows/build/refuse-deleting-archived-changes/verify-qa-1.md | qa-scenarios.md says to drive with the account owner's disposable sk_ key, but the verify skill only mints an admin (teammate) key, so the run used that; reword the scenarios to \"the verify run's disposable sk_ key\", or have the verify skill mint an owner key? | Recommend: reword the scenarios; D4 says no role deletes an archived change, so the role does not change the result"
---

# Verification

Two verify rounds ran. Round 1 covered the whole branch against base 4041f29. Round 2 covered the repair in fix-1, which reworded the `change_archived` and project-delete `detail` messages, updated the OpenAPI example, and added a test for a change archived twice.

- The spec verifier traced the stored-changes requirement "A delete removes the change unless a change request links it or it was archived" to `GoodFlows.StoredChanges.delete/3` and `latest_archived_version/1`. It confirmed that the linked check runs first, that a refusal rolls back before any delete or event, and that the check runs after `lock_change_id`. It also confirmed that no other route deletes a stored change. The targeted tests passed, 58 in round 1 and 59 in round 2.
- The drift verifier matched each behavior in the diff to that requirement, the durable project-events requirement, or a left_to_builder entry. It found no behavior without a requirement, and found that the build did not edit the spec delta or change.md.
- The bars verifier checked decisions D1 to D5, the goals and the left_to_builder entries, and ran mutations on the guard. Round 1 raised bars-1 (no next step in the detail), bars-2 (the project-delete message named a step that is now refused) and bars-3 (no test caught changing `max` to `min`). Round 2 found all three fixed.
- The QA verifier drove all three Must scenarios through `/api/v1` on an isolated seeded server, in run folders 20261228T194859Z-9537470 and 20261228T195645Z-9537470. All three passed in both rounds. Those runs used a dirty tree, so they were not uploaded.
- The review verifier took rows from gs-review-1 and gs-review-2. The test-gap row became bars-3 and is fixed. The suggestion to delete the scenario-3 test is held for a person.

The full gate, `goodflows run ci --env orb`, passed all 8 jobs.

Not verified: scenario 1 asks for the account owner's disposable `sk_` key. The verify skill mints only an admin (teammate) key, so the QA runs did not drive the owner role. D4 says no key or role deletes an archived change, and the delete path has no role check. This question is in the open list.
