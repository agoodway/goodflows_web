---
format: goodflows-verification/1
change: carry-review-answers-on-identical-diff
base: 175ba5b91c0c90e806b6448c06c62c8ef02a85e0
deltas:
  "change-request-dashboard": b5ae15d9760f77911f35664b694109b3860da81d4d781065c6ac17451da964e0
  "change-request-review": e3ee199686189db9c07031fe00996974281aaa5ae57d43a3df946e2063eae1ba
  "change-requests": e9d2c7b5b5bcac804509ed3c8806a197b4f583561e4ea0dab51f1e26ea574dae
  "project-events": 07161c9646164c2b7896a8561807531e00a6d82dd1854700556463c4a92f09dd
files:
  "app/lib/good_flows/change_requests.ex": a7e7edaf8a79552f5532fe248b1d97c455715c85d5317593cf8ccef962ceccd4
  "app/lib/good_flows/change_requests/git_facts_validator.ex": 057d8d8ffc04fec5482857b15d16869a948fb80c07cd30c0b39356d29f1969fc
  "app/lib/good_flows/review.ex": 7241dce3d785f487acd05e4b26851dea0bd7a71894b78cf35c12441bf33f1e2f
  "app/lib/good_flows/review/answer.ex": 2fe8986bd9784617dd3e4eec2f2b849d0c30fbc4cce504a94bea3d7ed047a68e
  "app/lib/good_flows/review/packet.ex": 2b1b8a3fa8ae10e9dd8e63396a573783b8146465af51bf2223dcfae188c7e10b
  "app/lib/good_flows_web/controllers/api/v1/review_json.ex": a9506d592d09716396d0405e56957c6111027e43110fde85c15efe1d8b3b86f5
  "app/lib/good_flows_web/controllers/fallback_controller.ex": be58c700319571f335dbd56419f15c7b9d002399c0eea0460e167451912b9cc3
  "app/lib/good_flows_web/live/change_request_live/show.ex": 1a4aed9fc0d081bb87b9c80378c23e645e8357f5c41b43bb6bf1461766fb8b19
  "app/lib/good_flows_web/schemas/git_facts_document.ex": 506fe4cd9444459a642e675e42a83ee15f03aeeca420b9b0b34f3289d47248ea
  "app/lib/good_flows_web/schemas/project_event.ex": 6a16ee162b2414652b1a20ff1b466b99efc22f12418efad8a161cc48cd697e57
  "app/lib/good_flows_web/schemas/review_answer.ex": cf8cd9b11ba294586498cb68ed6c4fedd15e0c7f4c46b6edd45f83db39550584
  "app/priv/repo/migrations/20261201120000_add_carry_fields_to_review_answers.exs": 67906f48f2d805f19a5c5c6f75e171f246ad378dc29313848bcde7d8313bb40a
  "app/test/good_flows_web/controllers/api/v1/event_controller_test.exs": 427f7c650a89485e320cea517e7baeef5f06cd3d1195dba1b8893bb4a6ae3e69
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": bfee12b24ca96d72990eae76544f4257f65a0c5820242826d952bcca9318d74d
  "app/test/good_flows_web/controllers/api/v1/review_carry_test.exs": 6aacda750f504ade9a4c0010306137d716fef0a70f3b770a930862864ff12960
  "app/test/good_flows_web/live/change_request_live_test.exs": a7d1617267eef55b5386c657ee5b780bdd781fc3c8301fd928ee52c2d5c6a4a1
  "app/test/support/fixtures/change_request_fixtures.ex": cd3b55945b68c5435b66d293ccbfcb4703c215821cc3d78c64ac60172c52726c
open:
  - "Git facts are reported once per head and target branch | question | .goodflows/build/carry-review-answers-on-identical-diff/verify-drift-1.md | The delta makes a re-report that only adds or drops diff.patch_id an equal report (200, nothing stored), but the durable requirement still says any report with a different canonical digest gets 409 and the delta does not MODIFY it. Add a MODIFIED copy of this durable requirement to the change-requests delta? | Recommend: yes, with the text \"An equal report (same canonical JSON digest, or differing from the stored report only by having or lacking `diff.patch_id`, whose stored value stays) MUST respond `200`, store nothing, and make its head current again. Any other different report for a stored pair MUST respond `409`.\""
  - "Carried answers name their source | question | .goodflows/build/carry-review-answers-on-identical-diff/verify-drift-1.md | push_key_id and the answer_recorded actor come from the new head's git-facts row; when that key or membership has since been deleted, push_key_id is null and the actor is built from what remains. No requirement says so, and this is a wire field under door one_way. Add that sentence to the requirement? | Recommend: yes, \"`push_key_id` is null when that key no longer exists; the `answer_recorded` event's `actor` is then built from what remains of the reporting membership and key.\""
---

# Verification: carry-review-answers-on-identical-diff

- **verify-spec-1** (spec → code): read every requirement in the four deltas against the code and tests. All were built. Ran the three focused test files (115 tests, 0 failures). Raised spec-1 (no test for `choose` carrying or for excluded kinds not carrying), fixed in fix-1.
- **verify-drift-1** (code → spec): mapped every behavior in the diff to a requirement and hand-checked `diff.patch_id` validation. Raised drift-1 and drift-2, both questions for a person, now in the open list above.
- **verify-bars-1** (decisions, goals, left_to_builder, test bar): D1–D8, goals, non-goals and anti-goals all hold. Raised bars-1 to bars-4 (narrow malformed patch id test, no provenance-carry test, no OpenAPI assertion, 409 detail without a next step), fixed in fix-1.
- **verify-qa-1** (running app): drove every Must and Should scenario (1–9) in an isolated instance through the API and dashboard. All passed, and the run folder validated.
- **verify-repair-2** (fix-1): confirmed all five rows from findings-1 are fixed with no new drift. Mutation checks showed each new test fails against a wrong implementation (77 tests, 0 failures).
- Full gate: `goodflows run ci --env orb` passed all 8 jobs.

Not verified: none.
