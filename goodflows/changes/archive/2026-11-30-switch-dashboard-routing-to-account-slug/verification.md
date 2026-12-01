---
format: goodflows-verification/1
change: switch-dashboard-routing-to-account-slug
base: 41f4000dadc3674fd559fd780fa21e3a1d48c309
deltas:
  "account-dashboard-routing": 16d61dd4fd00e97860de4afd3d682c142e22b9f65aae99954c45fc2b052adfa0
  "change-request-dashboard": cbe1edafb9fd4dfd8fea105e826fa83e498ce678f16cedba4ffac6cc4715fe4d
  "project-overview": 49c6dacaf38d6dee8313546d0b9c209fdddcfecc53881c62a4c877496fbf4ecc
  "run-history-dashboard": 511321e4ab709e43db974d1bac35e2e3ad3c8ccd590c156aaccba72bd038ae50
  "stored-changes-dashboard": cd2bc61245709ed789a40c0478c85be6329e44717dd673b31cbf901580499276
files:
  ".agents/skills/verify-goodflows/SKILL.md": 5b9710dc1eb9a36a719933b2d4dca6b65008649a3bb2b1472ba98d1b94b21008
  ".agents/skills/verify-goodflows/features/README.md": 3aebf07dc8c81415368ff0403623e8b783612d99b56a12d36af9cddfaceb1cae
  ".agents/skills/verify-goodflows/features/account-dashboard.md": 14922e071f2de23f0dcc863855a0128027a922586629470f62e6ebf3ee8fdab8
  ".agents/skills/verify-goodflows/features/api-keys.md": d442a229d0ab5e9bee0fa468dcefd5dcde957f999d07cac522ec3c38ed876198
  ".agents/skills/verify-goodflows/features/change-request-page.md": 8489c0b9505556560c66d76e1e797ceeaabf43de533342fe7dad3d48110ce2d4
  ".agents/skills/verify-goodflows/features/projects-page.md": c30cd6ccfb272a60597e4424f4060884b5631fde8465d22a0bec61e5bc8542e1
  ".agents/skills/verify-goodflows/features/review-policy-page.md": a784966d52cc5e89a3beb2cfb7c72bd0d52ed58f317e5c6c21ac26a53f22c42b
  ".agents/skills/verify-goodflows/features/run-history-dashboard.md": 80ddb91ef1d8cb70e801b43f59f2dd3cf775dcaa09686be3b9e836e7a7308229
  ".agents/skills/verify-goodflows/features/stored-changes-dashboard.md": 7c0fefb162babd7b4cf6c943464214f0f5bf31f078373cc3bb00af39120c757e
  "app/lib/good_flows/account_context.ex": 12475ad872da78719db2dfecb572fdfd3bb978173eb0e6f12a14aa5d71d74914
  "app/lib/good_flows_web/breadcrumbs.ex": 4278b3e1ba59400bf0d543de2cdfb722a8713d5eb827b2634a1327bf3b67afc0
  "app/lib/good_flows_web/components/account_switcher.ex": 89039c92a78557e5c3a7dc4a9cce76f732ae0206d107dfa0ec3159c25a1e5b0e
  "app/lib/good_flows_web/components/core_components.ex": 1e83aac1727ef9f0243bf83ca5bb28ff5f4743574eba03362567121bb410669f
  "app/lib/good_flows_web/components/layouts.ex": fe1a785f70ad0b0c6eac5f1fcbc674d784e55467a6f89d1631d313765682ed4a
  "app/lib/good_flows_web/components/stored_change_components.ex": cf5091aefcadfd3c4595781fc4c0908835ef0eacd14f2e891755612ecebc6721
  "app/lib/good_flows_web/controllers/api/v1/change_request_json.ex": ccc95ce73153332092ce0dfad6d01f926daa46d72c92e5ccc27595cddbde0bd4
  "app/lib/good_flows_web/controllers/dashboard_redirect_controller.ex": c31cb522c125bbec491a3fb4fbd461b3a1f2c2165e294f2f1117c7bd1098eb29
  "app/lib/good_flows_web/live/api_key_live/index.ex": 2b91059aff6c4edca80a7ac0f7836946b749eb64f45cd234f4640219efae6ef3
  "app/lib/good_flows_web/live/change_request_live/index.ex": e972239039dbd35fc01f81d4997c3392129ffe4ec66dcea6f957bef9883caba9
  "app/lib/good_flows_web/live/change_request_live/show.ex": bfeedb87dbbbd58b7886926be03266e96996a47c895f74371321e8cbe150d30b
  "app/lib/good_flows_web/live/dashboard_live.ex": 608f66cbe94d1d8333b8346c4566677de8d05a8ed6e31241c16c851249096682
  "app/lib/good_flows_web/live/project_live/index.ex": e7c737fa8331c40efe29210f7ec148aeb6d085f934769336fe14bd9482fb5268
  "app/lib/good_flows_web/live/project_live/show.ex": 9f06b6a6d217863443fe2be984ce7c68e9a1833b122279cf03838866029cb63b
  "app/lib/good_flows_web/live/review_policy_live/show.ex": 4d16a95bbea672e1fc83a57818d830267f4ecc26e01a819946a02d870e43c4d1
  "app/lib/good_flows_web/live/stored_change_live/index.ex": 00aeb20f9ca47a7cbbe4689132be83e38852f2d5e71843364a6073427f4a97e7
  "app/lib/good_flows_web/live/stored_change_live/show.ex": ea52cc066cdc86f74b93b9606f77549875afbba73921004a176f559325e1fcaa
  "app/lib/good_flows_web/live/test_report_live/show.ex": f08989bc9bf2b9d94a870e5ecb384ccd7e26f900ab5581c1f42877eb7072471b
  "app/lib/good_flows_web/live/workflow_run_live/index.ex": d3b16df13b1566bcc76a73585a78d3e32d0c6dc1499c306075166a6df8f188d0
  "app/lib/good_flows_web/live/workflow_run_live/show.ex": 61c88f488ffe6fb42529c2457967c27840075b6d91335fb874a695ed64be9ff8
  "app/lib/good_flows_web/plugs/load_account.ex": 7456efcf96b6d19ea9555f3950ea260bc535877d90f2710c65f165cc9bb684fb
  "app/lib/good_flows_web/router.ex": 5a66532c669f07ea356bb642d87b529e72fdf314dcd605b7e1a33080f56f7c3d
  "app/lib/good_flows_web/schemas/change_request.ex": 5164e391694a23548360ef37a9a655d579b215bfaabd77e8af26282570346cc0
  "app/lib/good_flows_web/user_auth.ex": 94b7cf75995164762523b445b49f9a11ee6fbe220266524922f07d8d1abda8d4
  "app/test/good_flows_web/account_dashboard_routing_test.exs": 91e08804f1fcc4b79e7107afb5748ba91ec49ca998f9a4cb86de5c26fe6cbcbf
  "app/test/good_flows_web/controllers/api/v1/change_request_controller_test.exs": 712df17ddb682ef3aa4be83f59b86a03e5d99f43e1ae3556cef112275495d75d
  "app/test/good_flows_web/controllers/verify_run_artifact_controller_test.exs": 9a3478c25991f7f258f9c22ff8a2460ec5559d34149628285b27d843e3837d9c
  "app/test/good_flows_web/live/api_key_live_test.exs": 94b0b7263eaa4e84b0b7f8ee4c898256f5ec91f70b5234ce1d6ade5840a5e3ee
  "app/test/good_flows_web/live/change_request_live_test.exs": e3c672929f6ede8be52a6c28ef05af186edeaf5a86b6e800976a0d6745137ab7
  "app/test/good_flows_web/live/dashboard_live_test.exs": d5ba4d4ff75596346e1f8bcad383d52d74bf24d9bf37850e45787af4ef9d3814
  "app/test/good_flows_web/live/project_live/show_test.exs": 863249231a0e762e2a91a85d452609ed3aa58ed7637ce231a57f1dc300ca6e7c
  "app/test/good_flows_web/live/project_live_test.exs": a863bcaa13ab9606449b6bcf199463b15668b74f573185fb44bb8ac8eee3cf68
  "app/test/good_flows_web/live/review_policy_live_test.exs": bab742099ffa6c757bfbcbbf4ba0071c2e9660a47d672772b5e5f68bad02ff25
  "app/test/good_flows_web/live/stored_change_live_test.exs": a19248fe4084755512bbaf9a4d77eef8040a531b84a66e44e071796221ae6abc
  "app/test/good_flows_web/live/test_report_live/show_test.exs": 8a363346842d6bd0ab7f9760a2099b780bcdc4bf76101c878d92949961074d1a
  "app/test/good_flows_web/live/workflow_run_live/index_test.exs": 6c0e10b681ae33a602e1299e462c70d0a774a2442aa3ab2731e66bf59a15f9c3
  "app/test/good_flows_web/live/workflow_run_live/show_test.exs": a03beb444ae0c301cb5b89657415ce5eb2c388439e1ea86ec8b17d7fa9f8ea0f
open: []
---

# Verification: switch-dashboard-routing-to-account-slug

Base 41f4000. The full gate `goodflows run ci --env orb` passed all 8 jobs (compile, test, deps, format, credo, doctor, sobelow, dialyzer), and `goodflows change validate` was ok.

- **verify-spec-1** (spec deltas to code): checked each ADDED and MODIFIED requirement against the code. The `/dashboard/accounts/:account_slug` scope covers every LiveView and the artifact download. The plug and on_mount do an exact, case-sensitive slug lookup. Every unusable segment gets the same answer, including UUID, wrong case, NUL and invalid UTF-8. Every link and the API `url` use the slug. `/dashboard` redirects by slug, and sessions from before the deploy still resolve. Tests: 11/11 routing tests and 248 tests across the touched files passed. No rows.
- **verify-drift-1** (code to specs): mapped every behavior in the diff to a requirement. The only builder delta edit is D6 (`by: agent`, API `url`). rg found no dashboard URL built outside the router and the OpenAPI text. 269 tests passed. No rows.
- **verify-qa-1** (QA scenarios in the running app, run folder `.verify/goodflows/20261130T111147Z-41f4000/`): Must scenarios 1–6 and Could scenario 7 passed. The run folder validates. Feature-map drift in the verify skill was noted and is out of scope.
- **verify-bars-1/2/3** (decisions, goals, anti-goals, left_to_builder, test bar): D1–D5 are unchanged and D6 is an allowed agent decision. A1 holds, and the left_to_builder items are met. bars-1 reported a weak fresh-session test for "first account by name" (warning, then a suggestion after fix-1). Fix-2 inserts a backdated "Zulu" account, and mutation runs now catch creation-time, join-time, no-ORDER-BY and descending-name orderings (8/8 seeds each). verify-bars-3 reported no rows.

- **D7** (person-approved after close-1, commit 4720623): the MODIFIED requirement "Unknown projects and change requests redirect" in the change-request-dashboard delta rewords the "Project of another account" scenario for the slug, with Must QA scenario 8. No code changed. The existing test "a project of another account redirects with Project not found" in `app/test/good_flows_web/live/change_request_live_test.exs` covers it. A targeted run of that file passed (66 tests, 0 failures), and the full gate `goodflows run ci --env orb` passed all 8 jobs at 010a211.

Not verified: none.

Open: none. held.md is empty; the person answered its one question by approving D7.
