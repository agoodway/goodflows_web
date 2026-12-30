---
format: goodflows-verification/1
change: add-ci-health
base: a730a61c700293a4f2d0035a78357760cc25e9f4
deltas:
  "ci-health": 3561889cd0784f53022aabdd9b1b258a9850b498370c250716fcb857ec1c4bc6
files:
  "app/.env.sample": be72b951b5e87258e7a1d2432dd2d833f1f38cb449055227ed97f87c2dabb56f
  "app/config/runtime.exs": 37448203c85aa180cfebb449e8c4cdaa6f4107e6685540fafa7d50c91433f936
  "app/lib/good_flows/application.ex": fe886756e3de7921453618c85c5470b884324bb07ba9fea10c1646f6acdfdef7
  "app/lib/good_flows/bounded_read.ex": 2c5fb02ff92c81c65df51cfec2fdc7d5e533592784e294055d514de120ff1b51
  "app/lib/good_flows/ci_health.ex": b0493feacf434ac3ebcc0d536b73fb2c6a73852936097af8a9a882669214abee
  "app/lib/good_flows/mcp/authorization.ex": 9348480ddefc4b585fdd0217b9f1adc5bdb86f7cb2774021e88ffbd26bd0c11d
  "app/lib/good_flows/test_reports.ex": 46dfda2182622897c2da96a221f295e310622ce5b6806307772aca71ffa2e89a
  "app/lib/good_flows/test_reports/run_tests.ex": bca04220bef81c6f2bbc3583b6861698cfb1e6fa7f53f998252e61f3eb23e770
  "app/lib/good_flows_web/api_spec.ex": b8a9a5932a3b3bab1536cfd7311dad66a2db901b96795163c7b2546d4904a307
  "app/lib/good_flows_web/api_version.ex": b971c51c9aecd844c7a9a191f5712d5ceb0e095c53113da3950079bc35c31ce8
  "app/lib/good_flows_web/controllers/api/v1/ci_health_controller.ex": 77608ec09bbb26d28a08c47d78276dc9138f6325aef2ac7f626fda5ae2885c77
  "app/lib/good_flows_web/controllers/api/v1/ci_health_json.ex": 669483d843a10649f87798a85e7bcb02309e4df642c53778e8fd4ce8b3146d4f
  "app/lib/good_flows_web/controllers/fallback_controller.ex": 144d8f64675f89c95c53143c393d2081e2d91a77e114e0ca5751a73c3f86c261
  "app/lib/good_flows_web/mcp/tools.ex": f9617954c5537bd9c15e2580cd224c3be8286d0a85e063db72adb931d3b6355f
  "app/lib/good_flows_web/plugs/private_read.ex": a5e0af4cdcb400aa21ab8f646ff0031553a218d0f1d8837a910727fdceb01ae4
  "app/lib/good_flows_web/plugs/run_tests_read.ex": null
  "app/lib/good_flows_web/router.ex": 9d8461341dc749c4200deb254ac93be75854b625ea284bc466cde1feaafdc192
  "app/lib/good_flows_web/schemas/ci_health_response.ex": 390c9ba64ca40544f7769796d9599f81c55f7f3bd15ef745dc2e66cde7fa56f9
  "app/lib/good_flows_web/schemas/run_test_list_response.ex": 58583869a563e26da81590bb3f4bbe10083b9b77bf5a43f0742d9e5592205feb
  "app/lib/good_flows_web/schemas/test_identity.ex": fff524127043f4b05c466607fd9383d16e600a88a86e1fb83a8c2bdd780732f7
  "app/test/good_flows/mcp/mcp_ci_health_test.exs": 449f841e6198f154bb9e1396a758febe5394e9fb7e29b0561e4385bb2934bde9
  "app/test/good_flows/mcp/mcp_run_tests_test.exs": 30cefd3ff44e51e80f1a7a93acdfc1b90ec5016bfd7223b5c583e166684c56ea
  "app/test/good_flows/mcp/mcp_tools_test.exs": 18fad97b7e7c6618612329f68e9bbb41b3148e6e61fdf38f5ce99b319d928bd8
  "app/test/good_flows/runtime_config_test.exs": 16158dbe2d9338fcc632ecbf8dd4cfd258dec42aca983f62547323b40f3884e7
  "app/test/good_flows_web/controllers/api/v1/ci_health_test.exs": 3082857d7464d957acee9a100963a977c7d703a1e4ddb053a550fcc9274d649f
  "app/test/good_flows_web/controllers/api/v1/openapi_test.exs": 6f7654c92c4ddf1c1efec2cd8e050710003f473f84ba85a6435b3eeb56fabbf6
  "app/test/good_flows_web/controllers/api/v1/version_controller_test.exs": e546417b24a472dba0ca345f8496d24cbd60c1adb4ac97720689316afb187b27
  "app/test/support/bounded_read_helpers.ex": 3f1458a769d1ccb7b04d9359df3c48418aa492cd45d741bc776e41ac0d1b0c9e
open:
  - "test app/test/good_flows/mcp/mcp_ci_health_test.exs::a read holds its slot until its caller dies | question | .goodflows/build/add-ci-health/gs-review-1.md | The review calls this test a duplicate of the run-tests one. Delete it or keep it? | Recommend: keep, because it is the only test that CI health itself frees its slot when a caller dies"
  - "test app/test/good_flows/mcp/mcp_ci_health_test.exs::a read that raises releases its slot | question | .goodflows/build/add-ci-health/gs-review-1.md | The review calls this test a duplicate of the run-tests one. Delete it or keep it? | Recommend: keep, because it is the only test that CI health itself frees its slot when a read raises"
  - "CI health is readable over the API and MCP | question | .goodflows/build/add-ci-health/verify-spec-drift-2.md | May a CI health answer whose lists take more than 4 MiB be refused with 422 on limit, and over MCP with the too-large tool error (decision D16)? The approved text answers such a request with 200 | Recommend: yes, with the requirement text as it now stands, because one read returned 205 MB without the limit (Waiting on the answer: rows bars2-2 and bars2-3 of verify-bars-2.md, two tests of the limit)"
---

# Verification

The base is a730a61. Round 1 checked the whole branch, and later rounds checked the fixes. The full gate, `goodflows run ci --env orb`, passed all ten jobs on the files hashed above. The change stays unarchived because the three questions under `open` need a person.

## What each verifier checked

- **verify-spec-1** read all eight requirements against the code and found each built as written. It compared 150 random projects with a separate computation written from the requirement text and found no difference.
- **verify-drift-1** traced each behavior in the diff back to a requirement and found no behavior change in the run-tests read, which now shares code with CI health. It raised two gaps in the spec text. fix-1 closed them with D17 and D18.
- **verify-bars-1** checked the decisions, goals, non-goals and test bars, and broke the code on purpose to test the tests. It raised nine rows, eight of them gaps in the tests and one an MCP error that did not name the allowed range. fix-1 fixed all nine.
- **gs-review-1** confirmed seven findings, all fixed in fix-1. The largest was one read that returned 205 MB. Such a read now gets 422 (D16). It also proposed deleting two tests, which are the first two open questions.
- **verify-spec-drift-2** found all eight requirements built after fix-1 and reran the comparison of 150 projects with no difference. It raised the D16 question for a person and a boot check that no requirement stated. fix-2 added that check to the requirement as D19.
- **verify-bars-2** found every test row of round 1 fixed. 38 of its 40 deliberate breaks failed a test. The two that passed are listed below.
- **gs-review-2** found that the boot check ignored a `pool_size` in `DATABASE_URL`. fix-2 fixed it.
- **verify-combined-3** checked fix-2. The pool size matched Ecto's for every URL Ecto accepts among the 35 compared, and a production release started and refused to start as D19 says. It made two suggestions. fix-3 took one, a wrong URL in a test. The other is listed below.
- **verify-qa-1** and **verify-qa-2** each drove all five Must scenarios on a fresh server, and all passed. In verify-qa-2 the read of 100 runs of 4,000 tests in each window took 4.3 seconds, and a blocked read answered 503 after 15.1 seconds.
- **close-1** ran the full gate, and `sobelow` failed on the shared read helper. fix-4 fixed it without a skip or a config change.

## What the last QA run did not cover

verify-qa-2 ran after fix-1 and before fix-2, fix-3 and fix-4.

- fix-2 and fix-3 changed only the production boot checks, their notes in `app/.env.sample`, a test and the change's own files.
- fix-4 changed how the shared read helper, `GoodFlows.BoundedRead`, receives its statement. Both the CI health read and the run-tests read go through it. The test suites cover it, and the QA run of the ship step will drive it again.

No separate verifier reviewed fix-3 or fix-4. The full gate ran on both.

## Not verified

No verifier returned a `not_verified` row. These points were left unchecked or have limits:

- The `pool_size` or `POOL_SIZE` set in production is unknown, because no file in the repository states it. With the default upload cap, a production node with 7 or fewer connections will refuse to boot.
- No test catches a 4 MiB limit counted in characters instead of bytes, or a limit lowered to 3 MiB (bars2-2 and bars2-3). The code is correct for both. The tests wait for the answer on D16.
- No automated test covers a database that cannot answer the MCP token check (D18). verify-spec-drift-2 probed it by hand.
- The 10-second target holds in an orb that is not overloaded. With 12 busy processes on 4 cores, two reads of the largest size got 503 and one took 11.9 seconds.
- With a `DATABASE_URL` that Ecto cannot parse, Ecto's boot error prints the URL and its password to the log. The base commit does the same, so this change leaves it alone (combined3-2).
- The verify-goodflows feature files do not cover the CI health route or `get_ci_health` yet, and one still names the deleted `run_tests_read.ex`. The feature map has its own maintenance skill.
