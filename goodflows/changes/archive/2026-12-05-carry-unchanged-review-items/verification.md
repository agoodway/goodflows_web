---
format: goodflows-verification/1
change: carry-unchanged-review-items
base: b66cd6818cff07981a0da61c4c7f5faeba82c075
deltas:
  "change-request-review": 822b17e6517e7ceda2f563b814aaa2536123026c0561b648f103098ec9c8b9f5
  "review-policy": f158a812111470ec2326f0d202f1f0d411b744b418e625e0f912c6f3d013749d
files:
  "app/lib/good_flows/change_requests.ex": 1a35176a1a5aec0229597cd6ea77b9680a9cf4072017a27423b22083c4c8d846
  "app/lib/good_flows/change_requests/git_facts_validator.ex": fa91851d47b11199560b0707b65471fc5eff4455eb780ab351550746ab7a8f94
  "app/lib/good_flows/review.ex": 3537e6a3f36335af443728296e40d2adb35cfef7dc219d752a2aa5ecd406c188
  "app/lib/good_flows/review/items.ex": 8569e29696ee8932367d3b51ef72b380d00df083b00ba3a1de0a80503c5e8ae8
  "app/lib/good_flows/review/packet.ex": b2e4359234c0e30d870f66949ca26ab37540aab501308ce9707b7739a0d56d91
  "app/lib/good_flows/review_policies/document.ex": af474d0cd45513ed05f9ca8769035007a1fbf13eeae96b558440e490b0dd4246
  "app/lib/good_flows_web/live/review_policy_live/show.ex": feeeb34b0b57d88c61371672b1765627fddbd8160f133ac4ddd41683dd4b3f81
  "app/lib/good_flows_web/schemas/git_facts_document.ex": c1ab652390cfacf5ae570ba8483c2822c415477802a4f17105df2b209e36d67f
  "app/lib/good_flows_web/schemas/review_item.ex": b78b075636c3658960a3ac75bd3727803d7d5018905c3904bf23c4dd403a602b
  "app/lib/good_flows_web/schemas/review_policy_document.ex": 5b3c4d3d8ceb03716938b456df38d564c70e9b6901c395f63abee2546baa2b18
  "app/test/good_flows/review/items_test.exs": 147328c319a39822c7695250c5e92eb98d8f916926f1ac1e92babe65b2271c80
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": 0f79bfdb4161caf8559cfef32bcc5e558530a470d21b196f66d6fad430d7f012
  "app/test/good_flows_web/controllers/api/v1/review_carry_test.exs": 576b0dd1e6621cfbc05fd62929f3853765e1c42ff56d6a95dad58c3fbe40b8d7
  "app/test/good_flows_web/controllers/api/v1/review_policy_controller_test.exs": 2c0ade420f9e2898801ea4e871d4da7b3bb04f290d06382e822c1e6b514438fa
  "app/test/good_flows_web/controllers/api/v1/review_reapply_test.exs": 1b6d1364ceded6c105ead60c7c9b3b08177d715692443654e62555220f2ff697
  "app/test/good_flows_web/live/review_policy_live_test.exs": 28f02208b1f62ca94f16a79d71fc0e79dbe29f805b75a9382cab976224e481d7
  "goodflows/specs/change-request-review/spec.md": 95a8b6353dae166cd6a68fd35c206a70f371e864293780aa0c25e474dddcd498
  "goodflows/specs/change-requests/spec.md": 0f1e863c28f4a8f83acd86491ff411f78969b52a8610714dfa052d7dc21edd21
open: []
---

Spec to code and code to spec found every requirement in both deltas built as written, with no drift. The builder made no delta edits. The decisions and bars check found the approved change.md unedited, every user decision followed, and no goal, non-goal or anti-goal broken. Its own mutation probes showed that breaking any Must scenario fails a test.

One left_to_builder bar failed in round 1: a recompute loaded an answered head's git facts once per candidate item (3 loads of one head in a single recompute). Fix 1 loads each distinct head at most once and reuses the previous head's document that the other carry routes already loaded. A test counts the loads; it failed 3 to 1 on the old code. Fix 1 also added tests for checks that no test covered: a head that was ever answered at, undriven_feature paths, the retarget exclusion, the current target branch, a membership that is gone, an open_item at a line range, and a blob that appears only on an old_path. Each one failed when its check was removed.

All 10 QA scenarios (8 Must, 2 Should) passed on an isolated instance, driven with `.amp/in/orb-backup/drive-unchanged.sh` (dirty run 20261205T203504Z-c9210bd). The production-risk review (Elixir, tests and architecture, fresh eyes) found only the load bar above and the untested guard. The fresh-eyes reviewer checked against the real goodflows 0.15.0 CLI that a merge of main reports main's files on the merge commit, so those paths count as changed.

`goodflows run ci --env orb` passed all 8 jobs after a credo nesting fix in carry_previous. Every check ran; none is not_verified.
