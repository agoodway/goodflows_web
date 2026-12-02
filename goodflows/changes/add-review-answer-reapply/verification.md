---
format: goodflows-verification/1
change: add-review-answer-reapply
base: b87416b37662f53a9b57a6be6a89f3f0f4d5ae55
deltas:
  "change-request-dashboard": 292719191cf3000594ff4f451b5ccd02c4ace5a1c06c20efe232f146ea1ca764
  "change-request-review": 1ba669ff4f6c324b4a6127dd57bdbd7c9951dda1dd8758dd53bab1c837e34065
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
  "app/priv/repo/migrations/20261202102418_add_reapplied_from_to_review_answers.exs": ffe33a1e6def5d4d3de43bcb592221ba6dc0695ddc56b4b7ae3ba7ae371dbddf
  "app/test/good_flows_web/controllers/api/v1/event_controller_test.exs": e32d574c4c5b67b92b0d26173b607543d9fdcc1cfed6db3852b5776ebf74b30b
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": 8b844e5b654d4ee647addf79dffa4227fe2acf965d5630e3728a3ad1847b5425
  "app/test/good_flows_web/controllers/api/v1/review_carry_test.exs": cb30e2b44b8f36ab1301636c0b04208d0cf78129ecb3b200699ee6f7dab6dd17
  "app/test/good_flows_web/controllers/api/v1/review_reapply_test.exs": cad4be5000e9e42a35d69db3da7af8b3f736b70151257292204ae23df7f0e6e3
  "app/test/good_flows_web/live/change_request_live_test.exs": 14ae6353ec38126c5937f17dc3608a6634e648ed07effb00a2e6c50dd29039d9
  "openspec/changes/add-review-answer-reapply/.openspec.yaml": null
  "openspec/changes/add-review-answer-reapply/design.md": null
  "openspec/changes/add-review-answer-reapply/proposal.md": null
  "openspec/changes/add-review-answer-reapply/specs/change-request-dashboard/spec.md": null
  "openspec/changes/add-review-answer-reapply/specs/change-request-review/spec.md": null
  "openspec/changes/add-review-answer-reapply/specs/project-events/spec.md": null
  "openspec/changes/add-review-answer-reapply/tasks.md": null
open:
  - "Reapply is all or nothing | question | .goodflows/build/add-review-answer-reapply/build-1.md | What should the 422 on item_ids[<index>] name for an item at the head that has no earlier answer (the code says \"has no earlier answer to re-apply\")? | Recommend: add \"or that the item has no earlier answer\" to the requirement's 422 clause"
  - "Re-applied answers name their source | question | .goodflows/build/add-review-answer-reapply/build-1.md | May an earlier answer whose member has left the account be re-applied, with reapplied_from.answered_by.user_id null (the code allows it; carry refuses such answers)? | Recommend: allow it, and add \"answered_by.user_id is null when the original member has since left the account, and key_id is null when that key no longer exists\""
  - "scenario 9 | question | .goodflows/build/add-review-answer-reapply/verify-qa-1.md | Scenario 9 step 1 doesn't say app/c.py is named in H2's git facts; if it isn't, the spec gives item_paths_changed null, not the expected false. Add to step 1 that app/c.py is among H1's commit files (needs re-approval of the intent set)? | Recommend: yes, add it"
  - "scenario 5 | not_verified | .goodflows/build/add-review-answer-reapply/verify-qa-1.md | Two different members (T re-applied by M) could not be driven in the running app because it has no way to add a second member; only change_request_live_test.exs covers it. Accept the LiveView test as proof? | Recommend: yes"
---

# Verification: add-review-answer-reapply

## What each verifier checked

- **verify-spec-1** (spec to code): read the change-request-review, change-request-dashboard and project-events deltas against the branch, requirement by requirement. Every requirement is built. Targeted `mix test` (5 files) gave 197 tests, 0 failures, and the full `mix test` gave 2232 tests, 0 failures. No rows.
- **verify-drift-1** (code to spec): mapped every behavior in the diff (earlier answer query, reapplicable reasons, changed_since, the reapply route and its error order, strict JSON body, events, OpenAPI, LiveView) to a requirement. `change.md` is identical to the approved copy and no delta was edited. One row, drift-1: item ids were capped at 1024 characters, which the requirement does not allow.
- **verify-bars-1** (decisions, goals, bars): checked D1 to D7, the goals, non-goals and anti-goals, and the left_to_builder points against the code. All decisions are followed as written. Rows bars-1 to bars-6 asked for missing tests (changed paths over several commits, withdrawn earlier answers, kind before answer, bulk exclusion of null paths or content) and clearer dashboard flashes for refused and closed re-applies.
- **verify-qa-1** (running app): drove all ten scenarios in qa-scenarios.md through verify-goodflows (run `.verify/goodflows/20261202T105349Z-9a2ca65/`). All passed. Row qa-1 was for the new files that no feature file mapped. Scenario 5 was reported not_verified (see below).
- **fix-1**: fixed the eight rows. It added tests for bars-1 to bars-4 and checked each one with a mutation, made the flash changes for bars-5 and bars-6, removed the 1024-character cap for drift-1, and added feature globs to six verify-goodflows feature files for qa-1. No spec delta was edited. Targeted tests: 203, 0 failures.
- **verify-repair-2**: confirmed that each of the eight rows is fixed as asked. Mutation runs showed the new tests catch the bugs they target. No ADDED or MODIFIED requirement regressed. 203 tests, 0 failures. No rows.
- **verify-qa-2** (running app, after the fix): drove the seven Must scenarios again (1–6 and 9) in run `.verify/goodflows/20261202T111049Z-9a2ca65/`. All passed. The fix-1 flashes were checked in the app, and the verdict's `unmapped_areas` is empty, with a control file showing as unmapped. The Should scenarios 7, 8 and 10 were not run again; they passed in verify-qa-1.

## Not verified

- **Scenario 5, two different members.** Neither QA run could drive "T's answer re-applied by M" with two different people. The app has no way to add a second member to an account: no invitation or membership route, and registration creates a new account. Inserting rows directly is against the proof rules. Both runs used `user@example.com` as both T and M. The two-member case is covered only by `change_request_live_test.exs`. This is the not_verified line in `open`.

## Gate

`goodflows run ci` from the repository root passed all 8 jobs (compile, test, deps, format, credo, doctor, sobelow, dialyzer).
