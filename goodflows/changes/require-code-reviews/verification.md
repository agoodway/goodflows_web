---
format: goodflows-verification/1
change: require-code-reviews
base: bb966ed4d66a6376c8aac92e8ef09b25067a69e8
deltas:
  "change-request-dashboard": 72bab822b862a8399644b15a3d3d0c3bb2dff65fffac55caf1ae32c59a00acdc
  "change-request-review": 50adc1b2f09c861c1504efcd50b191da1690425cb9e7c6d2ca56dde0eb61ce83
  "change-requests": 777248cf81936dc8aeefd352cc6fad76b5371bd7f60ffbd0608e34b6a22ab60d
  "code-reviews": 7195b88ba768c47f4a039b2301557276dadd36a44acb1cac8dea8e32bb87e555
  "review-policy": 8f3db2ee7836272e9e53769038949f5129f756d8361801bf722baa79b4e92756
  "stored-changes": ca3c38d73180b537815f5f875c235e3924f3addfac31408d1ee960c08c0457be
files:
  ".agents/skills/deploying-goodflows/SKILL.md": 9f4bd1c2d5d0c789ff0c0f57303c2304f147f84ad5db11f2c57f61528378cb2e
  ".agents/skills/verify-goodflows/features/README.md": 773dd5181ef6bfbc4797971d32da91fed5949b49b3d1eb95dd3d80e10524d361
  ".agents/skills/verify-goodflows/features/code-reviews.md": fd41098e74b959492bb8d9e8b22dbc8d3086983fcb55fda1c42331929e6f947e
  ".agents/skills/verify-goodflows/features/orchestrator-decisions.md": 414ac6a9ee6b2aa63a38ac78d63db7a98b8d3a92a2b48dda9ddb5def9aeabb8e
  ".agents/skills/verify-goodflows/features/review-policy.md": f0dee67bfb942cb95c807cfeebb7b7921a625f647396630bb1b47285e28fb009
  "app/lib/good_flows/change_requests.ex": 6a76b87b7eff3786fcc483b926bae71aeac87995f8d0194b4a89d585258706bf
  "app/lib/good_flows/change_requests/rules.ex": 9eb702afd6ed231617e0dda0e3f82612dac34456426c01c1f0f6df7cab19c349
  "app/lib/good_flows/code_reviews.ex": 418253ea72d41a468256b3a83410fd98429b906c2373b28a15e267c79a941103
  "app/lib/good_flows/review.ex": e7a5823dd8a83dac72c5e5be5448af5197b8c84c2fa3538613f22e152bac2bc9
  "app/lib/good_flows/review/items.ex": f47095715c965f7bf314568f8f8b77f5f0e38e7b561d803e38ece5fc5b703efd
  "app/lib/good_flows/review/packet.ex": 80132b5de937d637425723597d4d29e58c274cbcc314d25d109d8e4f5eeec902
  "app/lib/good_flows/review_policies/document.ex": d2290901587434bfaac7a261ac48147e34a9696efe6287cfad2190b6d69352cf
  "app/lib/good_flows/stored_changes/follow.ex": d9d56f9187d1bc16744ea3eff7d70ddb41c5e56a4010e44392db7f19647437ce
  "app/lib/good_flows_web/api_spec.ex": 197622cf27bcc7af4acc56c3c3f38dec74f9de5c6835c744824015cee0bb6a06
  "app/lib/good_flows_web/api_version.ex": 386cdb4394ef2c8cf6d03af04aff5dbfb70598fbc0523d9c20fdd28971ddeafa
  "app/lib/good_flows_web/controllers/api/v1/code_review_controller.ex": 39aca881a4b2fe5a3f4c8d6fb8b91436aeea0535f96da05e40475ba8bf49b75d
  "app/lib/good_flows_web/controllers/api/v1/code_review_json.ex": b5a67d452179b4b0bd50ccd88c02b6406848d89efa1934a94633559902e1a9a5
  "app/lib/good_flows_web/controllers/api/v1/review_controller.ex": 5fd99c8627481e4b10e2eff426de2a10189cee726d72307af6a6a1142a587a8b
  "app/lib/good_flows_web/live/change_request_live/reason_text.ex": d6bd543ca81663dba790a984210d9e89820daa3dbea3f889098acd4b106b4cd7
  "app/lib/good_flows_web/live/change_request_live/show.ex": 580c2ebb89e240f16cacfac83815ec6d4e96f053a8f0db08a6739e279a16a6d3
  "app/lib/good_flows_web/live/review_policy_live/show.ex": 72ec08ddf866020627c81f78943ec6880dc983a80575f53b38fd073baae2badd
  "app/lib/good_flows_web/schemas/review_item.ex": e19a3a61a13b1cffaf5dbd6e96b9feda4868ecb8b39bd039e0da9cade022aa2a
  "app/lib/good_flows_web/schemas/review_policy_document.ex": 356f1b165d878d1c2ba5058777111d0faafc85c169d29519a0a576db98bba56f
  "app/lib/good_flows_web/schemas/verdict.ex": 17f079bd35822e77521fd32bc1d6e03d41f1f801d22142e04d8b63a977c9631f
  "app/lib/good_flows_web/schemas/verdict_reason.ex": 943cee62d45d0add710c6781a3544bd9967d1f4d792a76d467ddbecf03fbca81
  "app/test/good_flows/change_requests/rules_test.exs": da60919173d912fc9ae7d5149d1475637e36caa27b654cca449f7ca3daecf728
  "app/test/good_flows/code_reviews_concurrency_test.exs": 9f871c5aa2008c973b713b67b0c43ca03d73b2275c83a82c2c3a3e1138e0f681
  "app/test/good_flows/mcp/mcp_review_policy_test.exs": 9cda15d6decbb4d9453e1416c84b9e810ffed81499ebfb4e1d80e216cdf1c667
  "app/test/good_flows/review/items_test.exs": 692e76318f93d6eef074e80cff7a289b8e6c87ecbb345eed5d31e58c64ceae58
  "app/test/good_flows/review_policies/document_test.exs": 2ad8db4097408977b3c5fe28cb528c348fb2a8ecd944005b64b325d56f9bbfa1
  "app/test/good_flows/stored_changes/follow_test.exs": 1f8a2acaf1dc9177d739c887c418c17d2e495d54a8e2ef879522f7be8ec0ec20
  "app/test/good_flows_web/controllers/api/v1/code_review_verdict_test.exs": 5af4a13b6c52aa47ee955f0f96d7b09298f48bb4f63befb1f078403d28d72aad
  "app/test/good_flows_web/controllers/api/v1/code_reviews_test.exs": 07788aeb4cd85fe59a23429fa852dd4acc1c12cf860f5459d3ecd502f0340f6b
  "app/test/good_flows_web/controllers/api/v1/merge_queue_controller_test.exs": 8fccf8f2333057e8bbe8d75331d0c8b63ed97f8ae92be64b480c0606d6271aef
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": 3a4305faff260ade2115cf80ef7f8dc010d62c9b7ec1cd7653c953ac5dd86ea3
  "app/test/good_flows_web/controllers/api/v1/review_policy_controller_test.exs": 181fd2b87a81636b1f48e3f760e0f3fd0f01ca1e5939aacbf6d15b4e0e10ba7c
  "app/test/good_flows_web/controllers/api/v1/version_controller_test.exs": ebad1d1c5980bc1fa91e13bed1e9ec92c7497d908d6b4cd477f91a2a563f4b78
  "app/test/good_flows_web/live/change_request_code_reviews_live_test.exs": 35a203f517fb9184c166980e3be1ff6960967a093fdc9eb3e1e3956d0714b6c3
  "app/test/good_flows_web/live/review_policy_live_test.exs": 497431cc37e72a74caf895ac5c495796945aa905d81eb8db026dbf905c1d1e82
open:
  - "test app/test/good_flows_web/controllers/api/v1/code_review_verdict_test.exs::QA 7: needs_review sends the first failed review to a person | question | .goodflows/build/require-code-reviews/gs-review-1.md | The review calls this API test a duplicate of the dashboard test of the same scenario. Keep it? | Recommend: keep it, because it is cheap and gives every scenario an API test"
---

# Verification: require-code-reviews

- The spec check found all 16 added and changed requirements built as written, and the removed one gone.
- The code check found one rule that no requirement stated. The change now states it (D20).
- The decisions check found every decision by tbrewer followed. It broke the code on purpose in five ways and found one missing test, which now exists.
- An agent drove all 12 Must scenarios on an isolated server before the fixes, and all passed.
- The production-risk review raised four findings. A second model from another vendor confirmed three, which are fixed, and refuted one.
- A final check covered the fixes and the rebase onto bb966ed. It ran the documented rollback command against the previous release's code.
- The full gate, `goodflows run ci --env orb`, passed all 10 jobs.

Not checked: the rollback command inside a built release and through `fly ssh console`.
