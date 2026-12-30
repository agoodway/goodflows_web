---
format: goodflows-verification/1
change: add-code-review-records
base: 6c856de282aede3a1ba3553cbffcb58d76f9b9d9
deltas:
  "change-request-dashboard": 198752b0efc49015645baecbc7274ca9cc3c35bc4cdb83249363ae90e4f2d6b2
  "change-requests": d6c7b0dc417cf153afc7a32d704a576a3f2a1eaab596e0aaf7e1a713fdf8eb9a
  "code-reviews": 27f63071b2fdd371f5a2bcae74d0124648c237f199aefb91bc125facaf85e6cf
  "project-events": 0fe2e9d8a3dbaa6952ef1980ccb71787e3b474ef6a3a4afca721592972b821e1
files:
  ".agents/skills/verify-goodflows/SKILL.md": ed07235d64574b104b601b68fecc628700eb5900b5d8d715d6bd4b2b516b9f7f
  ".agents/skills/verify-goodflows/scripts/control-goodflows": af417591a2e6015a252cfbf9098cf9fb9ef6d11d3c6633d3e6884bff426e4290
  "DESIGN.md": 4e38eac8e4e44f41a4a91671adc8beee3e6d7b0aace84b2068163931d64a2e96
  "app/assets/css/app.css": 58acaca394f607bb12cc4235fb2515217a709f87d6a0c0b53de297bc3e76e307
  "app/lib/good_flows/application.ex": 73163726dec7e7966fda0c7f7cb9dbf699a39316415eab6116a126d2d14c68f0
  "app/lib/good_flows/change_requests.ex": d1e53dc26da6b2096b6f12a58da6fb16778654568e7ea592a9d0ee52a701766f
  "app/lib/good_flows/code_reviews.ex": fc76f15e3ea15e52cf38d131f7ad8be391467691eb0dc40e6fd0ae76cee23264
  "app/lib/good_flows/code_reviews/code_review.ex": f935775db78dc33e54500634e951362df7ddfea0dd090738009d621e9638961a
  "app/lib/good_flows/code_reviews/document.ex": dbda30934d6f1c7b82377cbff33a96781f7f9703deaab36e021598321e67da95
  "app/lib/good_flows/code_reviews/storage_error.ex": 64fb5d54a6e501cbf14da3edb0c650416d165e24ac469f43b2c829c2b37bd0ae
  "app/lib/good_flows/mcp/authorization.ex": 04da3eec7c4822942fed36a82e8a17524018d93b4ecb14c65526f5969f2def4d
  "app/lib/good_flows/project_events.ex": 29f82249d02cc7579760187c98c71f3168d5f3956a42e311a55a6c4263740dc1
  "app/lib/good_flows/review_policies.ex": 896003e9ee03a279e21224fa5337dc08725a75d0c36c1f493e7152c1cfcf0c93
  "app/lib/good_flows_web/api_spec.ex": 3443d06dbcdd449b6982a157ca4495f139bd8ebb2dd15545add4aea0d5fec32d
  "app/lib/good_flows_web/api_version.ex": 34b591fabe23b4018a8e06e11f405c2c76eb79b025c54b3f5b427d088344e61f
  "app/lib/good_flows_web/components/core_components.ex": 2b470fbfcde477adf5a2139d982e078885f8f708bf47f268934befcd15a0143f
  "app/lib/good_flows_web/controllers/api/v1/code_review_controller.ex": 2074a264ca9cf2942f0eba6f966a307d7fb11980b1f164cb0e9392d0601e77ae
  "app/lib/good_flows_web/controllers/api/v1/code_review_json.ex": 7165a892fbf070ad12c21024e7909dc58f41ade34a98478309d2e000f54fc660
  "app/lib/good_flows_web/controllers/fallback_controller.ex": a6f462772f83375418e8c4be275a479027c1f8d9569b8338e7f36fa0fd6d4047
  "app/lib/good_flows_web/live/change_request_live/code_review.ex": 634fc1f1443bea6667c50af401c1912bc74467ef687ef4cc4b4a571f1023bbe6
  "app/lib/good_flows_web/live/change_request_live/show.ex": e109d3f822823aa6181d9054e040b96644e1f6afcd60923d80d3b424323b6240
  "app/lib/good_flows_web/mcp/tools.ex": ec3904b7bd27defaa9e2a54c396ca4760323725e127d37e6c98f5d92a8bd0ab2
  "app/lib/good_flows_web/plugs/body_parsers.ex": ee869dd8a0280832fe775f1d6037bd0b84f421a698dcdc89afb318dc1909fef4
  "app/lib/good_flows_web/plugs/json_body.ex": 40657be92b7e6bf05183d351e5eb62f9af4d3d5803616ba4fdfe5da5737f3ded
  "app/lib/good_flows_web/router.ex": a1c13739688b55150f6506f9ddc04c8c356792b6bbfedf7ce8240808addfd0fe
  "app/lib/good_flows_web/scenario_markdown.ex": 19784ec02bebe05afe02c3926c9625c10342bf733519fda5826678df9e3b0069
  "app/lib/good_flows_web/schemas/code_review.ex": 4fb84fd282d4733a4e389b57acd3b09f93479ef9fb13680bfa10423b83f716cf
  "app/lib/good_flows_web/schemas/code_review_conflict_response.ex": 6ad4705a81c1f6289685dd31538cc10d1d5c1ffd506f4ca066c3361e80ba47b5
  "app/lib/good_flows_web/schemas/code_review_finding.ex": b785a421062df770f48c94f7120b8f08d9f488c37969551d437db4814864f870
  "app/lib/good_flows_web/schemas/code_review_list_response.ex": 4f57f53f6419635bf1ae009c8bbc899826acb1ea9d090679411ff8c3b29c6421
  "app/lib/good_flows_web/schemas/code_review_parts.ex": 06773afda8e1033133fa8d753ce2181b9f6cd10f90d20e8db266b4d3adb3a300
  "app/lib/good_flows_web/schemas/code_review_request.ex": 708672de5a090038174e500f48296c15069a43e28cfbef7373a600dd5bf15562
  "app/lib/good_flows_web/schemas/code_review_response.ex": 87c8e8bc7ddfa3c9966900d5ec9e593f112d4f138e85c3305cb66b6b54e6bd90
  "app/lib/good_flows_web/schemas/code_review_summary.ex": f0205fde7c6d1c80a936b669c6163c1bbb617e12b5bff7737637efabd241aa3e
  "app/lib/good_flows_web/schemas/project_event.ex": 44f875908c3fadffee21792b0b581512ef5e120fab6e9efa11bd0b9986190345
  "app/lib/good_flows_web/sentry_scrubber.ex": ea090b4b4e9bade360b77d579c9d841aaa17cb2d519021af1e5d6486535e4c44
  "app/priv/repo/migrations/20261230104810_create_code_reviews.exs": 7e6c97aaa712561418ab9628e0cd4f8b94a9bc5db95e6c5f0303b11b1114f2a0
  "app/test/good_flows/code_reviews_concurrency_test.exs": e88159a0915d521a054e7c630a213ee8dd64b00de869705065fa9da476a6a419
  "app/test/good_flows/mcp/mcp_tools_test.exs": 294e5fc68ef3c64da0e4db1b323dbdb0cf01cfb75dbe8cbfa58ccc1519f8e0bc
  "app/test/good_flows/migrations/create_projects_migration_test.exs": 43c97854446bff456455f69896b5b79b73eb25a2a1aba0b4d9cb99eebb1f7c17
  "app/test/good_flows_web/code_review_body_rules_test.exs": dc8e6c8989683c272c930c9916cfb891ca7d4d86bc38a9b1e91fb89a3265edce
  "app/test/good_flows_web/code_review_hygiene_test.exs": 533ae35174802ce39c6d4336f9271e15e689aee8d2edc53f529486838d5b272d
  "app/test/good_flows_web/controllers/api/v1/code_review_events_test.exs": fbeea2fe993d589083ae2efffe9b2f7f85677114f7862c70e47d3b2e8faf96c6
  "app/test/good_flows_web/controllers/api/v1/code_reviews_test.exs": 3c42e3561565330a036114f00fb4d1d391a53873c1b72d11e5ce47e53416486d
  "app/test/good_flows_web/controllers/api/v1/deployment_controller_test.exs": d541574d76ac8914a4af3df62265012992fa24ddde589f5b72e1ae37d9419863
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": 95fd5e75e1541f448e717438d378f756a3f75cc71f75db724e2dbf807f36fc08
  "app/test/good_flows_web/controllers/api/v1/stored_change_controller_test.exs": 8f8aa6727c3d2046319e4aed4a640ce143b3268b5a3c93a761d57804fc00bb6a
  "app/test/good_flows_web/controllers/api/v1/version_controller_test.exs": 125a4e46d822d8b31591545cce0a3400836d295ec99ee028d36f99f30750ef02
  "app/test/good_flows_web/design/visual_system_test.exs": d2d33c9c0a60865056f79f8b574cbe972f2cb0c58d8241c8f95f1c51b04a7fd8
  "app/test/good_flows_web/live/change_request_code_reviews_live_test.exs": 70c338d8bcbc7cfbd7983083e18d337b5ff2d55a718b4e052a534072b53c98ac
  "app/test/good_flows_web/plugs/body_parsers_test.exs": 3138fcdf87892d8b40d93f3b2cb0d47788a1fabb840dcb195141e5bdeb4e0fc8
  "app/test/good_flows_web/scenario_markdown_test.exs": 3b744aaea815c51d01905d52c52ba036c6da46974ad6b657c667bc897aceb845
  "app/test/support/fixtures/code_review_fixtures.ex": 1749b364f85709bf6ce8b94853f074ddc2b7e9914385df3a4d943bc60e19439e
  "app/test/test_helper.exs": 463ad74b4162251a3aac2de680b5d13e491c5dc73113524942cdc3946cd45f4d
open:
  - "test app/test/good_flows_web/scenario_markdown_test.exs::without keep_all, nothing that Markdown drops is shown | question | .goodflows/build/add-code-review-records/verify-review-2.md | The round 2 review calls this new test a duplicate of the test at line 48; the round 3 pass did not mark it. Deleting it loses one narrow check: no test would fail if show_unparsed/2 alone were added to the default mode, which scenario text uses. Delete it or keep it? | Recommend: keep it"
  - "A listed code review opens to its findings and report | question | .goodflows/build/add-code-review-records/held-rows-4.md, .goodflows/build/add-code-review-records/held-rows-5.md | Three fix rounds changed how an opened review shows its text, and round 4 still found raw HTML blocks that lose indentation, a screen reader copy without line ends and with right-to-left lines out of order, and three missing tests. Make one more fix round for these six, or ship as it is? | Recommend: make the fixes"
  - "Code reviews do not slow the detail page | question | .goodflows/build/add-code-review-records/held-rows-4.md, .goodflows/build/add-code-review-records/held-rows-5.md | The 200 ms limit does not say when the page counts as open. Until its buttons work (210 to 419 ms now, so it needs more speed work), or until the browser has loaded it (84 to 148 ms, so only the spec sentence changes)? Either way, two missing tests are added and opening a review stops working out coverage again, which took about 2,500 ms with very large Git facts. | Recommend: until its buttons work"
  - "The detail page lists code reviews | question | .goodflows/build/add-code-review-records/held-rows-5.md | After three fix rounds, coverage can still differ from the rest of the page until the next refresh when the policy changes, or new commits keep arriving, while it opens; three tests are missing. Make one more fix round, or ship as it is? | Recommend: make the fixes"
  - "A change request accepts code reviews | question | .goodflows/build/add-code-review-records/verify-repair-6.md | The code is correct, but no test fails if the answer to a post always used policy version 0 instead of the verdict's. The five fix rounds are used up. Strengthen the test at code_reviews_test.exs:465, or ship as it is? | Recommend: strengthen the test"
---

# Verification of add-code-review-records

The change is built and its gate passes. Five questions are open, listed above, so it is not archived.

## Gate

- `goodflows run ci --env orb` passed all 10 jobs twice on the same code. This is the documented command for an Amp orb and runs 4 jobs at once.
- The plain `goodflows run ci`, which ran 8 jobs at once, failed twice on timeouts. The first run failed on `merge_queue_controller_test.exs:446`, which exceeded its 60 second limit while waiting for a database connection. Another agent was working at the time. The second run failed on credo, whose duplicate-code check exceeded its 5 second limit for one file. Credo reported no code issue. Load is the likely cause of both, but nobody traced it.
- `goodflows change validate` passed with two warnings about the number of scenarios.

## What each verifier checked

Round 5 ran five separate checks. The last round, round 6, ran as one combined check of the last repair, not as five separate ones.

- **QA, round 5.** All 15 Must scenarios passed in the running app. With 100 reviews, the page's load event came 102 to 188 ms later than with none, against a limit of 200 ms. The time until the page is connected differed by more than 200 ms in every series, which is one of the open questions.
- **Spec, round 5.** The requirements touched by the fourth repair do what they say. The check changed heads, targets, policies and membership at each step of a page load, and read reviews while other connections wrote.
- **Drift, round 5.** A requirement states every behavior of the fourth repair, or the behavior is internal. This check only read the code.
- **Bars, round 5.** The decisions, goals, anti-goals and constraints hold. Breaking the code on purpose showed three gaps in the tests. The fifth repair closed one, and the other two are in an open question.
- **Review, round 5.** The code review gave seven warnings. The fifth repair fixed two: the OpenAPI schema of `posted_by`, and missing tests for `covers_head` in the answer to a post. The other five are in the open questions.
- **Combined check, round 6.** Both fixes are correct. Three independent validators accepted 19 real request and answer bodies, and all 15 Must scenarios passed again. One test gap remains and is an open question.

## Not verified

- No screen reader was used. The checks covered markup, keyboard use and focus only.
- The faults and missing tests named in the open questions are not fixed. They wait for a person's decision.
- The 390 px width was checked in round 4, in desktop Chrome and not on a phone. Later rounds did not repeat it.
- No browser run changed the target branch during a page load. The spec check did so through LiveView's test client.
- How long writers wait when many clients read was not measured in the spec check. The QA run took one sample: a post took 108 to 155 ms beside 8 reading clients, and 47 to 71 ms alone.
- The app has no way to remove a member or delete a key, so the checks did both with SQL in their own databases.
- The feature map of `verify-goodflows` does not describe the Code reviews panel, routes or MCP tools yet. `gs-maintain-verification-skill` maintains those files.

After these checks, the frames around the tables in the Code reviews, QA scenarios and Workflow runs panels were removed at the owner's request. The change request page and design tests passed again (210 tests), and the panels were looked at on desktop, at phone width, in dark mode, after merge and empty. The full check gate and the QA scenarios were not repeated for it.
