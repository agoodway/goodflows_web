---
format: goodflows-verification/1
change: add-review-answer-reapply
base: b87416b37662f53a9b57a6be6a89f3f0f4d5ae55
deltas:
  "change-request-dashboard": 292719191cf3000594ff4f451b5ccd02c4ace5a1c06c20efe232f146ea1ca764
  "change-request-review": 658f6b6107947e30b0e93a2ad273bb5d06d918e687b5253ba2b99999f1794305
  "project-events": fb31f53404d6f1789eb149d7696a51628bc7f5da81af4b35427755d3360177c6
files:
  ".agents/skills/verify-goodflows/features/account-dashboard.md": 1340bd26213cdf88c6c35751b9cd7d2de118242833d980d1a733831a41e72bda
  ".agents/skills/verify-goodflows/features/api-keys.md": 5c7786d67e65cd03a502f866ee2e3e11c4db5b6819d546a829c8d1654225885d
  ".agents/skills/verify-goodflows/features/change-request-page.md": d825ab8228f799626048167e8a7ed716be04ef2acd9e09095cfaa58b3af64ec9
  ".agents/skills/verify-goodflows/features/change-requests-api.md": f252d14abe44ccbbfa11e40e4f0a05cbbe6d769c15fc8731a780653e6cf579f9
  ".agents/skills/verify-goodflows/features/registration.md": 1e5ef5138caa1922a5b91d55135a3b59c15daf40edbcfdf2e2c652744216d703
  ".agents/skills/verify-goodflows/features/sign-in.md": 3e1f6240c38ba5a4cf91d1806d9eb428c0129d17e3aebdd1bd046ad6639d98a9
  "app/lib/good_flows/accounts.ex": 424f1bf295a45c420c06a59ac16675f9e1c8c8983837ca69c4b5a95be70e74a0
  "app/lib/good_flows/review.ex": 0a395a92bbc1d16aca9628e865325f27880556d5177deb5925cc169cf9bfcd49
  "app/lib/good_flows/review/answer.ex": 5c0a4709325b28e18732fa0e578b057b59857a6995ade290336482299c0a1766
  "app/lib/good_flows/review/packet.ex": d94de9c28991af2f3afe13bbcf8da6ce33acefc7728a1bbf87b5a60600bcce0d
  "app/lib/good_flows_web/controllers/api/v1/review_controller.ex": 7b5b75ee2eb6a4fd9ec3df1e4ad2336e2c9992f45bba034f1aff3bcb65bb3fe7
  "app/lib/good_flows_web/controllers/api/v1/review_json.ex": 01d2332440d3a4d58e3fc91136264c680aea9a72868259738d97be318d744dd9
  "app/lib/good_flows_web/live/change_request_live/show.ex": 9c4131f40d52a59d9fd9544780c188b581aa761805424b30e73a1a71eda5b531
  "app/lib/good_flows_web/plugs/body_parsers.ex": 9d7d3f4b9a758a3777a28908b719f5bd1ec0d09a72f3a639154f21c09e29ebc2
  "app/lib/good_flows_web/router.ex": e40dbe57ee75de5bcc8abc90ab1b912fab65813e066d61677a5d99606f22fadc
  "app/lib/good_flows_web/schemas/project_event.ex": 4da5efcc4d833213021dda7e7b164ef441724dddd9fcf2600b9dc5b159d865ea
  "app/lib/good_flows_web/schemas/review_answer.ex": e0811bf524ecb89169608394590d6b8e053b02c356702f0889148ccb0a1a5ad7
  "app/lib/good_flows_web/schemas/review_answer_list_response.ex": 56bb97c76ef19171ba9bda08c3099c41b7e627cc035d0d690f205e2d986d4322
  "app/lib/good_flows_web/schemas/review_item.ex": 48036d49dd2fcf95815c2bd9cd379dea4d7e319a138f6306ef01ff623a7905b2
  "app/lib/good_flows_web/schemas/review_reapply_request.ex": 73e6a615d4513cc6fc163717e4f62d498e3a82b6d2fd52cc030d5022fd5de94b
  "app/priv/repo/migrations/20261202200000_add_reapplied_from_to_review_answers.exs": ffe33a1e6def5d4d3de43bcb592221ba6dc0695ddc56b4b7ae3ba7ae371dbddf
  "app/test/good_flows_web/controllers/api/v1/event_controller_test.exs": e32d574c4c5b67b92b0d26173b607543d9fdcc1cfed6db3852b5776ebf74b30b
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": 8b844e5b654d4ee647addf79dffa4227fe2acf965d5630e3728a3ad1847b5425
  "app/test/good_flows_web/controllers/api/v1/review_carry_test.exs": cb30e2b44b8f36ab1301636c0b04208d0cf78129ecb3b200699ee6f7dab6dd17
  "app/test/good_flows_web/controllers/api/v1/review_reapply_test.exs": 3dbf7b328523b1cd9b19d704b55728c40cadeda64af30dff79a663cf8dc69128
  "app/test/good_flows_web/live/change_request_live_test.exs": e53cf843f76b1823ecfd8c520ade85bc6175aea905d7a4a0907811fd01abb6d9
  "openspec/changes/add-review-answer-reapply/.openspec.yaml": null
  "openspec/changes/add-review-answer-reapply/design.md": null
  "openspec/changes/add-review-answer-reapply/proposal.md": null
  "openspec/changes/add-review-answer-reapply/specs/change-request-dashboard/spec.md": null
  "openspec/changes/add-review-answer-reapply/specs/change-request-review/spec.md": null
  "openspec/changes/add-review-answer-reapply/specs/project-events/spec.md": null
  "openspec/changes/add-review-answer-reapply/tasks.md": null
open: []
---

# Verification: add-review-answer-reapply

## What each verifier checked

- **verify-spec-1** (spec to code): read the change-request-review, change-request-dashboard and project-events deltas against the branch, requirement by requirement. Every requirement is built. Targeted `mix test` (5 files) gave 197 tests, 0 failures, and the full `mix test` gave 2232 tests, 0 failures. No rows.
- **verify-drift-1** (code to spec): mapped every behavior in the diff (earlier answer query, reapplicable reasons, changed_since, the reapply route and its error order, strict JSON body, events, OpenAPI, LiveView) to a requirement. `change.md` is identical to the approved copy and no delta was edited. One row, drift-1: item ids were capped at 1024 characters, which the requirement does not allow.
- **verify-bars-1** (decisions, goals, bars): checked D1 to D7, the goals, non-goals and anti-goals, and the left_to_builder points against the code. All decisions are followed as written. Rows bars-1 to bars-6 asked for missing tests (changed paths over several commits, withdrawn earlier answers, kind before answer, bulk exclusion of null paths or content) and clearer dashboard flashes for refused and closed re-applies.
- **verify-qa-1** (running app): drove all ten scenarios in qa-scenarios.md through verify-goodflows (run `.verify/goodflows/20261202T105349Z-9a2ca65/`). All passed. Row qa-1 was for the new files that no feature file mapped. Scenario 5 was reported not_verified (see "The person's answers").
- **fix-1**: fixed the eight rows. It added tests for bars-1 to bars-4 and checked each one with a mutation, made the flash changes for bars-5 and bars-6, removed the 1024-character cap for drift-1, and added feature globs to six verify-goodflows feature files for qa-1. No spec delta was edited. Targeted tests: 203, 0 failures.
- **verify-repair-2**: confirmed that each of the eight rows is fixed as asked. Mutation runs showed the new tests catch the bugs they target. No ADDED or MODIFIED requirement regressed. 203 tests, 0 failures. No rows.
- **verify-qa-2** (running app, after the fix): drove the seven Must scenarios again (1–6 and 9) in run `.verify/goodflows/20261202T111049Z-9a2ca65/`. All passed. The fix-1 flashes were checked in the app, and the verdict's `unmapped_areas` is empty, with a control file showing as unmapped. The Should scenarios 7, 8 and 10 were not run again; they passed in verify-qa-1.
- **verify-answers-3** (the person's answers): checked the answers applied from change request 25 (`.goodflows/build/add-review-answer-reapply/verify-answers-3.md`). Each tightened or new test failed on a matching mutation of the code, and 215 targeted tests passed with 0 failures. Its one suggestion, answers-1, was fixed: the dashboard QA 9 test now puts app/c.py among H1's commit files, as scenario 9 step 1 says.

## The person's answers

tbrewer answered the three held questions on change request 25, and the answers were applied:

- **Reapply is all or nothing.** The requirement's 422 clause now also covers an item at the head that has no earlier answer (decision D8). The test requires the 422 message to say "no earlier answer".
- **Re-applied answers name their source.** An earlier answer whose member has left the account may be re-applied. `reapplied_from.answered_by.user_id` is null when the member has left, and `key_id` is null when the key no longer exists (decision D9). A new API test covers it.
- **Scenario 9.** Step 1 in qa-scenarios.md now says app/c.py is among H1's commit files. A new API test covers that case.

Scenario 5's two-member case was the one not_verified item. Neither QA run could drive it, because the app has no way to add a second member to an account. tbrewer accepted the test in `change_request_live_test.exs` as proof, so the item is no longer open.

## Gate

`goodflows run ci` from the repository root passed all 8 jobs again after the answers were applied (compile, test, deps, format, credo, doctor, sobelow, dialyzer).
