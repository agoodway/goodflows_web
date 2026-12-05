---
format: goodflows-verification/1
change: key-path-items-on-file-blobs
base: b66cd6818cff07981a0da61c4c7f5faeba82c075
deltas:
  "change-request-review": 2b154d083b5fc7dd95215a1d9d0a22ca4bd386c94483553c3dde6a7c8efbcd28
  "change-requests": 5fc75e3d4abded2202f81958b8da6c0e469d63253879cb21088d5877ab4e37ab
files:
  "app/lib/good_flows/change_requests.ex": 5d89365a4e22a5333b06347c622e3558d89e9d076525c7bc1341f5e41324dfab
  "app/lib/good_flows/change_requests/git_facts_validator.ex": fa91851d47b11199560b0707b65471fc5eff4455eb780ab351550746ab7a8f94
  "app/lib/good_flows/review.ex": 23bc34b12883fc366860c0bc26b41af65833f83c7d023cad9efdece4e20405cb
  "app/lib/good_flows/review/items.ex": 8569e29696ee8932367d3b51ef72b380d00df083b00ba3a1de0a80503c5e8ae8
  "app/lib/good_flows/review/packet.ex": 6ce0fa0cbe2b1b208aedf6e7ed62dc74b6a39a92def20ab5efd2618aa5184fd0
  "app/lib/good_flows_web/schemas/git_facts_document.ex": c1ab652390cfacf5ae570ba8483c2822c415477802a4f17105df2b209e36d67f
  "app/lib/good_flows_web/schemas/review_item.ex": b78b075636c3658960a3ac75bd3727803d7d5018905c3904bf23c4dd403a602b
  "app/test/good_flows/review/items_test.exs": 147328c319a39822c7695250c5e92eb98d8f916926f1ac1e92babe65b2271c80
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": 0f79bfdb4161caf8559cfef32bcc5e558530a470d21b196f66d6fad430d7f012
  "app/test/good_flows_web/controllers/api/v1/review_carry_test.exs": a2c671fd821f66e2fef29653b6856d02c3e1061503b10f19293ce137c53b3ed9
  "app/test/good_flows_web/controllers/api/v1/review_reapply_test.exs": 1b6d1364ceded6c105ead60c7c9b3b08177d715692443654e62555220f2ff697
open: []
---

Spec to code and code to spec matched every requirement in both deltas after one fix round (fix-1). The decisions and bars check found that D3 ordered every item by key while D3 and D4 also promised unchanged digests for items without a blob. tbrewer amended D3 to order only items with a blob (D7), and accepted the rollback cost in D10.

All six QA scenarios passed against a fresh seeded instance, driven through the API with `.amp/in/orb-backup/drive-blobs.sh`. They cover a valid and a malformed blob, a blob on a deleted file, a re-report that adds or changes a blob, and a rename that keeps its answer. The gs-review production-risk review raised the rollback 409, which D10 now records. A pin test checks today's id and content digest for an item without a blob against the pre-change code.

After rebasing onto b66cd68, `goodflows run ci --env orb` passed all 8 jobs (compile, deps, format, doctor, sobelow, credo, dialyzer, test). Every check ran; none is not_verified.
